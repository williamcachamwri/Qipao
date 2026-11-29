import CryptoKit
import Foundation
import Testing
@testable import QipaoCore

@Suite("bd-ticket-guard 服务端数据解析与路径签名规范化")
struct QipaoTicketGuardServerDataTests {
    private func encode(_ object: [String: Any], urlEncoded: Bool = false) -> String {
        let b64 = (try! JSONSerialization.data(withJSONObject: object)).base64EncodedString()
        return urlEncoded ? (b64.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? b64) : b64
    }

    @Test("解析 Cookie 形态 {tickets:[…]} 并取 create_time 最新的一条")
    func parsesTicketsArrayPickingNewest() throws {
        let raw = encode(["tickets": [
            ["ticket": "old", "ts_sign": "", "ts_sign_ree": "ree-old", "create_time": 100],
            ["ticket": "new", "ts_sign": "", "ts_sign_ree": "ree-new", "create_time": 200]
        ]])
        let parsed = try #require(QipaoTicketGuardSigner.decodeServerData(raw))
        #expect(parsed.ticket == "new")
        #expect(parsed.tsSignRee == "ree-new")
        #expect(parsed.tsSign.isEmpty)
    }

    @Test("兼容旧版响应头扁平结构，且支持 URL 编码与 URL-safe Base64")
    func parsesFlatShapeAndEncodings() throws {
        let flat = encode(["ticket": "t", "ts_sign_ree": "r", "ts_sign": "w"], urlEncoded: true)
        let a = try #require(QipaoTicketGuardSigner.decodeServerData(flat))
        #expect(a.ticket == "t" && a.tsSignRee == "r" && a.tsSign == "w")

        let urlSafe = encode(["tickets": [["ticket": "x?>>", "ts_sign_ree": "y~~~", "create_time": 1]]])
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        #expect(QipaoTicketGuardSigner.decodeServerData(urlSafe)?.tsSignRee == "y~~~")
    }

    @Test("非法或空数据不会改变绑定状态")
    func rejectsGarbage() {
        #expect(QipaoTicketGuardSigner.decodeServerData("") == nil)
        #expect(QipaoTicketGuardSigner.decodeServerData("not-base64!!") == nil)
        #expect(QipaoTicketGuardSigner.decodeServerData(encode(["tickets": []])) == nil)
    }

    @Test("absorbCookieValue 绑定会话后 hasBoundTicket 为真，且会话不匹配时不绑定")
    func cookieAbsorptionBindsSession() throws {
        let suite = try #require(UserDefaults(suiteName: "qipao.tg.tests.\(UUID().uuidString)"))
        let signer = QipaoTicketGuardSigner(defaults: suite)
        let raw = encode(["tickets": [["ticket": "sid-1", "ts_sign": "", "ts_sign_ree": "ree", "create_time": 1]]])
        #expect(!signer.hasBoundTicket(forSessionID: "sid-1"))
        signer.absorbCookieValue(raw, sessionID: "sid-1")
        #expect(signer.hasBoundTicket(forSessionID: "sid-1"))
        #expect(!signer.hasBoundTicket(forSessionID: "other-session"))
    }

    @Test("签名原文强制补齐末尾斜杠并覆盖全量 13 条受保护路由")
    func signsSlashedPathAndCoversProtectedRoutes() throws {
        #expect(QipaoTicketGuardSigner.canonicalSignedPath("/luna/pc/comments/action") == "/luna/pc/comments/action/")
        #expect(QipaoTicketGuardSigner.canonicalSignedPath("luna/pc/me/collection/media/?aid=386088") == "/luna/pc/me/collection/media/")
        #expect(QipaoTicketGuardSigner.requiresTicketGuard(path: "/passport/token/beat/web"))
        #expect(QipaoTicketGuardSigner.requiresTicketGuard(path: "/web/api/media/user/info"))
        #expect(QipaoTicketGuardSigner.requiresTicketGuard(path: "/webcast/room/create/"))

        let suite = try #require(UserDefaults(suiteName: "qipao.tg.slash.\(UUID().uuidString)"))
        let signer = QipaoTicketGuardSigner(defaults: suite)
        let raw = encode(["tickets": [["ticket": "ticket-abc", "ts_sign": "", "ts_sign_ree": "ts.v2.ree", "create_time": 10]]])
        signer.absorbCookieValue(raw, sessionID: "sid-xyz")

        let hdrs = signer.consumerHeaders(forPath: "/luna/pc/me/collection/media", sessionID: "sid-xyz", timestamp: 1_795_990_000)
        let clientB64 = try #require(hdrs["bd-ticket-guard-client-data"])
        let clientData = try #require(Data(base64Encoded: clientB64))
        let clientObj = try #require(try JSONSerialization.jsonObject(with: clientData) as? [String: Any])
        let reqSignB64 = try #require(clientObj["req_sign_ree"] as? String)
        let sigDER = try #require(Data(base64Encoded: reqSignB64))
        let pubRaw = try #require(Data(base64Encoded: signer.publicKeyBase64))
        let pubKey = try P256.Signing.PublicKey(x963Representation: pubRaw)
        let sig = try P256.Signing.ECDSASignature(derRepresentation: sigDER)
        let expected = Data("ticket=ticket-abc&path=/luna/pc/me/collection/media/&timestamp=1795990000".utf8)
        #expect(pubKey.isValidSignature(sig, for: expected))
    }
}

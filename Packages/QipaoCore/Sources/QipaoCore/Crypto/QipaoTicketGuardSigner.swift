import CryptoKit
import Foundation

/// 基于椭圆曲线密钥对的零信任会话票据防重放签名器
public final class QipaoTicketGuardSigner: @unchecked Sendable {
    public static let shared = QipaoTicketGuardSigner()

    private static let privateKeyDefaultsKey = "local.qipao.bdticket.p256_raw.v1"
    private static let serverDataDefaultsKey = "local.qipao.bdticket.server_data.v1"
    private static let certSNDefaultsKey = "local.qipao.bdticket.server_cert_sn.v1"
    private static let defaultServerCertSN = "533240336124694022040808462028007165443034493949"

    /// 服务端配置下发的受保护路由前缀列表
    private static let protectedPathPrefixes: [String] = [
        "/luna/pc/me/collection/media/",
        "/luna/pc/user/me/privacy/setting/",
        "/luna/pc/me/collection/playlist/",
        "/luna/pc/me/collection/album/",
        "/luna/pc/me/follow/",
        "/luna/pc/me/collection/artist/",
        "/webcast/room/create/",
        "/web/api/media/user/info/",
        "/passport/token/beat/web/",
        "/luna/pc/comments/create/",
        "/luna/pc/comments/action/",
        "/luna/pc/comments/delete/",
        "/luna/pc/me/playlist/media/delete/"
    ]

    private let lock = NSLock()
    private let defaults: UserDefaults
    private var privateKey: P256.Signing.PrivateKey
    private var cachedTicket: String = ""
    private var cachedTsSignRee: String = ""
    private var cachedTsSignWeb: String = ""
    private var cachedSessionID: String = ""
    private var serverCertSN: String

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let rawData = defaults.data(forKey: Self.privateKeyDefaultsKey),
           let loaded = try? P256.Signing.PrivateKey(rawRepresentation: rawData) {
            self.privateKey = loaded
        } else {
            let fresh = P256.Signing.PrivateKey()
            defaults.set(fresh.rawRepresentation, forKey: Self.privateKeyDefaultsKey)
            self.privateKey = fresh
        }

        self.serverCertSN = defaults.string(forKey: Self.certSNDefaultsKey) ?? Self.defaultServerCertSN

        if let dict = defaults.dictionary(forKey: Self.serverDataDefaultsKey) as? [String: String] {
            self.cachedTicket = dict["ticket"] ?? ""
            self.cachedTsSignRee = dict["ts_sign_ree"] ?? ""
            self.cachedTsSignWeb = dict["ts_sign"] ?? ""
            self.cachedSessionID = dict["sessionid"] ?? ""
        }
    }

    public var publicKeyBase64: String {
        lock.lock()
        defer { lock.unlock() }
        return privateKey.publicKey.x963Representation.base64EncodedString()
    }

    /// 判断当前登录会话是否已绑定有效的服务端签名票据
    public func hasBoundTicket(forSessionID sessionID: String) -> Bool {
        guard !sessionID.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        let hasSign = !cachedTsSignRee.isEmpty || !cachedTsSignWeb.isEmpty
        guard hasSign else { return false }
        return cachedSessionID.isEmpty || cachedSessionID == sessionID
    }

    /// 生成扫码与通行证登录请求所需的公钥声明头
    public func providerHeaders() -> [String: String] {
        lock.lock()
        let pub = privateKey.publicKey.x963Representation.base64EncodedString()
        let sn = serverCertSN
        lock.unlock()
        return [
            "bd-ticket-guard-iteration-version": "2",
            "bd-ticket-guard-ree-public-key": pub,
            "bd-ticket-guard-server-cert-sn": sn,
            "bd-ticket-guard-version": "2"
        ]
    }

    /// 通行证下发零信任服务端票据数据时使用的凭据键名
    public static let serverDataCookieName = "bd_ticket_guard_server_data"

    /// 从通行证或业务接口响应头与凭据中提取并绑定服务端票据
    public func absorbResponse(_ http: HTTPURLResponse, activeSessionID: String = "") {
        if let rawB64 = http.value(forHTTPHeaderField: "bd-ticket-guard-server-data"), !rawB64.isEmpty {
            absorbServerData(rawB64, sessionID: activeSessionID)
        }
        var headers: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            if let ks = k as? String, let vs = v as? String { headers[ks] = vs }
        }
        let fallbackURL = http.url ?? QipaoConstants.apiOrigin
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: headers, for: fallbackURL)
        where cookie.name == Self.serverDataCookieName && !cookie.value.isEmpty {
            absorbServerData(cookie.value, sessionID: activeSessionID)
        }
    }

    /// 从本地持久化凭据恢复与当前会话匹配的服务端签名票据
    public func absorbCookieValue(_ cookieValue: String?, sessionID: String) {
        guard let cookieValue, !cookieValue.isEmpty, !sessionID.isEmpty else { return }
        lock.lock()
        let alreadyBound = cachedSessionID == sessionID && !cachedTsSignRee.isEmpty
        lock.unlock()
        guard !alreadyBound else { return }
        absorbServerData(cookieValue, sessionID: sessionID)
    }

    /// 解码百分号编码或安全编码的服务端票据结构
    static func decodeServerData(_ raw: String) -> (ticket: String, tsSignRee: String, tsSign: String)? {
        let decoded = raw.removingPercentEncoding ?? raw
        var b64 = decoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        var entry: [String: Any] = obj
        if let tickets = obj["tickets"] as? [[String: Any]], !tickets.isEmpty {
            entry = tickets.max { lhs, rhs in
                ((lhs["create_time"] as? NSNumber)?.intValue ?? 0) < ((rhs["create_time"] as? NSNumber)?.intValue ?? 0)
            } ?? tickets[0]
        }
        let ticket = (entry["ticket"] as? String) ?? ""
        let tsRee = (entry["ts_sign_ree"] as? String) ?? ""
        let tsWeb = (entry["ts_sign"] as? String) ?? ""
        guard !ticket.isEmpty || !tsRee.isEmpty || !tsWeb.isEmpty else { return nil }
        return (ticket, tsRee, tsWeb)
    }

    private func absorbServerData(_ raw: String, sessionID: String) {
        guard let parsed = Self.decodeServerData(raw) else { return }
        lock.lock()
        if !parsed.ticket.isEmpty { cachedTicket = parsed.ticket }
        if !parsed.tsSignRee.isEmpty { cachedTsSignRee = parsed.tsSignRee }
        if !parsed.tsSign.isEmpty { cachedTsSignWeb = parsed.tsSign }
        if !sessionID.isEmpty { cachedSessionID = sessionID }
        let snapshot: [String: String] = [
            "ticket": cachedTicket,
            "ts_sign_ree": cachedTsSignRee,
            "ts_sign": cachedTsSignWeb,
            "sessionid": cachedSessionID
        ]
        lock.unlock()
        defaults.set(snapshot, forKey: Self.serverDataDefaultsKey)
    }

    public func updateServerCertSN(_ sn: String) {
        guard !sn.isEmpty else { return }
        lock.lock()
        serverCertSN = sn
        lock.unlock()
        defaults.set(sn, forKey: Self.certSNDefaultsKey)
    }

    /// 剥离查询参数并规范化首尾单斜杠签名路径
    static func canonicalSignedPath(_ path: String) -> String {
        let rawPath = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? path
        let leading = rawPath.hasPrefix("/") ? rawPath : "/\(rawPath)"
        return leading.hasSuffix("/") ? leading : "\(leading)/"
    }

    public static func requiresTicketGuard(path: String) -> Bool {
        let normalized = canonicalSignedPath(path)
        return protectedPathPrefixes.contains { normalized.hasPrefix($0) }
    }

    /// 为命中受保护前缀的接口请求生成零信任票据签名头
    public func consumerHeaders(
        forPath path: String,
        sessionID: String,
        timestamp: Int = Int(Date().timeIntervalSince1970)
    ) -> [String: String] {
        guard !sessionID.isEmpty, Self.requiresTicketGuard(path: path) else { return [:] }

        lock.lock()
        let pub = privateKey.publicKey.x963Representation.base64EncodedString()
        let key = privateKey
        let tsRee = cachedTsSignRee
        let tsWeb = cachedTsSignWeb
        let boundSession = cachedSessionID
        let storedTicket = cachedTicket
        lock.unlock()

        guard boundSession.isEmpty || boundSession == sessionID else { return [:] }
        let effectiveTsSign = !tsRee.isEmpty ? tsRee : tsWeb
        guard !effectiveTsSign.isEmpty else { return [:] }

        let slashedPath = Self.canonicalSignedPath(path)
        let ticketValue = !storedTicket.isEmpty ? storedTicket : sessionID
        let message = "ticket=\(ticketValue)&path=\(slashedPath)&timestamp=\(timestamp)"
        guard let sigDER = try? key.signature(for: Data(message.utf8)).derRepresentation else {
            return [:]
        }
        let sigB64 = sigDER.base64EncodedString()

        let payload: [String: Any]
        if !tsRee.isEmpty {
            payload = [
                "req_content": "ticket,path,timestamp",
                "req_sign_ree": sigB64,
                "timestamp": timestamp,
                "ts_sign_ree": tsRee
            ]
        } else {
            payload = [
                "req_content": "ticket,path,timestamp",
                "req_sign": sigB64,
                "timestamp": timestamp,
                "ts_sign": tsWeb
            ]
        }

        guard let payloadData = try? JSONSerialization.data(withJSONObject: payload) else {
            return [:]
        }

        var headers: [String: String] = [
            "bd-ticket-guard-client-data": payloadData.base64EncodedString(),
            "bd-ticket-guard-ree-public-key": pub,
            "bd-ticket-guard-version": "2",
            "bd-ticket-guard-iteration-version": !tsRee.isEmpty ? "2" : "1"
        ]
        if tsRee.isEmpty {
            headers["bd-ticket-guard-web-version"] = "2"
            headers["bd-ticket-guard-web-sign-type"] = "0"
        }
        return headers
    }
}

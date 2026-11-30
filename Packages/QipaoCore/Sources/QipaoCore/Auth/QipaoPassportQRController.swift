import AppKit
import CryptoKit
import Foundation
import Security
import Support
import WebKit

/// 负责汽水与抖音扫码登录及二次安全验证轮询的协调器
@MainActor
public final class QipaoPassportQRController: NSObject, ObservableObject {
    @Published public private(set) var step: QipaoQRLoginStep = .idle
    @Published public private(set) var qrImage: NSImage?

    public var onAuthenticated: (@MainActor () async -> Void)?

    private struct ActiveQRSession {
        var sessionKey: String
        var token: String
        var deviceID: String
        var installID: String
        var msToken: String
        var verifyPortraitID: String
        var cookieHeader: String
        var isFrontier: Bool
        var secondVerifyData: Data?
        var secondVerifyDict: [String: Any]?
        var didAutoOpenVerify: Bool
    }

    private let cookieJar: QipaoCookieJar
    private let identity: QipaoDeviceIdentity
    private var pollTask: Task<Void, Never>?
    private var activeSession: ActiveQRSession?

    public init(
        cookieJar: QipaoCookieJar = .shared,
        identity: QipaoDeviceIdentity = .current()
    ) {
        self.cookieJar = cookieJar
        self.identity = identity
        super.init()
    }

    public func startQRSession() {
        if let prevToken = activeSession?.token, !prevToken.isEmpty {
            QipaoSecondVerifyBridge.shared.clear(token: prevToken)
        }
        pollTask?.cancel()
        step = .generating
        pollTask = Task { [weak self] in
            guard let self else { return }
            await self.createAndPollQRSession()
        }
    }

    public func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    public func openSecondVerifyInBrowser() {
        if case let .needSecondVerify(url, _) = step {
            NSWorkspace.shared.open(url)
        }
    }

    /// 登录完成后从内嵌网页存储提取会话凭证
    public func harvestCookies(from dataStore: WKWebsiteDataStore) async -> Bool {
        let all = await dataStore.httpCookieStore.allCookies()
        cookieJar.mergeHTTPCookies(all, persistChanges: true)
        if cookieJar.hasAuthenticatedSession {
            step = .confirming
            await onAuthenticated?()
            return true
        }
        return false
    }

    // MARK: - 二维码创建与轮询生命周期

    private func createAndPollQRSession() async {
        var qrSession = ActiveQRSession(
            sessionKey: "qr-\(Self.randomHex(byteCount: 16))",
            token: "",
            deviceID: identity.passportDeviceID,
            installID: identity.passportInstallID,
            msToken: Self.randomMsToken(),
            verifyPortraitID: "\(UUID().uuidString.lowercased()).login",
            cookieHeader: "",
            isFrontier: false,
            secondVerifyData: nil,
            secondVerifyDict: nil,
            didAutoOpenVerify: false
        )

        do {
            let (payload, _) = try await requestPassport(
                session: &qrSession,
                method: "GET",
                path: "/passport/web/get_qrcode/",
                extraQuery: [
                    ("next", QipaoConstants.apiOrigin.absoluteString),
                    ("need_logo", "false"),
                    ("need_short_url", "false"),
                    ("is_new_login", "1")
                ],
                formBody: nil
            )

            guard !Task.isCancelled else { return }

            let message = (payload["message"] as? String) ?? ""
            let data = (payload["data"] as? [String: Any]) ?? [:]
            let errorCode = Self.intValue(data["error_code"])
            let token = ((data["token"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let description = ((data["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            guard message == "success", errorCode == 0, !token.isEmpty else {
                let reason = description.isEmpty
                    ? QipaoL10n.s("二维码获取失败（错误码 \(errorCode)）")
                    : QipaoL10n.s(description)
                step = .failed(reason)
                return
            }

            let rawIndexURL = ((data["qrcode_index_url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let scanURL = try Self.officialScanURL(rawIndexURL)

            qrSession.token = token
            qrSession.isFrontier = (data["is_frontier"] as? Bool) ?? false
            activeSession = qrSession

            qrImage = QipaoQRCodeRenderer.makeImage(from: scanURL, pixelSide: 512)
            step = .readyToScan(scanURL: scanURL, token: token)

            await pollQRSession(token: token)
        } catch {
            guard !Task.isCancelled else { return }
            step = .failed(error.localizedDescription)
        }
    }

    private func pollQRSession(token: String) async {
        for _ in 0..<90 {
            // 二次验证窗口完成后立即重发确认请求
            if let current = activeSession,
               current.token == token,
               current.secondVerifyDict != nil,
               QipaoSecondVerifyBridge.shared.isDone(token: token) {
                let done = await completeSecondVerify(token: token)
                if done { return }
            }

            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled,
                  var qrSession = activeSession,
                  qrSession.token == token else {
                return
            }

            if qrSession.secondVerifyDict != nil,
               QipaoSecondVerifyBridge.shared.isDone(token: token) {
                let done = await completeSecondVerify(token: token)
                if done { return }
                continue
            }

            let bodyPairs: [(String, String)] = [
                ("need_logo", "false"),
                ("need_short_url", "false"),
                ("is_frontier", qrSession.isFrontier ? "true" : "false"),
                ("token", token),
                ("is_new_login", "1"),
                ("next", QipaoConstants.apiOrigin.absoluteString)
            ]

            do {
                let (payload, _) = try await requestPassport(
                    session: &qrSession,
                    method: "POST",
                    path: "/passport/web/check_qrconnect/",
                    extraQuery: [],
                    formBody: bodyPairs
                )
                guard !Task.isCancelled, activeSession?.token == token else { return }
                activeSession = qrSession

                let terminal = try await handlePollPayload(payload: payload, session: &qrSession, token: token)
                activeSession = qrSession
                if terminal { return }
            } catch {
                // 单次网络抖动不中断当前扫码轮询循环
                continue
            }
        }

        if activeSession?.token == token {
            step = .expired
        }
    }

    private func handlePollPayload(
        payload: [String: Any],
        session: inout ActiveQRSession,
        token: String
    ) async throws -> Bool {
        let data = (payload["data"] as? [String: Any]) ?? [:]
        let errorCode = Self.intValue(data["error_code"])
        let rawStatus = Self.statusString(data["status"])
        let description = ((data["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if let sid = data["sessionid"] as? String, !sid.isEmpty {
            session.cookieHeader = Self.mergeCookieHeader(session.cookieHeader, pairs: ["sessionid=\(sid)"])
        }

        let confirmed = Self.isConfirmed(data: data, rawStatus: rawStatus)

        // 处理服务端触发的二次安全验证状态
        if errorCode == 2046 {
            let decisionData = (try? JSONSerialization.data(withJSONObject: data)) ?? Data("{}".utf8)
            session.secondVerifyData = decisionData
            session.secondVerifyDict = data
            let generalMap = Dictionary(
                uniqueKeysWithValues: Self.commonParams(for: session, bizTraceID: Self.randomHex(byteCount: 4))
            )
            if let verifyURL = try? QipaoSecondVerifyBridge.shared.register(
                token: token,
                sessionKey: session.sessionKey,
                decisionData: decisionData,
                generalParams: generalMap,
                cookies: session.cookieHeader
            ) {
                step = .needSecondVerify(verifyURL: verifyURL, token: token)
                if !session.didAutoOpenVerify {
                    session.didAutoOpenVerify = true
                    NSWorkspace.shared.open(verifyURL)
                }
            }
            return false
        }

        // 处理二维码过期、超时或用户取消状态
        if errorCode == 2 || ["expired", "expire", "timeout", "cancel", "cancelled"].contains(rawStatus) {
            QipaoSecondVerifyBridge.shared.clear(token: token)
            step = .expired
            return true
        }

        // 遇到频率限制时冷却五秒后继续轮询
        if (errorCode == 7 || description.contains("访问太频繁") || description.contains("操作频繁")) && !confirmed {
            try? await Task.sleep(for: .seconds(5))
            return false
        }

        // 处理非零致命错误码并终止本轮会话
        if errorCode != 0 && !confirmed {
            let msg = description.isEmpty ? QipaoL10n.s("扫码登录失败（错误码 \(errorCode)）") : QipaoL10n.s(description)
            step = .failed(msg)
            return true
        }

        // 手机端已确认授权，写入凭据并完成登录
        if confirmed {
            return try await finishConfirmed(payload: payload, data: data, session: &session, token: token)
        }

        // 区分已扫码待确认与等待扫码状态
        if rawStatus == "scanned" || rawStatus == "2" {
            let avatarStr = data["avatar_url"] as? String
            let nick = (data["screen_name"] as? String) ?? (data["nickname"] as? String)
            step = .scannedWaitingConfirmation(
                avatarURL: avatarStr.flatMap(URL.init(string:)),
                nickname: nick
            )
        }
        return false
    }

    private func completeSecondVerify(token: String) async -> Bool {
        guard var qrSession = activeSession, qrSession.token == token else { return true }
        let updatedCookies = QipaoSecondVerifyBridge.shared.consumeAckAndCookies(token: token)
        if !updatedCookies.isEmpty {
            qrSession.cookieHeader = Self.mergeCookieHeader(qrSession.cookieHeader, pairs: [updatedCookies])
        }

        var bodyPairs: [(String, String)] = [
            ("need_logo", "false"),
            ("need_short_url", "false"),
            ("is_frontier", qrSession.isFrontier ? "true" : "false"),
            ("token", token),
            ("is_new_login", "1"),
            ("next", QipaoConstants.apiOrigin.absoluteString)
        ]
        let bizPairs = Self.normalizeBizParams(qrSession.secondVerifyDict?["biz_params"])
        for pair in bizPairs {
            if let idx = bodyPairs.firstIndex(where: { $0.0 == pair.0 }) {
                bodyPairs[idx] = pair
            } else {
                bodyPairs.append(pair)
            }
        }

        do {
            let (payload, _) = try await requestPassport(
                session: &qrSession,
                method: "POST",
                path: "/passport/web/check_qrconnect/",
                extraQuery: [("isResend", "true")],
                formBody: bodyPairs
            )
            activeSession = qrSession
            let terminal = try await handlePollPayload(payload: payload, session: &qrSession, token: token)
            activeSession = qrSession
            return terminal
        } catch {
            return false
        }
    }

    private func finishConfirmed(
        payload: [String: Any],
        data: [String: Any],
        session: inout ActiveQRSession,
        token: String
    ) async throws -> Bool {
        step = .confirming

        var extraPairs: [String] = []
        for key in ["session_cookie", "cookie"] {
            if let v = data[key] as? String, !v.isEmpty { extraPairs.append(v) }
            if let v = payload[key] as? String, !v.isEmpty { extraPairs.append(v) }
        }
        for key in ["sessionid", "session_id"] {
            if let v = data[key] as? String, !v.isEmpty { extraPairs.append("sessionid=\(v)") }
        }
        if let auth = data["auth"] as? [String: Any] {
            for key in ["sessionid", "session_id"] {
                if let v = auth[key] as? String, !v.isEmpty { extraPairs.append("sessionid=\(v)") }
            }
        }
        session.cookieHeader = Self.mergeCookieHeader(session.cookieHeader, pairs: extraPairs)

        if !Self.hasLoginState(session.cookieHeader),
           let redirectStr = (data["redirect_url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let redirectURL = URL(string: redirectStr) {
            var req = URLRequest(url: redirectURL, timeoutInterval: 25)
            req.httpMethod = "GET"
            req.httpShouldHandleCookies = false
            req.setValue("application/json, text/javascript", forHTTPHeaderField: "Accept")
            req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
            if !session.cookieHeader.isEmpty {
                req.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
            }
            for (hk, hv) in QipaoTicketGuardSigner.shared.providerHeaders() {
                req.setValue(hv, forHTTPHeaderField: hk)
            }
            let transport = QipaoPassportHTTPTransport(initialCookieHeader: session.cookieHeader)
            if let (_, _, merged) = try? await transport.perform(req) {
                session.cookieHeader = merged
            }
        }

        QipaoSecondVerifyBridge.shared.clear(token: token)

        guard Self.hasLoginState(session.cookieHeader) else {
            step = .failed(QipaoL10n.s("手机端已确认，但未获取到登录凭证，请刷新二维码重试"))
            return true
        }

        cookieJar.importRawCookieString(session.cookieHeader, persistChanges: true)
        activeSession = nil
        await onAuthenticated?()
        return true
    }

    // MARK: - 纯网络通行证请求构造

    private func requestPassport(
        session: inout ActiveQRSession,
        method: String,
        path: String,
        extraQuery: [(String, String)],
        formBody: [(String, String)]?
    ) async throws -> ([String: Any], Data) {
        let bizTraceID = Self.randomHex(byteCount: 4)
        var queryMap: [String: String] = [:]
        for (k, v) in Self.commonParams(for: session, bizTraceID: bizTraceID) {
            queryMap[k] = v
        }
        for (k, v) in extraQuery {
            queryMap[k] = v
        }
        let encodedQuery = Self.encodeSortedParams(queryMap)
        guard let url = URL(string: "\(QipaoConstants.apiOrigin.absoluteString)\(path)?\(encodedQuery)") else {
            throw URLError(.badURL)
        }

        var req = URLRequest(url: url, timeoutInterval: 25)
        req.httpMethod = method
        req.httpShouldHandleCookies = false
        req.setValue("application/json, text/javascript", forHTTPHeaderField: "Accept")
        req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(session.verifyPortraitID, forHTTPHeaderField: "x-tt-passport-verify-portrait")
        req.setValue(bizTraceID, forHTTPHeaderField: "x-tt-passport-trace-id")

        if let formBody {
            var bodyMap: [String: String] = [:]
            for (k, v) in formBody {
                bodyMap[k] = v
            }
            let bodyString = Self.encodeSortedParams(bodyMap)
            let bodyData = Data(bodyString.utf8)
            req.httpBody = bodyData
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue(Self.md5HexUpper(bodyData), forHTTPHeaderField: "x-ss-stub")
        }

        if !session.cookieHeader.isEmpty {
            req.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        }
        for (hk, hv) in QipaoTicketGuardSigner.shared.providerHeaders() {
            req.setValue(hv, forHTTPHeaderField: hk)
        }

        let transport = QipaoPassportHTTPTransport(initialCookieHeader: session.cookieHeader)
        let (data, _, mergedCookieHeader) = try await transport.perform(req)
        session.cookieHeader = mergedCookieHeader

        guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        return (parsed, data)
    }

    // MARK: - 确定性编码辅助方法

    nonisolated static func commonParams(for identity: QipaoDeviceIdentity, msToken: String, bizTraceID: String) -> [(String, String)] {
        [
            ("passport_jssdk_version", "2.4.13"),
            ("passport_jssdk_type", "normal"),
            ("is_from_ttaccountsdk", "1"),
            ("aid", QipaoConstants.appID),
            ("language", "zh"),
            ("account_sdk_source", "web"),
            ("p_js_v", "2.4.13"),
            ("p_js_t", "pro"),
            ("p_zt", "3.3.5"),
            ("p_ver", "1.0.29"),
            ("request_host", "app%3A%2F%2Fresources"),
            ("p_bd", "1.0.0.41"),
            ("is_new_login", "1"),
            ("is_from_iesaccountsaas", "1"),
            ("device_platform", "PC"),
            ("version_code", QipaoConstants.versionName),
            ("account_sdk_source_info", "00"),
            ("biz_trace_id", bizTraceID),
            ("device_id", identity.passportDeviceID),
            ("install_id", identity.passportInstallID),
            ("did", identity.passportDeviceID),
            ("iid", identity.passportInstallID),
            ("msToken", msToken)
        ]
    }

    nonisolated private static func commonParams(for session: ActiveQRSession, bizTraceID: String) -> [(String, String)] {
        [
            ("passport_jssdk_version", "2.4.13"),
            ("passport_jssdk_type", "normal"),
            ("is_from_ttaccountsdk", "1"),
            ("aid", QipaoConstants.appID),
            ("language", "zh"),
            ("account_sdk_source", "web"),
            ("p_js_v", "2.4.13"),
            ("p_js_t", "pro"),
            ("p_zt", "3.3.5"),
            ("p_ver", "1.0.29"),
            ("request_host", "app%3A%2F%2Fresources"),
            ("p_bd", "1.0.0.41"),
            ("is_new_login", "1"),
            ("is_from_iesaccountsaas", "1"),
            ("device_platform", "PC"),
            ("version_code", QipaoConstants.versionName),
            ("account_sdk_source_info", "00"),
            ("biz_trace_id", bizTraceID),
            ("device_id", session.deviceID),
            ("install_id", session.installID),
            ("did", session.deviceID),
            ("iid", session.installID),
            ("msToken", session.msToken)
        ]
    }

    /// 原样保留服务端下发的扫码引导链接
    nonisolated static func officialScanURL(_ indexURL: String) throws -> String {
        let trimmed = indexURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let qIndex = trimmed.firstIndex(of: "?") else {
            throw URLError(.badURL)
        }
        let query = trimmed[trimmed.index(after: qIndex)...]
        let hasToken = query.split(separator: "&").contains { pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return parts.count == 2 && parts[0] == "token" && !parts[1].isEmpty
        }
        guard hasToken else {
            throw URLError(.badURL)
        }
        return trimmed
    }

    /// 按键名字典序对表单参数执行百分号编码
    nonisolated static func encodeSortedParams(_ map: [String: String]) -> String {
        map.keys.sorted().map { key in
            "\(queryEscape(key))=\(queryEscape(map[key] ?? ""))"
        }.joined(separator: "&")
    }

    nonisolated static func queryEscape(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.utf8.count)
        for byte in value.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2D, 0x5F, 0x2E, 0x7E:
                out.append(Character(UnicodeScalar(byte)))
            case 0x20:
                out.append("+")
            default:
                out.append(String(format: "%%%02X", byte))
            }
        }
        return out
    }

    nonisolated static func md5HexUpper(_ data: Data) -> String {
        Insecure.MD5.hash(data: data)
            .map { String(format: "%02X", $0) }
            .joined()
    }

    /// 生成八十八字节随机安全令牌编码串
    nonisolated static func randomMsToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 88)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let base64url = Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "\(base64url)=="
    }

    nonisolated static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func hasLoginState(_ cookieHeader: String) -> Bool {
        let loginNames: Set<String> = ["sessionid", "sessionid_ss", "sid_guard", "sid_tt"]
        for part in cookieHeader.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let name = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
            let val = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if loginNames.contains(name) && !val.isEmpty {
                return true
            }
        }
        return false
    }

    nonisolated static func mergeCookieHeader(_ current: String, pairs: [String]) -> String {
        let ignored: Set<String> = [
            "path", "domain", "expires", "max-age", "samesite", "secure", "httponly", "priority"
        ]
        var orderedKeys: [String] = []
        var values: [String: String] = [:]

        for raw in [current] + pairs {
            for part in raw.components(separatedBy: ";") {
                let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let eq = piece.firstIndex(of: "=") else { continue }
                let name = String(piece[..<eq]).trimmingCharacters(in: .whitespaces)
                let val = String(piece[piece.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !val.isEmpty, !ignored.contains(name.lowercased()) else {
                    continue
                }
                if values[name] == nil {
                    orderedKeys.append(name)
                }
                values[name] = val
            }
        }

        return orderedKeys.compactMap { key in
            guard let val = values[key] else { return nil }
            return "\(key)=\(val)"
        }.joined(separator: "; ")
    }

    nonisolated static func normalizeBizParams(_ raw: Any?) -> [(String, String)] {
        guard let raw, !(raw is NSNull) else { return [] }
        if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return [] }
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                return normalizeBizParams(obj)
            }
            return trimmed.split(separator: "&").compactMap { item in
                let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { return nil }
                let key = String(parts[0]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(parts[0])
                let val = String(parts[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(parts[1])
                return key.isEmpty ? nil : (key, val)
            }
        }
        if let dict = raw as? [String: Any] {
            return dict.keys.sorted().compactMap { key in
                guard let value = dict[key], !(value is NSNull) else { return nil }
                if let str = value as? String {
                    return (key, str)
                }
                if JSONSerialization.isValidJSONObject(value),
                   let data = try? JSONSerialization.data(withJSONObject: value) {
                    return (key, String(decoding: data, as: UTF8.self))
                }
                return (key, "\(value)")
            }
        }
        return []
    }

    nonisolated private static func isConfirmed(data: [String: Any], rawStatus: String) -> Bool {
        if ["3", "confirmed", "success"].contains(rawStatus) { return true }
        if (data["logged_in"] as? Bool) == true { return true }
        if data["session_cookie"] != nil && !(data["session_cookie"] is NSNull) { return true }
        return false
    }

    nonisolated private static func statusString(_ value: Any?) -> String {
        if let str = value as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        if let num = value as? NSNumber {
            return num.stringValue
        }
        return ""
    }

    nonisolated private static func intValue(_ value: Any?) -> Int {
        if let intVal = value as? Int { return intVal }
        if let num = value as? NSNumber { return num.intValue }
        if let str = value as? String, let parsed = Int(str) { return parsed }
        return 0
    }
}

// MARK: - 感知重定向的隔离传输层

/// 拦截所有重定向响应头以完整收集跨域登录凭据的会话传输器
final class QipaoPassportHTTPTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var cookieHeader: String

    init(initialCookieHeader: String) {
        self.cookieHeader = initialCookieHeader
        super.init()
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse, String) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        absorbResponseCookies(http)
        return (data, http, snapshotCookieHeader())
    }

    private func snapshotCookieHeader() -> String {
        lock.withLock { cookieHeader }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        absorbResponseCookies(response)
        var next = request
        next.httpShouldHandleCookies = false
        next.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")

        lock.lock()
        let currentCookies = cookieHeader
        lock.unlock()
        if !currentCookies.isEmpty {
            next.setValue(currentCookies, forHTTPHeaderField: "Cookie")
        }
        for (hk, hv) in QipaoTicketGuardSigner.shared.providerHeaders() {
            next.setValue(hv, forHTTPHeaderField: hk)
        }
        completionHandler(next)
    }

    private func absorbResponseCookies(_ response: HTTPURLResponse) {
        let fallbackURL = response.url ?? QipaoConstants.apiOrigin
        var headers: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                headers[ks] = vs
            }
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: headers, for: fallbackURL)
        var detectedSID = ""
        for cookie in parsed where cookie.name == "sessionid" || cookie.name == "sessionid_ss" {
            if !cookie.value.isEmpty && cookie.value != "deleted" {
                detectedSID = cookie.value
                break
            }
        }
        QipaoTicketGuardSigner.shared.absorbResponse(response, activeSessionID: detectedSID)
        guard !parsed.isEmpty else { return }
        let pairs = parsed.compactMap { cookie -> String? in
            if cookie.value.isEmpty || cookie.value == "deleted" { return nil }
            return "\(cookie.name)=\(cookie.value)"
        }
        guard !pairs.isEmpty else { return }

        lock.lock()
        cookieHeader = QipaoPassportQRController.mergeCookieHeader(cookieHeader, pairs: pairs)
        lock.unlock()
    }
}

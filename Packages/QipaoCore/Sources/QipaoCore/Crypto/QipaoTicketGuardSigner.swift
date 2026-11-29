import CryptoKit
import Foundation

/// ByteDance Zero-Trust Session Guard (`bd-ticket-guard` v2, NIST P-256 ECDSA) matching `@byted/bdticket-pc` (`iteration-version = 2`).
///
/// Protocol summary:
/// 1. Maintains a persistent NIST P-256 signing keypair (`x963Representation` 65-byte uncompressed public key -> Base64).
/// 2. Attaches `bd-ticket-guard-ree-public-key`, `bd-ticket-guard-version: 2`, `bd-ticket-guard-iteration-version: 2`,
///    and `bd-ticket-guard-server-cert-sn` on Passport login/exchange requests (`/passport/web/check_qrconnect/`, redirects, etc.)
///    so Passport binds the session and returns `bd-ticket-guard-server-data` (`ticket` + `ts_sign_ree` / `ts_sign`).
/// 3. Absorbs `bd-ticket-guard-server-data` from any Passport or GoAPI HTTP response and persists it alongside the keypair.
/// 4. Signs all `ree_path` GoAPI mutations (`/luna/pc/comments/action`, `/luna/pc/comments/create`, `/luna/pc/comments/delete`,
///    `/luna/pc/me/collection/*`, `/luna/pc/me/follow`, `/luna/pc/me/playlist/media/delete`, `/luna/pc/user/me/privacy/setting`)
///    with `ticket=<ticket>&path=<path>&timestamp=<unix_sec>` (`DER` ECDSA-SHA256 Base64).
public final class QipaoTicketGuardSigner: @unchecked Sendable {
    public static let shared = QipaoTicketGuardSigner()

    private static let privateKeyDefaultsKey = "local.qipao.bdticket.p256_raw.v1"
    private static let serverDataDefaultsKey = "local.qipao.bdticket.server_data.v1"
    private static let certSNDefaultsKey = "local.qipao.bdticket.server_cert_sn.v1"
    private static let defaultServerCertSN = "533240336124694022040808462028007165443034493949"

    /// 源自 `https://conf.qishui.com/service/settings/v3/`（`config_version: 20251029.1`）的 `ree_path` 受保护路由前缀（统一以 `/` 结尾）。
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

    /// True when the current authenticated `sessionid` has a bound `ts_sign_ree` / `ts_sign` from Passport.
    public func hasBoundTicket(forSessionID sessionID: String) -> Bool {
        guard !sessionID.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        let hasSign = !cachedTsSignRee.isEmpty || !cachedTsSignWeb.isEmpty
        guard hasSign else { return false }
        return cachedSessionID.isEmpty || cachedSessionID == sessionID
    }

    /// Headers attached to Passport login / QR confirmation / redirect requests so Passport binds `publicKeyBase64`
    /// and returns `bd-ticket-guard-server-data`.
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

    /// 服务端数据在 Cookie 中的名称。Passport 登录完成后，`bd-ticket-guard-server-data` 实际以
    /// `Set-Cookie: bd_ticket_guard_server_data=<base64(JSON)>` 下发（而不是响应头），旧实现只读响应头，
    /// 导致 `ts_sign_ree` 永远无法落地、`/luna/pc/comments/action` 的点赞被服务端静默丢弃。
    public static let serverDataCookieName = "bd_ticket_guard_server_data"

    /// Absorbs `bd-ticket-guard-server-data` from any Passport or GoAPI HTTP response (header or `Set-Cookie`).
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

    /// 从已持久化的 Cookie 值补录服务端数据（已登录的会话重启后、或 Cookie 先于响应头被保存时使用）。
    /// 仅当该票据与 `sessionID` 匹配时才采用；解析失败时静默忽略，保持未绑定状态。
    public func absorbCookieValue(_ cookieValue: String?, sessionID: String) {
        guard let cookieValue, !cookieValue.isEmpty, !sessionID.isEmpty else { return }
        lock.lock()
        let alreadyBound = cachedSessionID == sessionID && !cachedTsSignRee.isEmpty
        lock.unlock()
        guard !alreadyBound else { return }
        absorbServerData(cookieValue, sessionID: sessionID)
    }

    /// 解析 `bd-ticket-guard-server-data` / `bd_ticket_guard_server_data`（URL 编码或标准/URL-safe Base64 的 JSON）。
    /// 兼容两种结构：扁平 `{ticket, ts_sign_ree, ts_sign}` 与 `{tickets:[{ticket, ts_sign_ree, ts_sign, create_time}]}`（取最新）。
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

    /// 对齐官方 `bdticket.node` 中 `req_sign_content_with` 的 `slash_path` 规范化：剥离查询串并确保首尾均带单个 `/`。
    static func canonicalSignedPath(_ path: String) -> String {
        let rawPath = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? path
        let leading = rawPath.hasPrefix("/") ? rawPath : "/\(rawPath)"
        return leading.hasSuffix("/") ? leading : "\(leading)/"
    }

    public static func requiresTicketGuard(path: String) -> Bool {
        let normalized = canonicalSignedPath(path)
        return protectedPathPrefixes.contains { normalized.hasPrefix($0) }
    }

    /// 当 `path` 命中 `ree_path` 且当前会话存在已绑定的 `ts_sign_ree` / `ts_sign` 时，生成 `bd-ticket-guard-*` 请求头。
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

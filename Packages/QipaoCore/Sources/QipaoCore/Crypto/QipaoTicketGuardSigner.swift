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

    /// Canonical `ree_path` list from `https://conf.qishui.com/service/settings/v3/` (`config_version: 20251029.1`).
    private static let protectedPathPrefixes: [String] = [
        "/luna/pc/me/collection/media",
        "/luna/pc/user/me/privacy/setting",
        "/luna/pc/me/collection/playlist",
        "/luna/pc/me/collection/album",
        "/luna/pc/me/follow",
        "/luna/pc/me/collection/artist",
        "/luna/pc/comments/create",
        "/luna/pc/comments/action",
        "/luna/pc/comments/delete",
        "/luna/pc/me/playlist/media/delete"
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

    /// Absorbs `bd-ticket-guard-server-data` from any Passport or GoAPI HTTP response.
    public func absorbResponse(_ http: HTTPURLResponse, activeSessionID: String = "") {
        guard let rawB64 = http.value(forHTTPHeaderField: "bd-ticket-guard-server-data"),
              !rawB64.isEmpty,
              let jsonData = Data(base64Encoded: rawB64),
              let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return
        }

        let tsRee = (obj["ts_sign_ree"] as? String) ?? ""
        let tsWeb = (obj["ts_sign"] as? String) ?? ""
        let ticket = (obj["ticket"] as? String) ?? ""
        guard !tsRee.isEmpty || !tsWeb.isEmpty || !ticket.isEmpty else { return }

        lock.lock()
        if !ticket.isEmpty { cachedTicket = ticket }
        if !tsRee.isEmpty { cachedTsSignRee = tsRee }
        if !tsWeb.isEmpty { cachedTsSignWeb = tsWeb }
        if !activeSessionID.isEmpty { cachedSessionID = activeSessionID }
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

    public static func requiresTicketGuard(path: String) -> Bool {
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        return protectedPathPrefixes.contains { normalized.hasPrefix($0) }
    }

    /// Generates `bd-ticket-guard-*` headers for `path` when `path` is in `ree_path` and a bound `ts_sign` is available.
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

        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        let ticketValue = (!tsRee.isEmpty || storedTicket.isEmpty) ? sessionID : storedTicket
        let message = "ticket=\(ticketValue)&path=\(cleanPath)&timestamp=\(timestamp)"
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

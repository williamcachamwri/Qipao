import Foundation

/// Thread-safe cookie jar managing `.qishui.com` authentication cookies (`sessionid`, `sid_tt`, `ssid_ucp_v1`, `ttwid`, `odin_tt`)
/// with automatic `Set-Cookie` rotation and Keychain + Application Support persistence.
public final class QipaoCookieJar: @unchecked Sendable {
    public static let shared = QipaoCookieJar()

    private static let keychainAccount = "qipao.cookies.v1"
    private static let authCookieKeys: Set<String> = [
        "sessionid", "sessionid_ss", "sid_guard", "sid_tt", "ssid_ucp_v1", "sid_ucp_v1"
    ]

    private let lock = NSLock()
    private var cookies: [String: String] = [:]

    public init(loadPersisted: Bool = true) {
        if loadPersisted {
            restore()
        }
    }

    /// True when at least one authenticated Passport session token is present and non-empty.
    public var hasAuthenticatedSession: Bool {
        lock.lock()
        defer { lock.unlock() }
        return Self.authCookieKeys.contains { key in
            guard let val = cookies[key] else { return false }
            return !val.isEmpty
        }
    }

    /// Serialized `Cookie` HTTP header value (`k1=v1; k2=v2`).
    public var cookieHeaderValue: String {
        lock.lock()
        defer { lock.unlock() }
        return cookies
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }

    public var allCookies: [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return cookies
    }

    /// Imports a raw `Cookie:` header string (or `Set-Cookie` lines / JSON cookie map).
    @discardableResult
    public func importRawCookieString(_ raw: String, persistChanges: Bool = true) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        var parsed: [String: String] = [:]

        // Support JSON object `{ "sessionid": "..." }` or `{ "cookie": "..." }`
        if trimmed.first == "{", let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let innerCookie = obj["cookie"] as? String {
                return importRawCookieString(innerCookie, persistChanges: persistChanges)
            }
            for (k, v) in obj {
                if let str = v as? String, !str.isEmpty {
                    parsed[k] = str
                }
            }
        } else {
            let cleaned: String
            if trimmed.lowercased().hasPrefix("cookie:") {
                cleaned = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            } else {
                cleaned = trimmed
            }
            for pair in cleaned.components(separatedBy: ";") {
                let piece = pair.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let eq = piece.firstIndex(of: "=") else { continue }
                let name = String(piece[..<eq]).trimmingCharacters(in: .whitespaces)
                let value = String(piece[piece.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !value.isEmpty,
                      !Self.ignoredAttributes.contains(name.lowercased()) else { continue }
                parsed[name] = value
            }
        }

        guard !parsed.isEmpty else { return false }
        lock.lock()
        for (k, v) in parsed {
            cookies[k] = v
        }
        lock.unlock()

        if persistChanges {
            persist()
        }
        return Self.authCookieKeys.contains { parsed[$0]?.isEmpty == false }
    }

    /// Absorbs `[HTTPCookie]` harvested from `WKHTTPCookieStore` or `HTTPURLResponse`.
    public func mergeHTTPCookies(_ httpCookies: [HTTPCookie], persistChanges: Bool = true) {
        guard !httpCookies.isEmpty else { return }
        var changed = false
        lock.lock()
        for cookie in httpCookies {
            let domain = cookie.domain.lowercased()
            guard domain.contains("qishui.com")
                || domain.contains("douyin.com")
                || domain.contains("zijieapi.com")
                || domain.contains("snssdk.com")
                || domain.isEmpty else {
                continue
            }
            if cookie.value.isEmpty || cookie.value == "deleted" {
                if cookies.removeValue(forKey: cookie.name) != nil {
                    changed = true
                }
            } else if cookies[cookie.name] != cookie.value {
                cookies[cookie.name] = cookie.value
                changed = true
            }
        }
        lock.unlock()
        if changed, persistChanges {
            persist()
        }
    }

    /// Absorbs `Set-Cookie` headers from a Qipao API `HTTPURLResponse`.
    public func absorbResponse(_ response: HTTPURLResponse) {
        guard let url = response.url else { return }
        var stringHeaders: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                stringHeaders[ks] = vs
            }
        }
        let received = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url)
        mergeHTTPCookies(received, persistChanges: true)
    }

    public func clear() {
        lock.lock()
        cookies.removeAll()
        lock.unlock()
        QipaoKeychainStore.delete(account: Self.keychainAccount)
        try? FileManager.default.removeItem(at: Self.fallbackFileURL)
    }

    private func persist() {
        let snapshot = allCookies
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if QipaoKeychainStore.writeData(data, account: Self.keychainAccount) {
            // Clean up legacy plaintext cookie file once sealed in the 0600 AES-GCM vault
            if FileManager.default.fileExists(atPath: Self.fallbackFileURL.path) {
                try? FileManager.default.removeItem(at: Self.fallbackFileURL)
            }
        } else {
            try? data.write(to: Self.fallbackFileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.fallbackFileURL.path)
        }
    }

    private func restore() {
        var data = QipaoKeychainStore.readData(account: Self.keychainAccount)
        if data == nil, let legacyData = try? Data(contentsOf: Self.fallbackFileURL) {
            data = legacyData
            // Seamlessly migrate legacy v0.1.x session into the zero-prompt AES-GCM vault
            if QipaoKeychainStore.writeData(legacyData, account: Self.keychainAccount) {
                try? FileManager.default.removeItem(at: Self.fallbackFileURL)
            }
        }
        guard let data,
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        lock.lock()
        cookies = decoded
        lock.unlock()
    }

    private static var fallbackFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Qipao", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("session-cookies.json")
    }

    private static let ignoredAttributes: Set<String> = [
        "path", "domain", "expires", "max-age", "secure", "httponly", "samesite", "priority"
    ]
}

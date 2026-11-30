import Foundation

/// 支持响应头自动轮换与硬件加密持久化的线程安全会话凭据罐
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

    /// 判断当前凭据罐是否持有非空的已登录通行证令牌
    public var hasAuthenticatedSession: Bool {
        lock.lock()
        defer { lock.unlock() }
        return Self.authCookieKeys.contains { key in
            guard let val = cookies[key] else { return false }
            return !val.isEmpty
        }
    }

    /// 序列化为标准请求头格式的全部会话凭据字符串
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

    /// 导入原始凭据请求头、响应设置行或键值映射文本
    @discardableResult
    public func importRawCookieString(_ raw: String, persistChanges: Bool = true) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        var parsed: [String: String] = [:]

        // 兼容解析键值对象格式的会话凭据文本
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

    /// 合并网页视图或网络响应提取的凭据数组并按需落盘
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

    /// 从业务接口响应头吸收并更新滚动会话凭据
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
            // 凭据成功封存至加密保险箱后立即清理旧版明文残留文件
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
            // 将旧版会话平滑迁移至零弹窗硬件绑定加密保险箱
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

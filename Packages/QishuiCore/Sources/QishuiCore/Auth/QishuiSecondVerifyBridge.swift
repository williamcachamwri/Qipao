import Darwin
import Foundation
import Support

/// Loopback-only (`127.0.0.1:0`) Second-Verify (`error_code=2046`) bridge ported from `sodahub-org/libresoda` (`http_login.rs`).
/// Hosts official `security_host.html` + `ucWebSecondVerify` assets and proxies whitelisted HTTPS verification calls
/// using the active QR session's cookie jar without exposing cookies to foreign origins.
final class QishuiSecondVerifyBridge: @unchecked Sendable {
    static let shared = QishuiSecondVerifyBridge()

    private struct Entry {
        var sessionKey: String
        var decisionJSON: String
        var generalJSON: String
        var cookies: String
        var done: Bool
    }

    private static let allowedHosts: Set<String> = [
        "api.qishui.com",
        "auth.zijieapi.com",
        "bff-pc.qishui.com"
    ]

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var boundPort: UInt16 = 0
    private var entries: [String: Entry] = [:]

    private init() {}

    func register(
        token: String,
        sessionKey: String,
        decisionData: Data,
        generalParams: [String: String],
        cookies: String
    ) throws -> URL {
        let port = try ensureServerStarted()
        let decisionJSON = String(decoding: decisionData, as: UTF8.self)
        let generalData = (try? JSONSerialization.data(withJSONObject: generalParams)) ?? Data("{}".utf8)
        let generalJSON = String(decoding: generalData, as: UTF8.self)

        lock.lock()
        entries[token] = Entry(
            sessionKey: sessionKey,
            decisionJSON: decisionJSON,
            generalJSON: generalJSON,
            cookies: cookies,
            done: false
        )
        lock.unlock()

        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = "127.0.0.1"
        comps.port = Int(port)
        comps.path = "/security_host.html"
        comps.queryItems = [
            URLQueryItem(name: "key", value: token),
            URLQueryItem(name: "bridgeRoot", value: "/verify")
        ]
        guard let url = comps.url else {
            throw URLError(.badURL)
        }
        return url
    }

    func isDone(token: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries[token]?.done ?? false
    }

    func consumeAckAndCookies(token: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = entries[token] else { return "" }
        entry.done = false
        entries[token] = entry
        return entry.cookies
    }

    func clear(token: String) {
        lock.lock()
        entries.removeValue(forKey: token)
        lock.unlock()
    }

    // MARK: - Loopback Server

    private func ensureServerStarted() throws -> UInt16 {
        lock.lock()
        if listenFD >= 0, boundPort > 0 {
            let p = boundPort
            lock.unlock()
            return p
        }
        lock.unlock()

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            throw URLError(.cannotOpenFile)
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, Darwin.listen(fd, 16) == 0 else {
            Darwin.close(fd)
            throw URLError(.cannotConnectToHost)
        }

        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &len)
            }
        }
        let port = UInt16(bigEndian: bound.sin_port)

        lock.lock()
        listenFD = fd
        boundPort = port
        lock.unlock()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            while true {
                var clientAddr = sockaddr_in()
                var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.accept(fd, $0, &clientLen)
                    }
                }
                if clientFD < 0 { continue }
                guard let bridge = self else {
                    Darwin.close(clientFD)
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    bridge.handleClient(fd: clientFD)
                }
            }
        }

        return port
    }

    private func handleClient(fd: Int32) {
        defer { Darwin.close(fd) }

        var nosig: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosig, socklen_t(MemoryLayout<Int32>.size))

        guard let (method, rawPath, body) = readHTTPRequest(fd: fd) else {
            writeHTTPResponse(fd: fd, status: 400, contentType: "text/plain; charset=utf-8", body: Data("bad request".utf8))
            return
        }

        let path = rawPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "/"

        switch (method, path) {
        case ("GET", "/"), ("GET", "/security_host.html"):
            serveStaticAsset(fd: fd, name: "security_host.html", contentType: "text/html; charset=utf-8")
        case ("GET", "/sdk-glue.js"):
            serveStaticAsset(fd: fd, name: "sdk-glue.js", contentType: "text/javascript; charset=utf-8")
        case ("GET", "/bdms.js"):
            serveStaticAsset(fd: fd, name: "bdms.js", contentType: "text/javascript; charset=utf-8")
        case ("GET", "/react.js"):
            serveStaticAsset(fd: fd, name: "react.js", contentType: "text/javascript; charset=utf-8")
        case ("GET", "/react-dom.js"):
            serveStaticAsset(fd: fd, name: "react-dom.js", contentType: "text/javascript; charset=utf-8")
        case ("POST", "/verify/start"), ("POST", "/admin/qr/qishui/verify/start"):
            writeHTTPResponse(fd: fd, status: 200, contentType: "application/json", body: handleVerifyStart(body: body))
        case ("POST", "/verify/complete"), ("POST", "/admin/qr/qishui/verify/complete"):
            writeHTTPResponse(fd: fd, status: 200, contentType: "application/json", body: handleVerifyComplete(body: body))
        case ("POST", "/verify/request"), ("POST", "/admin/qr/qishui/verify/request"):
            writeHTTPResponse(fd: fd, status: 200, contentType: "application/json", body: handleVerifyRequest(body: body))
        default:
            writeHTTPResponse(fd: fd, status: 404, contentType: "text/plain; charset=utf-8", body: Data("not found".utf8))
        }
    }

    private func serveStaticAsset(fd: Int32, name: String, contentType: String) {
        if let dir = Bundle.module.url(forResource: "SecurityHost", withExtension: nil),
           let data = try? Data(contentsOf: dir.appendingPathComponent(name)) {
            writeHTTPResponse(fd: fd, status: 200, contentType: contentType, body: data)
        } else {
            writeHTTPResponse(fd: fd, status: 404, contentType: "text/plain; charset=utf-8", body: Data("asset missing".utf8))
        }
    }

    private func handleVerifyStart(body: Data) -> Data {
        let key = extractKey(from: body)
        lock.lock()
        let entry = entries[key]
        lock.unlock()
        guard let entry else {
            return bridgeError("汽水二维码会话已过期，请重新生成二维码")
        }
        let json = """
        {"success":true,"data":{"decision":\(entry.decisionJSON),"generalParams":\(entry.generalJSON)}}
        """
        return Data(json.utf8)
    }

    private func handleVerifyComplete(body: Data) -> Data {
        let key = extractKey(from: body)
        lock.lock()
        defer { lock.unlock() }
        guard var entry = entries[key] else {
            return bridgeError("汽水二维码会话已过期，请重新生成二维码")
        }
        entry.done = true
        entries[key] = entry
        return Data(#"{"success":true}"#.utf8)
    }

    private func handleVerifyRequest(body: Data) -> Data {
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let key = (obj["key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let spec = obj["request"] as? [String: Any] else {
            return bridgeError("验证请求无法解析")
        }

        lock.lock()
        let currentCookies = entries[key]?.cookies
        lock.unlock()
        guard let cookies = currentCookies else {
            return bridgeError("汽水二维码会话已过期，请重新生成二维码")
        }

        let rawURL = (spec["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let safeURL = Self.validatedVerifyTarget(rawURL) else {
            return bridgeError("验证请求目标不受支持")
        }

        let method = (spec["method"] as? String ?? "GET").uppercased()
        var req = URLRequest(url: safeURL, timeoutInterval: 60)
        req.httpMethod = method
        req.httpShouldHandleCookies = false

        if let headerMap = spec["headers"] as? [String: Any] {
            let blocked: Set<String> = ["cookie", "host", "content-length", "origin", "referer"]
            for (k, v) in headerMap where !blocked.contains(k.lowercased()) {
                req.setValue("\(v)", forHTTPHeaderField: k)
            }
        }
        if !cookies.isEmpty {
            req.setValue(cookies, forHTTPHeaderField: "Cookie")
        }
        if let bodyStr = spec["body"] as? String {
            req.httpBody = Data(bodyStr.utf8)
        }

        let sema = DispatchSemaphore(value: 0)
        let transport = QishuiPassportHTTPTransport(initialCookieHeader: cookies)
        final class Box: @unchecked Sendable {
            var result: Result<(Data, HTTPURLResponse, String), Error>?
        }
        let box = Box()
        Task {
            do {
                let res = try await transport.perform(req)
                box.result = .success(res)
            } catch {
                box.result = .failure(error)
            }
            sema.signal()
        }
        _ = sema.wait(timeout: .now() + 65)

        switch box.result {
        case let .success((respData, httpResp, mergedCookies)):
            lock.lock()
            if var entry = entries[key] {
                entry.cookies = mergedCookies
                entries[key] = entry
            }
            lock.unlock()

            var headerLines: [String] = []
            for (hk, hv) in httpResp.allHeaderFields {
                headerLines.append("\(hk): \(hv)")
            }
            let payload: [String: Any] = [
                "ok": true,
                "status": httpResp.statusCode,
                "body": String(decoding: respData, as: UTF8.self),
                "responseURL": httpResp.url?.absoluteString ?? safeURL.absoluteString,
                "headers": headerLines.joined(separator: "\r\n")
            ]
            return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)

        case let .failure(error):
            let payload: [String: Any] = [
                "ok": false,
                "status": 0,
                "body": "",
                "responseURL": "",
                "headers": "",
                "error": error.localizedDescription
            ]
            return (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)

        case .none:
            return bridgeError("验证请求超时")
        }
    }

    static func validatedVerifyTarget(_ raw: String) -> URL? {
        let cleaned = raw.filter { $0 != "\t" && $0 != "\n" && $0 != "\r" }
        guard let colonIdx = cleaned.firstIndex(of: ":") else { return nil }
        let afterScheme = cleaned[cleaned.index(after: colonIdx)...]
            .drop { $0 == "/" || $0 == "\\" }
        let authority = afterScheme.prefix { $0 != "/" && $0 != "\\" && $0 != "?" && $0 != "#" }
        if authority.contains("@") { return nil }

        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              url.user == nil,
              url.password == nil,
              let host = url.host?.lowercased(),
              allowedHosts.contains(host) else {
            return nil
        }
        return url
    }

    private func extractKey(from body: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let key = obj["key"] as? String else {
            return ""
        }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func bridgeError(_ message: String) -> Data {
        let obj: [String: Any] = ["success": false, "error": QishuiL10n.s(message)]
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data(#"{"success":false}"#.utf8)
    }

    private func readHTTPRequest(fd: Int32) -> (String, String, Data)? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        let separator = Data("\r\n\r\n".utf8)
        var headerEnd: Int?

        while headerEnd == nil {
            if buffer.count > 65_536 { return nil }
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n <= 0 { return nil }
            buffer.append(contentsOf: chunk[0..<n])
            if let range = buffer.range(of: separator) {
                headerEnd = range.lowerBound
            }
        }

        guard let end = headerEnd else { return nil }
        let headStr = String(decoding: buffer[0..<end], as: UTF8.self)
        let lines = headStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        var contentLength = 0
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            if name.caseInsensitiveCompare("Content-Length") == .orderedSame {
                let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                contentLength = Int(val) ?? 0
            }
        }
        if contentLength > 1_048_576 { return nil }

        var body = Data(buffer[(end + 4)...])
        while body.count < contentLength {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n <= 0 { break }
            body.append(contentsOf: chunk[0..<n])
        }
        if body.count > contentLength {
            body = body.prefix(contentLength)
        }
        return (method, path, body)
    }

    private func writeHTTPResponse(fd: Int32, status: Int, contentType: String, body: Data) {
        let reason = status == 200 ? "OK" : (status == 404 ? "Not Found" : "Bad Request")
        let header =
            "HTTP/1.1 \(status) \(reason)\r\n" +
            "Content-Type: \(contentType)\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Cache-Control: no-store\r\n" +
            "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: sent), rawBuf.count - sent)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}

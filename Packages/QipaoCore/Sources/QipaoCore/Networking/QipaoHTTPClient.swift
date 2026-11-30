import Foundation
import OSLog

/// 服务端返回登录态远程失效状态码时广播的全局通知名
public extension Notification.Name {
    static let qipaoSessionDidExpire = Notification.Name("local.qipao.sessionDidExpire")
}

/// 集成请求体摘要、零信任票据与应用级签名的汽水核心网络客户端
public final class QipaoHTTPClient: Sendable {
    public static let shared = QipaoHTTPClient()

    private static let signingLog = Logger(subsystem: "local.qipao", category: "signing")

    public let cookieJar: QipaoCookieJar
    public let identity: QipaoDeviceIdentity
    public let signatureProvider: any QipaoSignatureProvider
    private let urlSession: URLSession

    public init(
        cookieJar: QipaoCookieJar = .shared,
        identity: QipaoDeviceIdentity = .current(),
        urlSession: URLSession? = nil,
        signatureProvider: any QipaoSignatureProvider = QipaoSignatureBackendSelector.shared
    ) {
        self.cookieJar = cookieJar
        self.identity = identity
        self.signatureProvider = signatureProvider
        if let urlSession {
            self.urlSession = urlSession
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 60
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            self.urlSession = URLSession(configuration: config)
        }
        // 预热：与历史行为一致，在构造时完成签名后端初始化与校验；失败原因在首次签名时显式抛出。
        try? signatureProvider.prepare(deviceID: identity.deviceID)
    }

    /// 发送带签名的查询请求并将响应解码为目标模型
    public func get<T: Decodable>(
        _ path: String,
        query: [String: String] = [:],
        extraQueryItems: [URLQueryItem] = []
    ) async throws -> T {
        let data = try await sendRaw(
            method: "GET",
            path: path,
            query: query,
            extraQueryItems: extraQueryItems,
            jsonBody: nil
        )
        return try Self.makeDecoder().decode(T.self, from: data)
    }

    /// 发送带可编码请求体与签名的提交请求并解码响应模型
    public func post<Body: Encodable, T: Decodable>(
        _ path: String,
        query: [String: String] = [:],
        body: Body
    ) async throws -> T {
        let bodyData = try JSONEncoder().encode(body)
        let data = try await sendRaw(method: "POST", path: path, query: query, jsonBody: bodyData)
        return try Self.makeDecoder().decode(T.self, from: data)
    }

    /// 发送带原始字典请求体与签名的提交请求并解码响应模型
    public func postDictionary<T: Decodable>(
        _ path: String,
        query: [String: String] = [:],
        body: [String: Any]
    ) async throws -> T {
        let bodyData = try JSONSerialization.data(withJSONObject: body, options: [])
        let data = try await sendRaw(method: "POST", path: path, query: query, jsonBody: bodyData)
        return try Self.makeDecoder().decode(T.self, from: data)
    }

    /// 发送带签名的底层网络请求并返回经校验的响应字节流
    public func sendRaw(
        method: String,
        path: String,
        query: [String: String] = [:],
        extraQueryItems: [URLQueryItem] = [],
        jsonBody: Data? = nil
    ) async throws -> Data {
        guard var components = URLComponents(url: QipaoConstants.apiOrigin, resolvingAgainstBaseURL: false) else {
            throw QipaoAPIError.invalidURL(path)
        }
        components.path = path.hasPrefix("/") ? path : "/\(path)"

        var mergedQuery = commonQueryParameters()
        for (k, v) in query {
            mergedQuery[k] = v
        }
        var items = mergedQuery
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(contentsOf: extraQueryItems)
        components.queryItems = items

        guard let url = components.url else {
            throw QipaoAPIError.invalidURL(path)
        }

        var headers: [String: String] = [
            "User-Agent": QipaoConstants.userAgent,
            "Accept": "application/json, text/plain, */*",
            "x-luna-background-type": "foreground",
            "x-luna-is-background-req": "0",
            "x-luna-is-local-user": cookieJar.hasAuthenticatedSession ? "1" : "0"
        ]

        let cookieHeader = cookieJar.cookieHeaderValue
        if !cookieHeader.isEmpty {
            headers["Cookie"] = cookieHeader
        }

        if method != "GET", let jsonBody {
            headers["Content-Type"] = "application/json; charset=utf-8"
            headers["X-SS-STUB"] = QipaoRequestDigest.ssStub(for: jsonBody)
        }

        let signatureHeaders = try await applicationSignature(
            url: url,
            method: method,
            path: components.path,
            headers: headers
        )

        let activeSID = cookieJar.allCookies["sessionid"] ?? cookieJar.allCookies["sessionid_ss"] ?? ""
        // 签名前从持久化凭据补录零信任票据以确保重启后会话即时生效
        QipaoTicketGuardSigner.shared.absorbCookieValue(
            cookieJar.allCookies[QipaoTicketGuardSigner.serverDataCookieName],
            sessionID: activeSID
        )
        let ticketGuardHeaders = QipaoTicketGuardSigner.shared.consumerHeaders(
            forPath: components.path,
            sessionID: activeSID
        )

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = jsonBody
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        for (k, v) in signatureHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }
        for (k, v) in ticketGuardHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw QipaoAPIError.emptyResponseBody
        }

        cookieJar.absorbResponse(http)
        let latestSID = cookieJar.allCookies["sessionid"] ?? cookieJar.allCookies["sessionid_ss"] ?? activeSID
        QipaoTicketGuardSigner.shared.absorbResponse(http, activeSessionID: latestSID)

        if let verify = http.value(forHTTPHeaderField: "bdturing-verify"), !verify.isEmpty {
            throw QipaoAPIError.verificationRequired(verify)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw QipaoAPIError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else {
            throw QipaoAPIError.emptyResponseBody
        }

        // 检查顶层非零业务状态码并映射为结构化错误
        if let envelope = try? Self.makeDecoder().decode(QipaoErrorEnvelope.self, from: data),
           let code = envelope.statusCode, code != 0 {
            if code == 1_000_016 {
                NotificationCenter.default.post(name: .qipaoSessionDidExpire, object: nil)
                throw QipaoAPIError.sessionExpired
            }
            throw QipaoAPIError.businessError(
                code: code,
                message: envelope.statusInfo?.statusMsg ?? ""
            )
        }

        return data
    }

    /// 按端点强弱签名策略生成应用签名头并响应任务取消
    func applicationSignature(
        url: URL,
        method: String,
        path: String,
        headers: [String: String]
    ) async throws -> [String: String] {
        let request = QipaoSignatureRequest(url: url, method: method, headers: headers, deviceID: identity.deviceID)
        do {
            return try await signatureProvider.sign(request).headers
        } catch {
            if error == .cancelled || Task.isCancelled {
                throw CancellationError()
            }
            switch QipaoSigningPolicy.requirement(forPath: path) {
            case .required:
                Self.signingLog.error("必须签名的端点签名失败，已中止请求: \(path, privacy: .public) [\(error.localizedDescription, privacy: .public)]")
                throw QipaoAPIError.signingUnavailable(error)
            case .bestEffort:
                Self.signingLog.notice("尽力签名端点签名失败，按历史行为继续: \(path, privacy: .public) [\(error.localizedDescription, privacy: .public)]")
                return [:]
            }
        }
    }

    private func commonQueryParameters() -> [String: String] {
        [
            "aid": QipaoConstants.appID,
            "app_name": QipaoConstants.appName,
            "region": "cn",
            "geo_region": "cn",
            "os_region": "cn",
            "sim_region": "",
            "device_id": identity.deviceID,
            "cdid": "",
            "iid": identity.installID,
            "fp": identity.deviceID,
            "version_name": QipaoConstants.versionName,
            "version_code": QipaoConstants.versionCode,
            "channel": QipaoConstants.channel,
            "build_mode": QipaoConstants.buildMode,
            "network_carrier": "",
            "ac": "wifi",
            "tz_name": TimeZone.current.identifier,
            "resolution": "",
            "device_platform": "mac",
            "device_type": "MacOS",
            "os_version": identity.osVersion
        ]
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        return decoder
    }
}

private struct QipaoErrorEnvelope: Decodable {
    let statusCode: Int?
    let statusInfo: StatusInfo?

    enum CodingKeys: String, CodingKey {
        case statusCode = "status_code"
        case statusInfo = "status_info"
    }

    struct StatusInfo: Decodable {
        let statusMsg: String?

        enum CodingKeys: String, CodingKey {
            case statusMsg = "status_msg"
        }
    }
}

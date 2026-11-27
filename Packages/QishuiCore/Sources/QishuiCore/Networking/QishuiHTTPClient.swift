import Foundation

/// Notification posted whenever Qishui returns `status_code == 1000016` (session invalidated remotely).
public extension Notification.Name {
    static let qishuiSessionDidExpire = Notification.Name("local.qishuimac.sessionDidExpire")
}

/// Native Swift 6 GoAPI HTTP client for `https://api.qishui.com` signing requests with `libMetaSecML.dylib`.
public final class QishuiHTTPClient: Sendable {
    public static let shared = QishuiHTTPClient()

    public let cookieJar: QishuiCookieJar
    public let identity: QishuiDeviceIdentity
    private let urlSession: URLSession

    public init(
        cookieJar: QishuiCookieJar = .shared,
        identity: QishuiDeviceIdentity = .current(),
        urlSession: URLSession? = nil
    ) {
        self.cookieJar = cookieJar
        self.identity = identity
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
        MetaSecSigner.shared.ensureInitialized(deviceID: identity.deviceID)
    }

    /// Performs a signed `GET` request to `/luna/pc/...` and decodes JSON into `T`.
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

    /// Performs a signed `POST` request with an `Encodable` JSON body to `/luna/pc/...` and decodes `T`.
    public func post<Body: Encodable, T: Decodable>(
        _ path: String,
        query: [String: String] = [:],
        body: Body
    ) async throws -> T {
        let bodyData = try JSONEncoder().encode(body)
        let data = try await sendRaw(method: "POST", path: path, query: query, jsonBody: bodyData)
        return try Self.makeDecoder().decode(T.self, from: data)
    }

    /// Performs a signed `POST` request with a raw JSON dictionary and decodes `T`.
    public func postDictionary<T: Decodable>(
        _ path: String,
        query: [String: String] = [:],
        body: [String: Any]
    ) async throws -> T {
        let bodyData = try JSONSerialization.data(withJSONObject: body, options: [])
        let data = try await sendRaw(method: "POST", path: path, query: query, jsonBody: bodyData)
        return try Self.makeDecoder().decode(T.self, from: data)
    }

    /// Sends a signed GoAPI HTTP request and returns validated response bytes.
    public func sendRaw(
        method: String,
        path: String,
        query: [String: String] = [:],
        extraQueryItems: [URLQueryItem] = [],
        jsonBody: Data? = nil
    ) async throws -> Data {
        guard var components = URLComponents(url: QishuiConstants.apiOrigin, resolvingAgainstBaseURL: false) else {
            throw QishuiAPIError.invalidURL(path)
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
            throw QishuiAPIError.invalidURL(path)
        }

        var headers: [String: String] = [
            "User-Agent": QishuiConstants.userAgent,
            "Accept": "application/json, text/plain, */*",
            "Origin": "https://api.qishui.com",
            "Referer": "https://api.qishui.com/",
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
            headers["X-SS-STUB"] = MetaSecSigner.ssStub(for: jsonBody)
        }

        let signatureHeaders = MetaSecSigner.shared.signHeaders(
            for: url,
            existingHeaders: headers,
            deviceID: identity.deviceID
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

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw QishuiAPIError.emptyResponseBody
        }

        cookieJar.absorbResponse(http)

        if let verify = http.value(forHTTPHeaderField: "bdturing-verify"), !verify.isEmpty {
            throw QishuiAPIError.verificationRequired(verify)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw QishuiAPIError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else {
            throw QishuiAPIError.emptyResponseBody
        }

        // Inspect top-level `status_code` when non-zero
        if let envelope = try? Self.makeDecoder().decode(QishuiErrorEnvelope.self, from: data),
           let code = envelope.statusCode, code != 0 {
            if code == 1_000_016 {
                NotificationCenter.default.post(name: .qishuiSessionDidExpire, object: nil)
                throw QishuiAPIError.sessionExpired
            }
            throw QishuiAPIError.businessError(
                code: code,
                message: envelope.statusInfo?.statusMsg ?? ""
            )
        }

        return data
    }

    private func commonQueryParameters() -> [String: String] {
        [
            "aid": QishuiConstants.appID,
            "app_name": QishuiConstants.appName,
            "region": "cn",
            "geo_region": "cn",
            "os_region": "cn",
            "sim_region": "",
            "device_id": identity.deviceID,
            "cdid": "",
            "iid": identity.installID,
            "fp": identity.deviceID,
            "version_name": QishuiConstants.versionName,
            "version_code": QishuiConstants.versionCode,
            "channel": QishuiConstants.channel,
            "build_mode": QishuiConstants.buildMode,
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

private struct QishuiErrorEnvelope: Decodable {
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

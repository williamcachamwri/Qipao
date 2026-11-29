import Foundation
import Synchronization
import Testing
@testable import QipaoCore

// MARK: - 测试替身

/// 可编程的签名提供者替身：记录调用次数，按配置返回成功、初始化失败或签名失败。
final class MockSignatureProvider: QipaoSignatureProvider, Sendable {
    enum Behavior: Sendable {
        case succeed
        case failPrepare(String)
        case failSign(QipaoSignatureError)
        case returnRaw([String: String])
    }

    let backendID: String
    private let behavior: Behavior
    private let counters = Mutex<(prepare: Int, sign: Int)>((0, 0))

    init(id: String, behavior: Behavior) {
        self.backendID = id
        self.behavior = behavior
    }

    var prepareCount: Int { counters.withLock { $0.prepare } }
    var signCount: Int { counters.withLock { $0.sign } }

    func prepare(deviceID: String) throws(QipaoSignatureError) {
        counters.withLock { $0.prepare += 1 }
        if case let .failPrepare(reason) = behavior {
            throw .backendUnavailable(backend: backendID, reason: reason)
        }
    }

    func sign(_ request: QipaoSignatureRequest) async throws(QipaoSignatureError) -> QipaoSignature {
        if Task.isCancelled { throw .cancelled }
        counters.withLock { $0.sign += 1 }
        switch behavior {
        case .succeed:
            return try QipaoSignature.validated(
                ["X-Helios": "mock-helios", "X-Medusa": "mock-medusa"],
                backendID: backendID
            )
        case let .failPrepare(reason):
            throw .backendUnavailable(backend: backendID, reason: reason)
        case let .failSign(error):
            throw error
        case let .returnRaw(raw):
            return try QipaoSignature.validated(raw, backendID: backendID)
        }
    }
}

private let testDeviceID = "7481920394817263105"

private func signedRequest(_ urlString: String = "https://api.qishui.com/luna/pc/me?aid=386088&device_id=1") -> QipaoSignatureRequest {
    QipaoSignatureRequest(
        url: URL(string: urlString)!,
        method: "GET",
        headers: ["User-Agent": QipaoConstants.userAgent],
        deviceID: testDeviceID
    )
}

// MARK: - 签名模型、策略与选择器

@Suite("签名抽象层：模型校验、端点策略与后端选择")
struct QipaoSignatureSelectionTests {
    @Test("签名结果缺少 X-Helios 或 X-Medusa 时判为无效签名，不得视为成功")
    func validatedRejectsIncompleteSignature() {
        #expect(throws: QipaoSignatureError.self) {
            _ = try QipaoSignature.validated(["X-Helios": "a"], backendID: "t")
        }
        #expect(throws: QipaoSignatureError.self) {
            _ = try QipaoSignature.validated(["X-Helios": "a", "X-Medusa": "  "], backendID: "t")
        }
        #expect(throws: QipaoSignatureError.self) {
            _ = try QipaoSignature.validated(["X-Helios": "a\r\nInjected: 1", "X-Medusa": "b"], backendID: "t")
        }
        #expect((try? QipaoSignature.validated(["x-helios": "a", "X-MEDUSA": "b"], backendID: "t")) != nil)
    }

    @Test("端点策略：track_v2 / video_v2 必须签名，其余端点尽力签名")
    func signingPolicyClassification() {
        #expect(QipaoSigningPolicy.requirement(forPath: "/luna/pc/track_v2") == .required)
        #expect(QipaoSigningPolicy.requirement(forPath: "luna/pc/video_v2") == .required)
        #expect(QipaoSigningPolicy.requirement(forPath: "/luna/pc/me") == .bestEffort)
        #expect(QipaoSigningPolicy.requirement(forPath: "/luna/pc/comments/action") == .bestEffort)
    }

    @Test("选择器按优先级选定第一个通过初始化校验的后端")
    func selectorPicksFirstReadyCandidate() async throws {
        let first = MockSignatureProvider(id: "primary", behavior: .succeed)
        let second = MockSignatureProvider(id: "secondary", behavior: .succeed)
        let selector = QipaoSignatureBackendSelector(candidates: [first, second])
        let signature = try await selector.sign(signedRequest())
        #expect(signature.backendID == "primary")
        #expect(selector.backendID == "primary")
        #expect(second.prepareCount == 0)
    }

    @Test("首选后端初始化失败时确定性地回退到下一个候选")
    func selectorFallsBackOnInitializationFailure() async throws {
        let broken = MockSignatureProvider(id: "native", behavior: .failPrepare("dylib 缺失"))
        let backup = MockSignatureProvider(id: "rust", behavior: .succeed)
        let selector = QipaoSignatureBackendSelector(candidates: [broken, backup])
        let signature = try await selector.sign(signedRequest())
        #expect(signature.backendID == "rust")
        #expect(broken.prepareCount == 1)
    }

    @Test("所有后端不可用时按顺序保留原始原因，且失败结果被缓存、不做无限重试")
    func selectorReportsAndCachesTotalFailure() async {
        let a = MockSignatureProvider(id: "a", behavior: .failPrepare("原因A"))
        let b = MockSignatureProvider(id: "b", behavior: .failPrepare("原因B"))
        let selector = QipaoSignatureBackendSelector(candidates: [a, b])
        for _ in 0..<3 {
            do {
                _ = try await selector.sign(signedRequest())
                Issue.record("不应签名成功")
            } catch {
                guard case let .noBackendAvailable(reasons) = error else {
                    Issue.record("错误类型不符：\(error)")
                    return
                }
                #expect(reasons.count == 2)
                #expect(reasons[0].hasPrefix("a:") && reasons[0].contains("原因A"))
                #expect(reasons[1].hasPrefix("b:") && reasons[1].contains("原因B"))
                #expect(error.isInitializationFailure)
            }
        }
        #expect(a.prepareCount == 1)
        #expect(b.prepareCount == 1)
        #expect(selector.backendID == "unselected")

        selector.reset()
        _ = try? await selector.sign(signedRequest())
        #expect(a.prepareCount == 2)
    }

    @Test("已选定后端签名失败时不自动切换到其他后端，并保留原始错误")
    func selectorDoesNotSwitchBackendOnSigningFailure() async {
        let failing = MockSignatureProvider(
            id: "native",
            behavior: .failSign(.signingFailed(backend: "native", reason: "回调返回空"))
        )
        let backup = MockSignatureProvider(id: "rust", behavior: .succeed)
        let selector = QipaoSignatureBackendSelector(candidates: [failing, backup])
        await #expect(throws: QipaoSignatureError.signingFailed(backend: "native", reason: "回调返回空")) {
            _ = try await selector.sign(signedRequest())
        }
        #expect(backup.prepareCount == 0)
        #expect(backup.signCount == 0)
    }

    @Test("已取消的任务不会执行签名")
    func selectorHonorsCancellation() async {
        let mock = MockSignatureProvider(id: "m", behavior: .succeed)
        let selector = QipaoSignatureBackendSelector(candidates: [mock])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await selector.sign(signedRequest())
        }
        await #expect(throws: QipaoSignatureError.cancelled) {
            _ = try await task.value
        }
        #expect(mock.signCount == 0)
    }
}

// MARK: - 原生 MetaSec 后端

@Suite("NativeMetaSecProvider：libMetaSecML.dylib 初始化、签名、错误与并发")
struct NativeMetaSecProviderTests {
    @Test("显式 dylib 路径不存在时报告初始化失败，且不回退到其他路径")
    func missingDylibReportsInitializationFailure() async {
        let provider = NativeMetaSecProvider(dylibPath: "/nonexistent/qipao/libMetaSecML.dylib")
        #expect(throws: QipaoSignatureError.self) {
            try provider.prepare(deviceID: testDeviceID)
        }
        do {
            _ = try await provider.sign(signedRequest())
            Issue.record("缺失 dylib 不应签名成功")
        } catch {
            guard case let .backendUnavailable(backend, reason) = error else {
                Issue.record("错误类型不符：\(error)")
                return
            }
            #expect(backend == NativeMetaSecProvider.backendIdentifier)
            #expect(reason.contains("dylib 不存在"))
        }
    }

    @Test("初始化状态码映射为可诊断的原因描述")
    func initStatusDescriptions() {
        #expect(NativeMetaSecProvider.describe(initStatus: 1).contains("未找到"))
        #expect(NativeMetaSecProvider.describe(initStatus: 3).contains("ABI"))
        #expect(NativeMetaSecProvider.describe(initStatus: 6).contains("回调"))
        #expect(NativeMetaSecProvider.describe(initStatus: 99).contains("未知"))
    }

    @Test("官方 dylib 成功产出同时包含 X-Helios 与 X-Medusa 的签名")
    func nativeSigningSucceeds() async throws {
        let provider = NativeMetaSecProvider()
        try provider.prepare(deviceID: testDeviceID)
        let signature = try await provider.sign(signedRequest())
        let keys = Set(signature.headers.keys.map { $0.lowercased() })
        #expect(keys.isSuperset(of: QipaoSignature.requiredHeaderNames))
        #expect(signature.backendID == NativeMetaSecProvider.backendIdentifier)
    }

    @Test("非法输入（非 HTTPS、请求头含换行）在进入原生层之前被拒绝")
    func nativeRejectsInvalidInput() async {
        let provider = NativeMetaSecProvider()
        await #expect(throws: QipaoSignatureError.invalidInput("URL 必须是带主机名的 HTTPS 地址")) {
            _ = try await provider.sign(signedRequest("http://api.qishui.com/luna/pc/me?aid=1"))
        }
        let injected = QipaoSignatureRequest(
            url: URL(string: "https://api.qishui.com/luna/pc/me?aid=1")!,
            method: "GET",
            headers: ["Cookie": "a=1\r\nX-Evil: 1"],
            deviceID: testDeviceID
        )
        await #expect(throws: QipaoSignatureError.invalidInput("请求头名称或值包含换行符")) {
            _ = try await provider.sign(injected)
        }
    }

    @Test("64 路并发签名全部产出合法签名，无崩溃、无空结果")
    func nativeConcurrentSigning() async throws {
        let provider = NativeMetaSecProvider()
        try provider.prepare(deviceID: testDeviceID)
        let results = try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<64 {
                group.addTask {
                    let request = signedRequest("https://api.qishui.com/luna/pc/me?aid=386088&n=\(index)")
                    let signature = try await provider.sign(request)
                    let keys = Set(signature.headers.keys.map { $0.lowercased() })
                    return keys.isSuperset(of: QipaoSignature.requiredHeaderNames)
                }
            }
            var all: [Bool] = []
            for try await ok in group { all.append(ok) }
            return all
        }
        #expect(results.count == 64)
        #expect(results.allSatisfy { $0 })
    }

    @Test("兼容层 MetaSecSigner 与 QipaoRequestDigest 行为保持不变")
    func compatibilityFacade() {
        #expect(MetaSecSigner.ssStub(for: Data("{}".utf8)) == "99914B932BD37A50B983C5E7C90AE93B")
        #expect(QipaoRequestDigest.ssStub(for: Data()) == "D41D8CD98F00B204E9800998ECF8427E")
        let headers = MetaSecSigner.shared.signHeaders(
            for: URL(string: "https://api.qishui.com/luna/pc/me?aid=386088")!,
            existingHeaders: ["User-Agent": QipaoConstants.userAgent],
            deviceID: testDeviceID
        )
        #expect(Set(headers.keys.map { $0.lowercased() }).isSuperset(of: QipaoSignature.requiredHeaderNames))
    }
}

// MARK: - HTTP 客户端集成（URLProtocol 桩，不访问网络）

final class SigningStubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Captured: Sendable {
        let path: String
        let headers: [String: String]
    }

    static let captured = Mutex<[Captured]>([])
    static let responseBody = Mutex<Data>(Data(#"{"status_code":0}"#.utf8))

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let headers = request.allHTTPHeaderFields ?? [:]
        let path = request.url?.path ?? ""
        Self.captured.withLock { $0.append(Captured(path: path, headers: headers)) }
        let body = Self.responseBody.withLock { $0 }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func reset(body: String = #"{"status_code":0}"#) {
        captured.withLock { $0.removeAll() }
        responseBody.withLock { $0 = Data(body.utf8) }
    }
}

@Suite("QipaoHTTPClient 签名注入与端点策略回归", .serialized)
struct QipaoHTTPClientSigningTests {
    private func makeClient(provider: any QipaoSignatureProvider) -> QipaoHTTPClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SigningStubURLProtocol.self]
        let suite = UserDefaults(suiteName: "qipao.signing.tests.\(UUID().uuidString)")!
        return QipaoHTTPClient(
            cookieJar: QipaoCookieJar(loadPersisted: false),
            identity: .current(defaults: suite),
            urlSession: URLSession(configuration: config),
            signatureProvider: provider
        )
    }

    @Test("必须签名端点签名失败时抛出 signingUnavailable，且不发出任何网络请求")
    func requiredEndpointNeverSendsUnsigned() async {
        SigningStubURLProtocol.reset()
        let client = makeClient(provider: MockSignatureProvider(id: "m", behavior: .failPrepare("dylib 缺失")))
        do {
            _ = try await client.sendRaw(method: "POST", path: "/luna/pc/track_v2", jsonBody: Data("{}".utf8))
            Issue.record("必须签名端点不应成功")
        } catch let error as QipaoAPIError {
            guard case let .signingUnavailable(underlying) = error else {
                Issue.record("错误类型不符：\(error)")
                return
            }
            #expect(underlying == .backendUnavailable(backend: "m", reason: "dylib 缺失"))
        } catch {
            Issue.record("错误类型不符：\(error)")
        }
        #expect(SigningStubURLProtocol.captured.withLock { $0.isEmpty })
    }

    @Test("无效签名同样不能放行必须签名端点")
    func requiredEndpointRejectsInvalidSignature() async {
        SigningStubURLProtocol.reset()
        let client = makeClient(provider: MockSignatureProvider(id: "m", behavior: .returnRaw(["X-Helios": "only"])))
        await #expect(throws: QipaoAPIError.self) {
            _ = try await client.sendRaw(method: "POST", path: "/luna/pc/video_v2", jsonBody: Data("{}".utf8))
        }
        #expect(SigningStubURLProtocol.captured.withLock { $0.isEmpty })
    }

    @Test("尽力签名端点在签名失败时保持历史行为：发送请求但不附带签名头")
    func bestEffortEndpointPreservesLegacyBehavior() async throws {
        SigningStubURLProtocol.reset()
        let client = makeClient(provider: MockSignatureProvider(
            id: "m",
            behavior: .failSign(.signingFailed(backend: "m", reason: "x"))
        ))
        _ = try await client.sendRaw(method: "GET", path: "/luna/pc/me")
        let sent = SigningStubURLProtocol.captured.withLock { $0 }
        #expect(sent.count == 1)
        let keys = Set(sent.first?.headers.keys.map { $0.lowercased() } ?? [])
        #expect(!keys.contains("x-helios"))
        #expect(!keys.contains("x-medusa"))
    }

    @Test("签名成功时签名头与 X-SS-STUB 一并写入请求")
    func signatureHeadersAttached() async throws {
        SigningStubURLProtocol.reset()
        let client = makeClient(provider: MockSignatureProvider(id: "m", behavior: .succeed))
        let body = Data(#"{"track_id":"1"}"#.utf8)
        _ = try await client.sendRaw(method: "POST", path: "/luna/pc/track_v2", jsonBody: body)
        let sent = try #require(SigningStubURLProtocol.captured.withLock { $0.first })
        let lower = Dictionary(uniqueKeysWithValues: sent.headers.map { ($0.key.lowercased(), $0.value) })
        #expect(lower["x-helios"] == "mock-helios")
        #expect(lower["x-medusa"] == "mock-medusa")
        #expect(lower["x-ss-stub"] == QipaoRequestDigest.ssStub(for: body))
    }

    @Test("会话过期（status_code 1000016）仍映射为 sessionExpired，与签名层错误区分")
    func authenticationExpiryIsDistinctFromSigningFailure() async {
        SigningStubURLProtocol.reset(body: #"{"status_code":1000016,"status_info":{"status_msg":"expired"}}"#)
        let client = makeClient(provider: MockSignatureProvider(id: "m", behavior: .succeed))
        await #expect(throws: QipaoAPIError.sessionExpired) {
            _ = try await client.sendRaw(method: "GET", path: "/luna/pc/me")
        }
        SigningStubURLProtocol.reset()
    }

    @Test("签名阶段任务取消抛出 CancellationError，不发出请求")
    func cancellationDuringSigning() async {
        SigningStubURLProtocol.reset()
        let client = makeClient(provider: MockSignatureProvider(id: "m", behavior: .succeed))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.sendRaw(method: "POST", path: "/luna/pc/track_v2", jsonBody: Data("{}".utf8))
        }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(SigningStubURLProtocol.captured.withLock { $0.isEmpty })
    }
}

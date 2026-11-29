import Foundation
import Synchronization

/// 按优先级确定性地选择签名后端。
///
/// 选择规则：
/// 1. 按构造时给定的顺序依次调用候选后端的 `prepare(deviceID:)`（默认顺序：`NativeMetaSecProvider`）；
/// 2. 第一个通过「初始化 + 校验」的后端被选定，此后所有签名都交给它；
/// 3. 所有候选都失败时抛出 `.noBackendAvailable`，并按顺序保留每个后端的原始失败原因；
/// 4. 选定后，单次签名失败 **不会** 自动切换到其他后端（避免在原因未明时掩盖问题）；
/// 5. 选择结果（成功或失败）在进程内缓存，不做无限重试；测试可调用 `reset()`。
///
/// 未来若引入 `RustSignatureProvider`，只需在其实现、测试与基准验证通过后追加到候选列表末尾，
/// `QipaoHTTPClient` 与各业务服务无需任何改动。
public final class QipaoSignatureBackendSelector: QipaoSignatureProvider, Sendable {
    /// 应用默认选择器：仅包含官方原生 MetaSec 后端。
    public static let shared = QipaoSignatureBackendSelector(candidates: [NativeMetaSecProvider()])

    private enum Selection: Sendable {
        case pending
        case selected(any QipaoSignatureProvider)
        case failed(QipaoSignatureError)
    }

    private let candidates: [any QipaoSignatureProvider]
    private let state = Mutex<Selection>(.pending)

    public init(candidates: [any QipaoSignatureProvider]) {
        self.candidates = candidates
    }

    /// 当前选定后端的标识；尚未选定或全部失败时为 `"unselected"`。
    public var backendID: String {
        state.withLock { selection in
            if case let .selected(provider) = selection { return provider.backendID }
            return "unselected"
        }
    }

    /// 候选后端标识（按优先级）。
    public var candidateIDs: [String] { candidates.map(\.backendID) }

    public func prepare(deviceID: String) throws(QipaoSignatureError) {
        let result: Result<any QipaoSignatureProvider, QipaoSignatureError> = state.withLock { selection in
            switch selection {
            case let .selected(provider):
                return .success(provider)
            case let .failed(error):
                return .failure(error)
            case .pending:
                var reasons: [String] = []
                for candidate in candidates {
                    do {
                        try candidate.prepare(deviceID: deviceID)
                        selection = .selected(candidate)
                        return .success(candidate)
                    } catch {
                        reasons.append("\(candidate.backendID): \(error.localizedDescription)")
                    }
                }
                let failure = QipaoSignatureError.noBackendAvailable(reasons: reasons)
                selection = .failed(failure)
                return .failure(failure)
            }
        }
        switch result {
        case let .success(provider):
            // 已选定后端仍需确认当前 device_id 已绑定（原生后端为廉价快速路径）。
            try provider.prepare(deviceID: deviceID)
        case let .failure(error):
            throw error
        }
    }

    public func sign(_ request: QipaoSignatureRequest) async throws(QipaoSignatureError) -> QipaoSignature {
        if Task.isCancelled { throw .cancelled }
        try prepare(deviceID: request.deviceID)
        let provider: (any QipaoSignatureProvider)? = state.withLock { selection in
            if case let .selected(provider) = selection { return provider }
            return nil
        }
        guard let provider else {
            throw .noBackendAvailable(reasons: ["选择器状态异常：未选定后端"])
        }
        return try await provider.sign(request)
    }

    /// 清除缓存的选择结果（仅用于测试或用户显式修复安装后的重新探测）。
    public func reset() {
        state.withLock { $0 = .pending }
    }
}

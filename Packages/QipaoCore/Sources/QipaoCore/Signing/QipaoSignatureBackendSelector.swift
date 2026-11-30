import Foundation
import Synchronization

/// 按候选优先级确定性选定并锁定首个可用签名后端的选择器
public final class QipaoSignatureBackendSelector: QipaoSignatureProvider, Sendable {
    /// 默认全局签名后端选择器实例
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

    /// 当前已选定签名后端的诊断标识符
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
            // 确认已选定后端已绑定最新设备标识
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

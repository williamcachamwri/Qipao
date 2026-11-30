import Foundation

// MARK: - 请求与结果模型

/// 单次应用级请求签名的完整输入参数模型
public struct QipaoSignatureRequest: Sendable, Equatable {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let deviceID: String

    public init(url: URL, method: String, headers: [String: String], deviceID: String) {
        self.url = url
        self.method = method
        self.headers = headers
        self.deviceID = deviceID
    }
}

/// 经双签名头非空校验后的合法应用签名结果模型
public struct QipaoSignature: Sendable, Equatable {
    /// 需要合并进请求的签名头（键保持后端原样大小写）。
    public let headers: [String: String]
    /// 产出该签名的后端标识，便于诊断（不包含任何签名材料）。
    public let backendID: String

    public init(headers: [String: String], backendID: String) {
        self.headers = headers
        self.backendID = backendID
    }

    /// 应用签名必须同时包含的请求头（小写）。
    public static let requiredHeaderNames: Set<String> = ["x-helios", "x-medusa"]

    /// 校验并构造签名结果：缺少必需头、值为空或含换行（头注入）均视为无效签名。
    public static func validated(
        _ raw: [String: String],
        backendID: String
    ) throws(QipaoSignatureError) -> QipaoSignature {
        var present: Set<String> = []
        for (key, value) in raw {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard !value.contains(where: \.isNewline), !key.contains(where: \.isNewline) else {
                throw .invalidSignature(backend: backendID, reason: "签名头包含换行符")
            }
            present.insert(key.lowercased())
        }
        let missing = requiredHeaderNames.subtracting(present)
        guard missing.isEmpty else {
            throw .invalidSignature(
                backend: backendID,
                reason: "缺少必需签名头：\(missing.sorted().joined(separator: ","))"
            )
        }
        return QipaoSignature(headers: raw, backendID: backendID)
    }
}

// MARK: - 错误模型

/// 严格区分初始化失败、输入非法、执行失败与取消的签名错误枚举
public enum QipaoSignatureError: Error, Equatable, Sendable, LocalizedError {
    /// 指定签名后端初始化或自检失败
    case backendUnavailable(backend: String, reason: String)
    /// 所有候选后端均不可用；按优先级顺序保留每个后端的失败原因。
    case noBackendAvailable(reasons: [String])
    /// 签名输入地址或请求头格式非法
    case invalidInput(String)
    /// 后端已就绪，但本次签名执行失败。
    case signingFailed(backend: String, reason: String)
    /// 后端返回了结果，但结果不完整或格式非法，不能当作签名成功。
    case invalidSignature(backend: String, reason: String)
    /// 调用方任务已取消，签名未执行。
    case cancelled

    public var errorDescription: String? {
        switch self {
        case let .backendUnavailable(backend, reason):
            return "签名后端 \(backend) 不可用：\(reason)"
        case let .noBackendAvailable(reasons):
            return "没有可用的签名后端：\(reasons.joined(separator: "；"))"
        case let .invalidInput(reason):
            return "签名输入非法：\(reason)"
        case let .signingFailed(backend, reason):
            return "签名后端 \(backend) 执行失败：\(reason)"
        case let .invalidSignature(backend, reason):
            return "签名后端 \(backend) 返回无效签名：\(reason)"
        case .cancelled:
            return "签名任务已取消"
        }
    }

    /// 是否属于初始化阶段的失败（与单次签名失败区分）。
    public var isInitializationFailure: Bool {
        switch self {
        case .backendUnavailable, .noBackendAvailable: return true
        default: return false
        }
    }
}

// MARK: - 签名提供者协议

/// 应用级请求签名后端抽象协议
public protocol QipaoSignatureProvider: Sendable {
    /// 供日志与诊断使用的签名后端稳定标识
    var backendID: String { get }

    /// 初始化并校验后端；重复调用应当廉价且幂等。
    func prepare(deviceID: String) throws(QipaoSignatureError)

    /// 为一次请求生成应用签名头。
    func sign(_ request: QipaoSignatureRequest) async throws(QipaoSignatureError) -> QipaoSignature
}

// MARK: - 端点签名策略

/// 端点对应用签名的依赖程度。
public enum QipaoSigningRequirement: Sendable, Equatable {
    /// 必须签名：签名失败时直接报错，绝不发送未签名请求。
    case required
    /// 尽力签名：签名失败时保持历史行为（不带签名头继续发送），并记录诊断。
    case bestEffort
}

/// 区分强签名校验端点与尽力签名端点的路由策略工具
public enum QipaoSigningPolicy {
    public static let requiredPathPrefixes: [String] = [
        "/luna/pc/track_v2",
        "/luna/pc/video_v2"
    ]

    public static func requirement(forPath path: String) -> QipaoSigningRequirement {
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        return requiredPathPrefixes.contains { normalized.hasPrefix($0) } ? .required : .bestEffort
    }
}

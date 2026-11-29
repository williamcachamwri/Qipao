import Foundation

// MARK: - 请求与结果模型

/// 一次应用级签名（`X-Helios` / `X-Medusa`）的输入。
///
/// 签名覆盖「URL + 将要发送的全部请求头」，因此 `headers` 必须与真实发出的请求头一致
/// （尤其是 `Cookie` 与 `X-SS-STUB`）。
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

/// 签名后端产出的签名头。只有通过校验（`X-Helios` 与 `X-Medusa` 均存在且非空）的结果才会被构造。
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

/// 签名层的显式错误类型。
///
/// 严格区分四类故障，上层据此决定是否重试或提示用户：
/// - 初始化失败：`backendUnavailable` / `noBackendAvailable`
/// - 输入非法：`invalidInput`
/// - 签名执行失败：`signingFailed`
/// - 签名结果无效：`invalidSignature`
///
/// 认证失败（`status_code == 1000016`）与网络失败由 `QipaoAPIError` / `URLError` 表达，不属于签名层。
/// 错误描述只包含后端标识与原因，绝不包含 Cookie、签名值等敏感材料。
public enum QipaoSignatureError: Error, Equatable, Sendable, LocalizedError {
    /// 指定后端初始化或校验失败（例如 dylib 缺失、ABI 不兼容）。
    case backendUnavailable(backend: String, reason: String)
    /// 所有候选后端均不可用；按优先级顺序保留每个后端的失败原因。
    case noBackendAvailable(reasons: [String])
    /// 签名输入非法（URL 非 HTTPS、请求头含换行等）。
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

/// 应用级请求签名后端的抽象。
///
/// 约定：
/// 1. `prepare(deviceID:)` 完成初始化 **并** 校验（实际产出一次合法签名），成功后后端才视为可用；
/// 2. `sign(_:)` 只在后端可用时调用，失败时抛出 `QipaoSignatureError`，绝不返回空签名冒充成功；
/// 3. 实现必须线程安全，可被多个并发请求同时调用；
/// 4. 调用前检查任务取消状态，已取消时抛出 `.cancelled` 而不执行签名。
public protocol QipaoSignatureProvider: Sendable {
    /// 后端稳定标识（例如 `native-metasec`），仅用于诊断。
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

/// GoAPI 端点签名策略。
///
/// 官方客户端（`src/app.ts` → `bdms.generateHttpSignatureHeaders`）对每个 `api.qishui.com` 请求都加签，
/// 为降低风控差异，Qipao 同样对所有 GoAPI 请求尝试签名；但只有下列经实测「无签名即返回 HTTP 200 空 body」
/// 的取流端点被标记为 `.required`（依据 `sodahub-org/libresoda` `signature.rs` / `FULL-QUALITY-STREAM.md`）。
///
/// Passport 端点（`/passport/web/*`）不使用 MetaSec 应用签名，走 `msToken` + `bd-ticket-guard` 提供方头，
/// 不经过本策略。`bd-ticket-guard` 消费方签名（`ree_path`）由 `QipaoTicketGuardSigner` 独立负责。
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

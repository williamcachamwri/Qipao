import CryptoKit
import Foundation

/// `X-SS-STUB` 请求体摘要（大写 32 位十六进制 MD5）。
///
/// 这是传输层的请求体指纹，与 MetaSec 签名后端无关，因此独立于签名实现，
/// 任何签名后端都要求它先写入请求头再参与签名。
public enum QipaoRequestDigest {
    public static func ssStub(for body: Data) -> String {
        Insecure.MD5.hash(data: body)
            .map { String(format: "%02X", $0) }
            .joined()
    }
}

/// 兼容层：保留历史 `MetaSecSigner` API，内部委托给 `NativeMetaSecProvider`。
///
/// 新代码应通过 `QipaoSignatureProvider`（默认 `QipaoSignatureBackendSelector.shared`）注入签名能力，
/// 不应直接依赖本类型。
public final class MetaSecSigner: Sendable {
    public static let shared = MetaSecSigner()

    private let provider = NativeMetaSecProvider()

    private init() {}

    /// 计算 POST 请求体的 `X-SS-STUB`；等价于 `QipaoRequestDigest.ssStub(for:)`。
    public static func ssStub(for body: Data) -> String {
        QipaoRequestDigest.ssStub(for: body)
    }

    /// 确保原生 MetaSec SDK 已初始化并绑定 `deviceID`。
    @discardableResult
    public func ensureInitialized(deviceID: String) -> Bool {
        (try? provider.prepare(deviceID: deviceID)) != nil
    }

    /// 生成 `X-Helios` / `X-Medusa` 签名头；失败时返回空字典（历史语义）。
    ///
    /// 注意：空字典无法区分失败原因，新代码请使用 `QipaoSignatureProvider.sign(_:)` 获取显式错误。
    public func signHeaders(for url: URL, existingHeaders: [String: String], deviceID: String) -> [String: String] {
        let request = QipaoSignatureRequest(url: url, method: "GET", headers: existingHeaders, deviceID: deviceID)
        return (try? provider.signSynchronously(request))?.headers ?? [:]
    }
}

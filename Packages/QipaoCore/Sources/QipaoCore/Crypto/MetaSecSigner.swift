import CryptoKit
import Foundation

/// 请求体三十二位大写十六进制摘要计算工具
public enum QipaoRequestDigest {
    public static func ssStub(for body: Data) -> String {
        Insecure.MD5.hash(data: body)
            .map { String(format: "%02X", $0) }
            .joined()
    }
}

/// 委托给原生安全签名提供者的历史兼容门面类
public final class MetaSecSigner: Sendable {
    public static let shared = MetaSecSigner()

    private let provider = NativeMetaSecProvider()

    private init() {}

    /// 计算请求体摘要字符串
    public static func ssStub(for body: Data) -> String {
        QipaoRequestDigest.ssStub(for: body)
    }

    /// 确保原生签名动态库已完成初始化并绑定设备号
    @discardableResult
    public func ensureInitialized(deviceID: String) -> Bool {
        (try? provider.prepare(deviceID: deviceID)) != nil
    }

    /// 生成应用请求签名头字典，失败时按兼容语义返回空字典
    public func signHeaders(for url: URL, existingHeaders: [String: String], deviceID: String) -> [String: String] {
        let request = QipaoSignatureRequest(url: url, method: "GET", headers: existingHeaders, deviceID: deviceID)
        return (try? provider.signSynchronously(request))?.headers ?? [:]
    }
}

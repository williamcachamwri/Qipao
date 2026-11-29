import Foundation
import Support

/// Structured errors surfaced by `QipaoHTTPClient` and domain services.
public enum QipaoAPIError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case httpStatus(Int)
    case businessError(code: Int, message: String)
    case sessionExpired
    case verificationRequired(String)
    case emptyResponseBody
    case noPlayableStream
    case streamDownloadFailed(String)
    case decryptionFailed(String)
    /// 必须签名的端点无法获得合法应用签名（保留签名层原始错误用于诊断）。
    case signingUnavailable(QipaoSignatureError)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return QipaoL10n.s("无效的请求地址：\(path)")
        case .httpStatus(let status):
            return QipaoL10n.s("服务器请求失败（HTTP \(status)）")
        case .businessError(let code, let message):
            return message.isEmpty
                ? QipaoL10n.s("网络开小差了，请稍后重试（\(code)）")
                : "\(QipaoL10n.s(message))（\(code)）"
        case .sessionExpired:
            return QipaoL10n.s("登录状态已过期，请重新扫码登录")
        case .verificationRequired:
            return QipaoL10n.s("需要完成安全验证，请稍后重试")
        case .emptyResponseBody:
            return QipaoL10n.s("服务器返回数据为空")
        case .noPlayableStream:
            return QipaoL10n.s("当前歌曲暂无可播放音源")
        case .streamDownloadFailed(let reason):
            return QipaoL10n.s("音频流加载失败：\(reason)")
        case .decryptionFailed(let reason):
            return QipaoL10n.s("音频解密失败：\(reason)")
        case .signingUnavailable:
            return QipaoL10n.s("请求签名组件不可用，请重新安装应用后重试")
        }
    }
}

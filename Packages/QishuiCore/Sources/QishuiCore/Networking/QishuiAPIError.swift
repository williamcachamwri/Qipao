import Foundation
import Support

/// Structured errors surfaced by `QishuiHTTPClient` and domain services.
public enum QishuiAPIError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case httpStatus(Int)
    case businessError(code: Int, message: String)
    case sessionExpired
    case verificationRequired(String)
    case emptyResponseBody
    case noPlayableStream
    case streamDownloadFailed(String)
    case decryptionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return QishuiL10n.s("无效的请求地址：\(path)")
        case .httpStatus(let status):
            return QishuiL10n.s("服务器请求失败（HTTP \(status)）")
        case .businessError(let code, let message):
            return message.isEmpty
                ? QishuiL10n.s("网络开小差了，请稍后重试（\(code)）")
                : "\(QishuiL10n.s(message))（\(code)）"
        case .sessionExpired:
            return QishuiL10n.s("登录状态已过期，请重新扫码登录")
        case .verificationRequired:
            return QishuiL10n.s("需要完成安全验证，请稍后重试")
        case .emptyResponseBody:
            return QishuiL10n.s("服务器返回数据为空")
        case .noPlayableStream:
            return QishuiL10n.s("当前歌曲暂无可播放音源")
        case .streamDownloadFailed(let reason):
            return QishuiL10n.s("音频流加载失败：\(reason)")
        case .decryptionFailed(let reason):
            return QishuiL10n.s("音频解密失败：\(reason)")
        }
    }
}

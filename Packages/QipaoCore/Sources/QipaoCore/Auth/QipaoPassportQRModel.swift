import Foundation

/// 汽水与抖音扫码登录流程状态枚举
public enum QipaoQRLoginStep: Equatable, Sendable {
    case idle
    case generating
    case readyToScan(scanURL: String, token: String)
    case scannedWaitingConfirmation(avatarURL: URL?, nickname: String?)
    case needSecondVerify(verifyURL: URL, token: String)
    case confirming
    case expired
    case failed(String)
}

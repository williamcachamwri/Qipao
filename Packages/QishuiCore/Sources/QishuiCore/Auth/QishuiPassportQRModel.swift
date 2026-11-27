import Foundation

/// Live state machine for Qishui / Douyin QR Scan Login (`get_qrcode` -> `check_qrconnect`).
public enum QishuiQRLoginStep: Equatable, Sendable {
    case idle
    case generating
    case readyToScan(scanURL: String, token: String)
    case scannedWaitingConfirmation(avatarURL: URL?, nickname: String?)
    case needSecondVerify(verifyURL: URL, token: String)
    case confirming
    case expired
    case failed(String)
}

import Foundation

/// 定义注音与翻译副文本层的行距、底边距与隐藏偏移常量。
public struct AppleMusicLyricsSupplementalTextProfile: Equatable, Sendable {
    public let transliterationSpacing: Double
    public let transliterationMinimumWordSpacing: Double
    public let translationSpacing: Double
    public let translationBottomPadding: Double
    public let hiddenVerticalOffset: Double

    public static let iOS26_6 = Self(
        transliterationSpacing: 5,
        transliterationMinimumWordSpacing: 5,
        translationSpacing: 7,
        translationBottomPadding: 4,
        hiddenVerticalOffset: -20
    )
}

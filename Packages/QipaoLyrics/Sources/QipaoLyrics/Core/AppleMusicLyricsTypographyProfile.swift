// 移动端歌词排版字号档位（桌面端使用独立副本）
#if os(iOS)
import Foundation

/// 按容器宽度断点解析同步歌词主标题基准字号与排版度量。
public struct AppleMusicLyricsTypographyProfile: Equatable, Sendable {
    public let primaryFontSize: Double

    public static let iOS26_6 = Self(
        primaryFontSize: 36
    )
}
#endif

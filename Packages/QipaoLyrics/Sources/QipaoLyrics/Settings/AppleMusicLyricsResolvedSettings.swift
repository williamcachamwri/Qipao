// 移动端歌词配置解析扩展（桌面端使用独立配置扩展）
#if os(iOS)
import Foundation

@MainActor
extension AppSettings {
    public var appleMusicLyricsMotionProfile:
        AppleMusicLyricsMotionProfile? {
        appleMusicLyrics.usesAppleMusic26Motion
            ? .iOS26_6
            : nil
    }

    public var appleMusicLyricsTypographyProfile:
        AppleMusicLyricsTypographyProfile? {
        appleMusicLyrics.usesAppleMusic26Motion
            ? .iOS26_6
            : nil
    }

    public var effectiveAppleMusicLyricsPrimaryFontSize: Double {
        appleMusicLyricsTypographyProfile?.primaryFontSize
            ?? lyricsFontSize
    }

    public var effectiveAppleMusicLyricsLineSpacing: Double {
        appleMusicLyricsMotionProfile?.lineSpacing
            ?? lyricsLineSpacing
    }

    public var effectiveAppleMusicLyricsCurrentLineScale: Double {
        guard let profile = appleMusicLyricsMotionProfile else {
            return lyricsCurrentLineScale
        }
        // 当前焦点行保持原尺寸，非焦点行的缩小系数由行渲染器统一应用。
        _ = profile
        return 1
    }

    public var effectiveAppleMusicLyricsCascadeDelay: TimeInterval {
        appleMusicLyricsMotionProfile?.cascadeDelay
            ?? lyricsFocusCascadeDelay
    }

    public var effectiveAppleMusicLyricsCascadeDelayIncrease:
        TimeInterval {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusCascadeDelayIncrease
            : 0
    }

    public var effectiveAppleMusicLyricsFollowingDelay: TimeInterval {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusCascadeFollowingDelay
            : 0
    }

    public var effectiveAppleMusicLyricsCatchUpRatio: Double {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusCascadeCatchUpRatio
            : 1
    }

    public var effectiveAppleMusicLyricsChaseSpeedGradient: Double {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusCascadeChaseSpeedGradient
            : 1
    }

    public var effectiveAppleMusicLyricsCascadeDuration: TimeInterval {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusCascadeDuration
            : 0
    }

    public var effectiveAppleMusicLyricsSnapThreshold: TimeInterval {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusSnapThreshold
            : 0
    }

    public var effectiveAppleMusicLyricsFocusColorLeadTime: TimeInterval {
        appleMusicLyricsMotionProfile == nil
            ? lyricsFocusColorLeadTime
            : 0
    }
}
#endif

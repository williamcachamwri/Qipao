import SwiftUI

public enum LyricsRefreshRate: Int, CaseIterable, Identifiable {
    case fps30 = 30
    case fps60 = 60
    case fps90 = 90
    case fps120 = 120

    public static let defaultValue = LyricsRefreshRate.fps120
    public static let lowPowerValue = LyricsRefreshRate.fps30

    public var id: Int { rawValue }

    public var title: String {
        "\(rawValue) FPS"
    }

    public var minimumInterval: TimeInterval {
        1.0 / Double(rawValue)
    }

    /// 高刷档位直接绑定系统垂直同步脉冲，消除固定间隔与屏幕刷新周期错位掉帧。
    public var timelineMinimumInterval: TimeInterval? {
        switch self {
        case .fps120:
            nil
        case .fps30, .fps60, .fps90:
            1.0 / Double(rawValue)
        }
    }
}

private struct EffectiveLyricsRefreshRateKey: EnvironmentKey {
    public static let defaultValue = LyricsRefreshRate.defaultValue
}

/// 控制歌词子树是否开启逐帧驱动，供桌面歌词列按需暂停时间线刷新。
private struct LyricsRenderingIsActiveKey: EnvironmentKey {
    public static let defaultValue = true
}

extension EnvironmentValues {
    public var effectiveLyricsRefreshRate: LyricsRefreshRate {
        get { self[EffectiveLyricsRefreshRateKey.self] }
        set { self[EffectiveLyricsRefreshRateKey.self] = newValue }
    }

    public var lyricsRenderingIsActive: Bool {
        get { self[LyricsRenderingIsActiveKey.self] }
        set { self[LyricsRenderingIsActiveKey.self] = newValue }
    }
}

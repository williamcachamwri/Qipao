import Foundation

/// 复用主歌词时间轴与提前量规则，为锁屏及灵动岛等外部表面解析当前唱词。
public enum LyricLineTimeline {
    /// 返回指定时刻正在演唱的歌词行（首句前为空，末句结束后保持末句）。
    @MainActor
    public static func line(at time: TimeInterval, in lyrics: [LyricLine],
                            settings: AppSettings) -> LyricLine? {
        guard !lyrics.isEmpty else { return nil }
        let adjusted = time + settings.effectiveLyricsAdvanceTime(for: lyrics)
        guard let id = LyricPlaybackTimeline.position(at: adjusted, in: lyrics)
            .highlightedLyricID else { return nil }
        return lyrics.first { $0.id == id }
    }
}

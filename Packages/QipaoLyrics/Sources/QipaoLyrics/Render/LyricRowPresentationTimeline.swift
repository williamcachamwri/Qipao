// 移动端歌词行单时钟时间线容器（桌面端使用独立副本）
#if os(iOS)
import SwiftUI

/// 在同一显示时间戳同步采样行位移与焦点进度，常驻挂载以保留进行中的缩放状态。
public struct LyricRowPresentationTimeline<Content: View>: View {
    @Environment(\.effectiveLyricsRefreshRate)
    private var effectiveLyricsRefreshRate

    public let lyricID: LyricLine.ID
    public let focusedLyricID: LyricLine.ID?
    public let movementPhase: LyricMovementPhase
    public let focusTransition: LyricFocusColorTransition?
    public let isActive: Bool
    @ViewBuilder let content: (CGFloat, LyricFocusVisualProgress) -> Content

    public var body: some View {
        TimelineView(
            .animation(
                minimumInterval: effectiveLyricsRefreshRate.timelineMinimumInterval,
                paused: !requiresContinuousUpdates || !isActive
            )
        ) { context in
            content(
                movementPhase.presentation(at: context.date).offset,
                focusProgress(at: context.date)
            )
        }
    }

    private var requiresContinuousUpdates: Bool {
        movementPhase.isAnimated || focusTransition?.includes(lyricID) == true
    }

    private func focusProgress(at date: Date) -> LyricFocusVisualProgress {
        guard let focusTransition, focusTransition.includes(lyricID) else {
            let value: CGFloat = lyricID == focusedLyricID ? 1 : 0
            return LyricFocusVisualProgress(color: value, blur: value)
        }
        return LyricFocusVisualProgress(
            color: focusTransition.colorProgress(for: lyricID, at: date),
            blur: focusTransition.blurProgress(for: lyricID, at: date)
        )
    }
}
#endif

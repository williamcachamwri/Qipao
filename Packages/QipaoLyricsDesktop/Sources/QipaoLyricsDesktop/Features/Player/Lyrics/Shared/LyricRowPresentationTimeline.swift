import QipaoLyrics
import SwiftUI

/// 由单一显示时钟统一驱动歌词行位移与焦点色彩过渡，避免嵌套逐帧重绘文本子树。
struct LyricRowPresentationTimeline<Content: View>: View {
    @Environment(\.lyricsRenderingIsActive)
    private var lyricsRenderingIsActive
    @Environment(\.effectiveLyricsRefreshRate)
    private var effectiveLyricsRefreshRate

    let lyricID: LyricLine.ID
    let focusedLyricID: LyricLine.ID?
    let movementPhase: LyricMovementPhase
    let focusTransition: LyricFocusColorTransition?
    @ViewBuilder let content: (
        CGFloat,
        LyricFocusVisualProgress
    ) -> Content

    var body: some View {
        // 静止态直接暂停时间线而不卸载容器，完整保留文本缩放、悬停与副文本动画状态。
        TimelineView(
            .animation(
                minimumInterval: effectiveLyricsRefreshRate.timelineMinimumInterval,
                paused: !requiresContinuousUpdates || !lyricsRenderingIsActive
            )
        ) { context in
            content(
                movementPhase.presentation(at: context.date).offset,
                focusProgress(at: context.date)
            )
        }
    }

    private var requiresContinuousUpdates: Bool {
        movementPhase.isAnimated
            || focusTransition?.includes(lyricID) == true
    }

    private var stationaryFocusProgress: LyricFocusVisualProgress {
        let value: CGFloat = lyricID == focusedLyricID ? 1 : 0
        return LyricFocusVisualProgress(color: value, blur: value)
    }

    private func focusProgress(at date: Date) -> LyricFocusVisualProgress {
        guard let focusTransition,
              focusTransition.includes(lyricID) else {
            return stationaryFocusProgress
        }
        return LyricFocusVisualProgress(
            color: focusTransition.colorProgress(for: lyricID, at: date),
            blur: focusTransition.blurProgress(for: lyricID, at: date)
        )
    }
}

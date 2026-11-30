import QipaoLyrics
import SwiftUI

/// 在歌词子树内部解析初始播放焦点，避免外层播放器壳层订阅进度而频繁重建菜单。
struct DesktopPlaybackPositionedLyricsView: View {
    @Environment(DesktopAppModel.self) private var model

    var compact = false
    var allowsLyricBlur = true
    var foregroundColor: Color = .primary
    var isActive = true
    var isPresented = true
    var keepsPlaybackFocusSynchronized = false
    var visualScale: CGFloat = 1
    /// 补偿外层顶部留白抬升量，使全屏歌词焦点行稳定驻留在上半屏黄金视觉带。
    var focusLift: CGFloat = 0

    private var effectiveVisualScale: CGFloat {
        max(visualScale, 1)
    }

    var body: some View {
        GeometryReader { geometry in
            lyrics
                .frame(
                    width: geometry.size.width / effectiveVisualScale,
                    height: geometry.size.height / effectiveVisualScale
                )
                .scaleEffect(effectiveVisualScale, anchor: .topLeading)
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height,
                    alignment: .topLeading
                )
        }
    }

    private var lyrics: some View {
        DesktopLyricsScrollView(
            compact: compact,
            allowsLyricBlur: allowsLyricBlur,
            foregroundColor: foregroundColor,
            initialFocusID: model.currentLyricsFocusID,
            isActive: isActive,
            isPresented: isPresented,
            keepsPlaybackFocusSynchronized:
                keepsPlaybackFocusSynchronized,
            visualScale: effectiveVisualScale,
            focusLift: focusLift / effectiveVisualScale
        )
    }
}

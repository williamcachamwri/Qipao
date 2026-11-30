// 移动端注音文本视图（桌面端使用独立副本）
#if os(iOS)
import SwiftUI

/// 独立渲染注音文本流，使主歌词在注音显隐切换时保持稳定的折行与动画树。
public struct LyricRubyText: View {
    public let rows: [LyricRubyRow]
    public let romanizationFontSize: CGFloat
    public let fontWeight: LyricsFontWeight
    public let primaryColor: Color
    public let romanizationOpacity: Double
    public let staticRomanizationOpacity: Double
    public let alignment: SynchronizedLyricTextAlignment
    /// 每条视觉注音行底部预留的附加行高，主歌词与注音层间距由父容器控制。
    public let lineHeightAdjustment: CGFloat
    public let playbackTime: TimeInterval
    public let rendererStyle: LyricGlowTextRenderer.Style
    public let appliesTimingEffects: Bool
    public let timingEffectsStrength: Double

    public var body: some View {
        VStack(
            alignment: alignment.horizontalAlignment,
            spacing: max(lineHeightAdjustment, 0)
        ) {
            ForEach(rows) { row in
                romanizationView(for: row)
                    .frame(
                        width: row.width,
                        alignment: .leading
                    )
                    .frame(
                        maxWidth: .infinity,
                        alignment: alignment.frameAlignment
                    )
            }
        }
        .accessibilityHidden(true)
    }

    private func romanizationView(
        for row: LyricRubyRow
    ) -> some View {
        row.romanizationText
            .font(
                .system(
                    size: romanizationFontSize,
                    weight: fontWeight.swiftUIWeight
                )
            )
            .foregroundStyle(
                primaryColor.opacity(
                    appliesTimingEffects && row.hasTimedContent
                        ? romanizationOpacity
                        : staticRomanizationOpacity
                )
            )
            .fixedSize()
            .textRenderer(
                LyricRomanizationTextRenderer(
                    playbackTime: playbackTime,
                    unplayedOpacity:
                        rendererStyle.unplayedOpacity,
                    focusOpacityEndpoints:
                        rendererStyle.focusOpacityEndpoints,
                    revealFeatherWidth:
                        rendererStyle
                            .lineProgressionGradientFeather,
                    lineFinishProgressAnimationDuration:
                        rendererStyle
                            .lineFinishProgressAnimationDuration,
                    trailingVisualOverflow:
                        row.romanizationTrailingVisualOverflow,
                    appliesTimingEffects:
                        appliesTimingEffects
                            && row.hasTimedContent,
                    timingEffectsStrength:
                        timingEffectsStrength
                )
            )
            .transaction { $0.animation = nil }
            .frame(
                width: row.width,
                alignment: .leading
            )
    }
}
#endif

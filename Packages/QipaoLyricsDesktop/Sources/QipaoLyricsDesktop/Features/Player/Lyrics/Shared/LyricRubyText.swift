import QipaoLyrics
import SwiftUI

struct LyricRubyText: View {
    let rows: [LyricRubyRow]
    let fontSize: CGFloat
    let romanizationFontSize: CGFloat
    let fontWeight: LyricsFontWeight
    let primaryColor: Color
    let romanizationOpacity: Double
    let alignment: SynchronizedLyricTextAlignment
    let annotationSpacing: CGFloat
    /// 将注音几何占位与可见度解耦，防止焦点行显现注音时改变行锚点引发跳动。
    let annotationLayoutExpansion: CGFloat
    let annotationVisibility: CGFloat
    let playbackTime: TimeInterval
    let rendererStyle: LyricGlowTextRenderer.Style
    let appliesTimingEffects: Bool
    let timingEffectsStrength: Double

    var body: some View {
        VStack(
            alignment: alignment.horizontalAlignment,
            spacing: max(fontSize * 0.06, 2)
        ) {
            ForEach(rows) { row in
                LyricAnnotationLayout(
                    expansion: annotationLayoutExpansion,
                    spacing: annotationSpacing
                ) {
                    originalView(for: row)
                    romanizationView(for: row)
                }
                .frame(
                    width: row.width,
                    alignment: .leading
                )
                .frame(
                    maxWidth: .infinity,
                    alignment: alignment.frameAlignment
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.plainOriginalText)
            }
        }
    }

    private func originalView(
        for row: LyricRubyRow
    ) -> some View {
        row.originalText
            .font(
                .system(
                    size: fontSize,
                    weight: fontWeight.swiftUIWeight
                )
            )
            .foregroundStyle(primaryColor)
            // 注音单元依赖显式水平偏移定位，始终从行首左对齐起排以防右对齐对唱行溢出。
            .multilineTextAlignment(.leading)
            .fixedSize()
            .textRenderer(
                LyricGlowTextRenderer(
                    playbackTime: playbackTime,
                    style: rendererStyle,
                    layoutConfiguration: .init(
                        width: nil,
                        centersLines: false,
                        trailingVisualOverflow:
                            row.originalTrailingVisualOverflow
                    ),
                    appliesTimingEffects: appliesTimingEffects,
                    timingEffectsStrength: timingEffectsStrength
                )
            )
            .transaction { $0.animation = nil }
            .frame(
                width: row.width,
                alignment: .leading
            )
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
                primaryColor.opacity(romanizationOpacity)
            )
            // 注音文本同样固定从行首左对齐起排，由内部水平偏移精确控制对齐位置。
            .multilineTextAlignment(.leading)
            .fixedSize()
            .textRenderer(
                LyricRomanizationTextRenderer(
                    playbackTime: playbackTime,
                    unplayedOpacity: rendererStyle.unplayedOpacity,
                    trailingVisualOverflow:
                        row.romanizationTrailingVisualOverflow,
                    appliesTimingEffects: appliesTimingEffects,
                    timingEffectsStrength: timingEffectsStrength
                )
            )
            .transaction { $0.animation = nil }
            .frame(
                width: row.width,
                alignment: .leading
            )
            .opacity(annotationVisibility)
            .accessibilityHidden(true)
    }
}

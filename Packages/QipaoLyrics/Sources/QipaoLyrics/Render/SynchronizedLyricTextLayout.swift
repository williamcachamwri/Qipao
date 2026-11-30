// 移动端歌词排版缓存模块（桌面端使用独立实现）
#if os(iOS)
import SwiftUI

/// 按量化容器宽度与字体参数缓存整行歌词与注音排版，避免逐帧重建富文本。
@MainActor
public struct SynchronizedLyricTextLayout {
    public let synchronizedText: Text
    public let pseudoSynchronizedText: Text
    public let layoutStableText: Text
    public let hasPseudoSyllables: Bool
    public let timedPlaybackRange: ClosedRange<TimeInterval>?
    public let romanizationRows: [LyricRubyRow]
    public let primaryTrailingVisualOverflow: CGFloat

    private struct Key: Hashable {
        let lineID: LyricLine.ID
        let usesPseudoTiming: Bool
        let fontSize: CGFloat
        let romanizationFontSize: CGFloat
        let fontWeight: LyricsFontWeight
        let includesRomanization: Bool
        let showsRomanization: Bool
        let quantizedLayoutWidth: CGFloat?
        let promotedLayoutScale: CGFloat
        let playbackScaleRange: ClosedRange<CGFloat>?
        let romanizationFontWeight: LyricsFontWeight
        let minimumWordSpacing: CGFloat
    }

    private struct Entry {
        let line: LyricLine
        let layout: SynchronizedLyricTextLayout
    }

    private static var entries: [Key: Entry] = [:]
    private static var insertionOrder: [Key] = []
    private static let capacity = 320

    private static func quantizeWidth(_ width: CGFloat?) -> CGFloat? {
        guard let width, width.isFinite, width > 0 else { return nil }
        return (width * 2).rounded() / 2
    }

    public static func resolve(
        line: LyricLine,
        usesPseudoTiming: Bool,
        fontSize: CGFloat,
        romanizationFontSize: CGFloat,
        fontWeight: LyricsFontWeight,
        includesRomanization: Bool,
        showsRomanization: Bool,
        layoutWidth: CGFloat?,
        promotedLayoutScale: CGFloat,
        playbackScaleRange: ClosedRange<CGFloat>?,
        romanizationFontWeight: LyricsFontWeight,
        minimumWordSpacing: CGFloat
    ) -> SynchronizedLyricTextLayout {
        let qWidth = quantizeWidth(layoutWidth)
        let key = Key(
            lineID: line.id,
            usesPseudoTiming: usesPseudoTiming,
            fontSize: fontSize,
            romanizationFontSize: romanizationFontSize,
            fontWeight: fontWeight,
            includesRomanization: includesRomanization,
            showsRomanization: showsRomanization,
            quantizedLayoutWidth: qWidth,
            promotedLayoutScale: promotedLayoutScale,
            playbackScaleRange: playbackScaleRange,
            romanizationFontWeight: romanizationFontWeight,
            minimumWordSpacing: minimumWordSpacing
        )
        if let entry = entries[key], entry.line == line {
            return entry.layout
        }
        let layout = SynchronizedLyricTextLayout(
            line: line,
            usesPseudoTiming: usesPseudoTiming,
            fontSize: fontSize,
            romanizationFontSize: romanizationFontSize,
            fontWeight: fontWeight,
            includesRomanization: includesRomanization,
            showsRomanization: showsRomanization,
            layoutWidth: qWidth,
            promotedLayoutScale: promotedLayoutScale,
            playbackScaleRange: playbackScaleRange,
            romanizationFontWeight: romanizationFontWeight,
            minimumWordSpacing: minimumWordSpacing
        )
        if entries[key] == nil {
            insertionOrder.append(key)
            if insertionOrder.count > capacity {
                let evicted = insertionOrder.removeFirst()
                entries.removeValue(forKey: evicted)
            }
        }
        entries[key] = Entry(line: line, layout: layout)
        return layout
    }

    private init(
        line: LyricLine,
        usesPseudoTiming: Bool,
        fontSize: CGFloat,
        romanizationFontSize: CGFloat,
        fontWeight: LyricsFontWeight,
        includesRomanization: Bool,
        showsRomanization: Bool,
        layoutWidth: CGFloat?,
        promotedLayoutScale: CGFloat,
        playbackScaleRange: ClosedRange<CGFloat>?,
        romanizationFontWeight: LyricsFontWeight,
        minimumWordSpacing: CGFloat
    ) {
        let needsPseudo = usesPseudoTiming && line.syllables.isEmpty
        let pseudoSyllables = needsPseudo
            ? line.makePseudoSyllables()
            : []
        let activeSyllables = line.syllables.isEmpty
            ? pseudoSyllables
            : line.syllables
        let timedLayoutWidth = layoutWidth.map {
            $0 / max(playbackScaleRange?.upperBound ?? 1, 1)
        }
        let calculationScale = promotedLayoutScale.isFinite
            ? max(promotedLayoutScale, 1)
            : 1
        let rubyLayoutWidth = timedLayoutWidth.map {
            $0 / calculationScale
        }
        hasPseudoSyllables = !pseudoSyllables.isEmpty
        let romanizationUnits =
            includesRomanization
                ? LyricRomanizationAligner.units(
                    for: line,
                    activeSyllables: activeSyllables
                )
                : []
        let romanizationPlan = LyricRubyLayoutPlanner.plan(
            for: romanizationUnits,
            fontSize: fontSize,
            romanizationFontSize:
                romanizationFontSize,
            primaryFontWeight: fontWeight,
            romanizationFontWeight:
                romanizationFontWeight,
            availableWidth: rubyLayoutWidth,
            minimumWordSpacing: CGFloat(
                minimumWordSpacing
            )
        )
        romanizationRows = romanizationPlan.rows
        let usesRomanizationLayout =
            showsRomanization
            && romanizationUnits.map(\.originalText).joined() == line.text
        let primaryLineBreakOffsets =
            usesRomanizationLayout
                ? romanizationPlan.sourceLineBreakCharacterOffsets
                : nil
        let primaryHorizontalOffsets =
            usesRomanizationLayout
                ? romanizationPlan
                    .sourceHorizontalOffsetsByCharacterOffset
                : [:]
        primaryTrailingVisualOverflow =
            primaryHorizontalOffsets.values.max() ?? 0
        synchronizedText = line.syllables.isEmpty
            ? Text(verbatim: "")
            : TimedLyricTextBuilder.text(
                from: line.syllables,
                constrainedWidth: timedLayoutWidth,
                fontSize: fontSize * calculationScale,
                fontWeight: fontWeight,
                forcedLineBreakCharacterOffsets: primaryLineBreakOffsets,
                forcedHorizontalOffsetsByCharacterOffset:
                    primaryHorizontalOffsets
            )
        pseudoSynchronizedText = pseudoSyllables.isEmpty
            ? Text(verbatim: "")
            : TimedLyricTextBuilder.text(
                from: pseudoSyllables,
                constrainedWidth: timedLayoutWidth,
                fontSize: fontSize * calculationScale,
                fontWeight: fontWeight,
                forcedLineBreakCharacterOffsets: primaryLineBreakOffsets,
                forcedHorizontalOffsetsByCharacterOffset:
                    primaryHorizontalOffsets
            )
        layoutStableText = TimedLyricTextBuilder.text(
            from: line.text,
            constrainedWidth: layoutWidth,
            fontSize: fontSize * calculationScale,
            fontWeight: fontWeight,
            forcedLineBreakCharacterOffsets: primaryLineBreakOffsets,
            forcedHorizontalOffsetsByCharacterOffset:
                primaryHorizontalOffsets
        )
        if let firstSyllable = activeSyllables.first,
           let lastSyllable = activeSyllables.last,
           lastSyllable.endTime > firstSyllable.startTime {
            timedPlaybackRange = firstSyllable.startTime...lastSyllable.endTime
        } else {
            timedPlaybackRange = nil
        }
    }
}
#endif

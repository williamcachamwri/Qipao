import QipaoLyrics
import SwiftUI

/// 按量化容器宽度与字体参数缓存整行歌词与注音排版，避免逐帧重建富文本。
@MainActor
struct SynchronizedLyricTextLayout {
    let synchronizedText: Text
    let pseudoSynchronizedText: Text
    let layoutStableText: Text
    let hasPseudoSyllables: Bool
    let timedPlaybackRange: ClosedRange<TimeInterval>?
    let romanizationRows: [LyricRubyRow]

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
    }

    private struct LineFingerprint: Equatable {
        let time: TimeInterval
        let duration: TimeInterval?
        let text: String
        let syllableCount: Int
        let firstSyllableStart: TimeInterval?
        let lastSyllableEnd: TimeInterval?
        let romanization: String?
        let romanizationSyllableCount: Int
        let translation: String?
        let hasBackgroundVocal: Bool

        init(_ line: LyricLine) {
            self.time = line.time
            self.duration = line.duration
            self.text = line.text
            self.syllableCount = line.syllables.count
            self.firstSyllableStart = line.syllables.first?.startTime
            self.lastSyllableEnd = line.syllables.last?.endTime
            self.romanization = line.romanization
            self.romanizationSyllableCount = line.romanizationSyllables.count
            self.translation = line.translation
            self.hasBackgroundVocal = line.backgroundVocal != nil
        }
    }

    private struct Entry {
        let fingerprint: LineFingerprint
        let layout: SynchronizedLyricTextLayout
    }

    private static var entries: [Key: Entry] = [:]
    private static var insertionOrder: [Key] = []
    private static let capacity = 320

    private static func quantizeWidth(_ width: CGFloat?) -> CGFloat? {
        guard let width, width.isFinite, width > 0 else { return nil }
        return (width * 2).rounded() / 2
    }

    static func resolve(
        line: LyricLine,
        usesPseudoTiming: Bool,
        fontSize: CGFloat,
        romanizationFontSize: CGFloat,
        fontWeight: LyricsFontWeight,
        includesRomanization: Bool,
        showsRomanization: Bool,
        layoutWidth: CGFloat?,
        promotedLayoutScale: CGFloat,
        playbackScaleRange: ClosedRange<CGFloat>?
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
            playbackScaleRange: playbackScaleRange
        )
        let fingerprint = LineFingerprint(line)
        if let entry = entries[key], entry.fingerprint == fingerprint {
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
            playbackScaleRange: playbackScaleRange
        )
        if entries[key] == nil {
            insertionOrder.append(key)
            if insertionOrder.count > capacity {
                let evicted = insertionOrder.removeFirst()
                entries.removeValue(forKey: evicted)
            }
        }
        entries[key] = Entry(fingerprint: fingerprint, layout: layout)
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
        playbackScaleRange: ClosedRange<CGFloat>?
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
        synchronizedText = line.syllables.isEmpty
            ? Text(verbatim: "")
            : TimedLyricTextBuilder.text(
                from: line.syllables,
                constrainedWidth: timedLayoutWidth,
                fontSize: fontSize * calculationScale,
                fontWeight: fontWeight
            )
        pseudoSynchronizedText = pseudoSyllables.isEmpty
            ? Text(verbatim: "")
            : TimedLyricTextBuilder.text(
                from: pseudoSyllables,
                constrainedWidth: timedLayoutWidth,
                fontSize: fontSize * calculationScale,
                fontWeight: fontWeight
            )
        layoutStableText = TimedLyricTextBuilder.text(
            from: line.text,
            constrainedWidth: layoutWidth,
            fontSize: fontSize * calculationScale,
            fontWeight: fontWeight
        )
        hasPseudoSyllables = !pseudoSyllables.isEmpty
        let romanizationUnits =
            includesRomanization && showsRomanization
                ? LyricRomanizationAligner.units(
                    for: line,
                    activeSyllables: activeSyllables
                )
                : []
        romanizationRows = LyricRubyLayoutPlanner.rows(
            for: romanizationUnits,
            fontSize: fontSize,
            romanizationFontSize:
                romanizationFontSize,
            fontWeight: fontWeight,
            availableWidth: rubyLayoutWidth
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

// 移动端注音富文本构造器（桌面端使用独立副本）
#if os(iOS)
import SwiftUI

// 纯值类型富文本构造工具不绑定主线程隔离，供排版规划器安全同步调用。
public enum LyricRubyTextBuilder {
    public static func romanizationText(
        from units: [LyricRubyPlacementUnit]
    ) -> Text {
        units.reduce(into: LyricAttributedText(verbatim: "")) { result, unit in
            guard let romanization = unit.lyric.romanizationText else {
                return
            }
            let fragment: LyricAttributedText
            if hasTimedRomanization(unit.lyric) {
                fragment = timedText(
                    syllables:
                        unit.lyric.romanizationSyllables
                )
            } else {
                fragment = LyricAttributedText(verbatim: romanization)
            }
            let placedFragment = fragment.customAttribute(
                LyricRubyPlacementTextAttribute(
                    horizontalOffset: unit.romanizationOffset
                )
            )
            result.append(placedFragment)
        }.text
    }

    public static func hasTimedRomanization(
        _ unit: LyricRubyUnit
    ) -> Bool {
        guard unit.hasAuthoredRomanizationTiming,
              let source = unit.romanizationText else {
            return false
        }
        let syllables = unit.romanizationSyllables.filter {
            !$0.text.isEmpty
        }
        return !syllables.isEmpty
            && syllables.map(\.text).joined() == source
    }

    private static func timedText(
        syllables: [LyricSyllable]
    ) -> LyricAttributedText {
        syllables.filter { !$0.text.isEmpty }.reduce(into:
            LyricAttributedText(verbatim: "")
        ) {
            result,
            syllable in
            let isWhitespace = syllable.text.allSatisfy(\.isWhitespace)
            let fragment = LyricAttributedText(verbatim: syllable.text)
                .customAttribute(
                    LyricTimingTextAttribute(
                        startTime: syllable.startTime,
                        endTime: max(
                            syllable.endTime,
                            syllable.startTime
                        ),
                        syllableStartTime: syllable.startTime,
                        syllableEndTime: max(
                            syllable.endTime,
                            syllable.startTime
                        ),
                        characterIndex: 0,
                        characterCount: 1,
                        wordStartTime: syllable.startTime,
                        wordEndTime: max(
                            syllable.endTime,
                            syllable.startTime
                        ),
                        wordCharacterIndex: 0,
                        wordCharacterCount: 1,
                        usesWordTimingForLongTone: false,
                        isWhitespace: isWhitespace
                    )
                )
            result.append(fragment)
        }
    }
}
#endif

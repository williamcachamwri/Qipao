import QipaoLyrics
import SwiftUI

/// 将整行逐字运行合并进单一属性字符串，消除逐字符文本插值带来的长句排版卡顿。
struct LyricAttributedText {
    private var content: AttributedString

    init(verbatim source: String) {
        content = AttributedString(source)
    }

    mutating func append(_ fragment: Self) {
        content.append(fragment.content)
    }

    func customAttribute(_ timing: LyricTimingTextAttribute) -> Self {
        var result = self
        result.content[LyricTimingAttributeKey.self] = timing
        return result
    }

    func customAttribute(_ placement: LyricRubyPlacementTextAttribute) -> Self {
        var result = self
        result.content[LyricPlacementAttributeKey.self] = placement
        return result
    }

    var text: Text {
        #if os(macOS)
        if #unavailable(macOS 26) {
            // 低版本系统回退非本地化文本拼接，高版本直接桥接自定义文本渲染器属性。
            return content.runs.reduce(Text(verbatim: "")) { result, run in
                var fragment = Text(verbatim: String(content[run.range].characters))
                if let timing = run[LyricTimingAttributeKey.self] {
                    fragment = fragment.customAttribute(timing)
                }
                if let placement = run[LyricPlacementAttributeKey.self] {
                    fragment = fragment.customAttribute(placement)
                }
                return result + fragment
            }
        }
        #endif
        return Text(content)
    }
}

nonisolated private enum LyricTimingAttributeKey: AttributedStringKey {
    typealias Value = LyricTimingTextAttribute
    static let name = "MeloX.lyricTiming"
}

nonisolated private enum LyricPlacementAttributeKey: AttributedStringKey {
    typealias Value = LyricRubyPlacementTextAttribute
    static let name = "MeloX.lyricPlacement"
}

nonisolated private struct LyricAttributeScope: AttributeScope {
    let timing: LyricTimingAttributeKey
    let placement: LyricPlacementAttributeKey
    let swiftUI: AttributeScopes.SwiftUIAttributes
}

@available(iOS 26, macOS 26, *)
private struct LyricTextFormatting: AttributedTextFormattingDefinition {
    var body: some AttributedTextFormattingDefinition<LyricAttributeScope> {}
}

extension View {
    @ViewBuilder
    func lyricTextAttributes() -> some View {
        if #available(iOS 26, macOS 26, *) {
            attributedTextFormattingDefinition(LyricTextFormatting())
        } else {
            self
        }
    }
}

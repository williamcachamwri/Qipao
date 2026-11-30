// 移动端歌词富文本拼接器（桌面端使用独立副本）
#if os(iOS)
import SwiftUI

/// 将整行逐字片段合并进单一属性字符串，避免逐字符文本拼接阻塞长句排版。
public struct LyricAttributedText {
    private var content: AttributedString

    public init(verbatim source: String) {
        content = AttributedString(source)
    }

    mutating func append(_ fragment: Self) {
        content.append(fragment.content)
    }

    public func customAttribute(_ timing: LyricTimingTextAttribute) -> Self {
        var result = self
        result.content[LyricTimingAttributeKey.self] = timing
        return result
    }

    public func customAttribute(_ placement: LyricRubyPlacementTextAttribute) -> Self {
        var result = self
        result.content[LyricPlacementAttributeKey.self] = placement
        return result
    }

    public var text: Text {
        #if os(macOS)
        if #unavailable(macOS 26) {
            // 低版本系统使用非本地化文本拼接回退，高版本直接透传自定义文本渲染属性。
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
    public static let name = "MeloX.lyricTiming"
}

nonisolated private enum LyricPlacementAttributeKey: AttributedStringKey {
    typealias Value = LyricRubyPlacementTextAttribute
    public static let name = "MeloX.lyricPlacement"
}

nonisolated private struct LyricAttributeScope: AttributeScope {
    public let timing: LyricTimingAttributeKey
    public let placement: LyricPlacementAttributeKey
    public let swiftUI: AttributeScopes.SwiftUIAttributes
}

@available(iOS 26, macOS 26, *)
private struct LyricTextFormatting: AttributedTextFormattingDefinition {
    public var body: some AttributedTextFormattingDefinition<LyricAttributeScope> {}
}

extension View {
    @ViewBuilder
    public func lyricTextAttributes() -> some View {
        if #available(iOS 26, macOS 26, *) {
            attributedTextFormattingDefinition(LyricTextFormatting())
        } else {
            self
        }
    }
}
#endif

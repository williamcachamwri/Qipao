import Foundation

/// 支持无音调检索越南语与拉丁重音字符的搜索文本归一化折叠工具
public enum SearchTextFold {
    public static func normalized(_ input: String) -> String {
        let lowered = input.lowercased()
        let ascii = lowered.applyingTransform(StringTransform("Latin-ASCII"), reverse: false) ?? lowered
        let folded = ascii.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        return folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

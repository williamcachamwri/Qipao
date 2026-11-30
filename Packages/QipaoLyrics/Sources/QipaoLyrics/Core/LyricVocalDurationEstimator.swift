import Foundation

public enum LyricVocalDurationEstimator {
    /// 在保持逐行歌词显示区间不变的前提下，保守估算实际唱词尾部以识别间奏。
    public static func estimatedDuration(for text: String) -> TimeInterval {
        let visibleCharacterCount = text.filter { !$0.isWhitespace }.count
        return min(max(Double(visibleCharacterCount) * 0.32, 2), 8)
    }
}

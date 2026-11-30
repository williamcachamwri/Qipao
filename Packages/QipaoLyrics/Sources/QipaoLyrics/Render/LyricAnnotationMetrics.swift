// 移动端歌词副文本间距常量（桌面端使用独立副本）
#if os(iOS)
import CoreGraphics

public enum LyricAnnotationMetrics {
    public static let verticalSpacing: CGFloat = 4
}
#endif

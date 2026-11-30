// 移动端歌词行宽自适应缩放器（桌面端使用独立副本）
#if os(iOS)
import SwiftUI

public enum LyricLineFitting {
    public static func validWidth(_ width: CGFloat?) -> CGFloat? {
        guard let width, width.isFinite, width > 0 else {
            return nil
        }
        return width
    }

    public static func drawingScale(
        for layout: Text.Layout,
        constrainedWidth: CGFloat?,
        trailingSafety: CGFloat
    ) -> CGFloat? {
        guard let width = validWidth(constrainedWidth) else {
            return nil
        }

        let widestLine = layout.reduce(CGFloat.zero) { widest, line in
            let lineWidth = line.typographicBounds.rect.width
            return lineWidth.isFinite ? max(widest, lineWidth) : widest
        }
        guard widestLine > 0 else { return nil }

        let availableWidth = max(
            width - max(trailingSafety, 0),
            1
        )
        // 折行歌词各视觉行共享同一缩小比例，确保短尾行与满宽行字号一致。
        return min(max(availableWidth / widestLine, 0), 1)
    }

    public static func drawingTransform(
        for line: Text.Layout.Line,
        scale: CGFloat?,
        centersLine: Bool
    ) -> CGAffineTransform? {
        guard let scale else { return nil }

        let bounds = line.typographicBounds.rect
        guard bounds.width.isFinite,
              bounds.width > 0,
              bounds.minX.isFinite,
              bounds.midY.isFinite else {
            return nil
        }

        let translationX: CGFloat
        if centersLine {
            // 居中行已被外层定位，仅在超宽时围绕自身中心缩放以避免双重居中右偏。
            guard scale < 1 else { return nil }
            translationX = bounds.midX * (1 - scale)
        } else {
            translationX = -bounds.minX * scale
        }
        let translationY = bounds.midY * (1 - scale)

        guard scale < 1
                || abs(translationX) > 0.001
                || abs(translationY) > 0.001 else {
            return nil
        }
        return CGAffineTransform(
            a: scale,
            b: 0,
            c: 0,
            d: scale,
            tx: translationX,
            ty: translationY
        )
    }
}
#endif

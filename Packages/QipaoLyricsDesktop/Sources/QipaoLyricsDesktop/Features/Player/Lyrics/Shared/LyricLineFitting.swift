import QipaoLyrics
import SwiftUI

enum LyricLineFitting {
    static func validWidth(_ width: CGFloat?) -> CGFloat? {
        guard let width, width.isFinite, width > 0 else {
            return nil
        }
        return width
    }

    static func drawingScale(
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
        // 折行歌词各视觉行共享同一缩小比例，确保短尾行与满宽行字号统一。
        return min(max(availableWidth / widestLine, 0), 1)
    }

    static func drawingTransform(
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
            // 居中行仅在超宽时围绕原生中心等比缩放，避免重复居中造成整句右偏。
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

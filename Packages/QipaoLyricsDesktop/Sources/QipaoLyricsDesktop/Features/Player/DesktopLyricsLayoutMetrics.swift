import QipaoLyrics
import CoreGraphics

enum DesktopLyricsLayoutMetrics {
    private static let compactLineSpacingScale: CGFloat = 22.0 / 48.0
    private static let textLayoutWidthQuantum: CGFloat = 4
    private static let visualFocusAnchorQuantum: CGFloat = 2

    static func lineSpacing(
        setting: Double,
        compact: Bool,
        usesAppleMusicMotion: Bool,
        fontSize: CGFloat? = nil
    ) -> CGFloat {
        let base = CGFloat(setting)
        let scale: CGFloat = {
            guard let fontSize, fontSize > 0 else { return 1.0 }
            return min(max(fontSize / 34.0, 0.48), 1.22)
        }()
        if usesAppleMusicMotion {
            return max(base * scale, compact ? 14 : 16)
        }
        guard compact else {
            return max(base * scale, 16)
        }
        return max(base * compactLineSpacingScale * scale, 16)
    }

    /// 在窗口实时缩放期间按四点步进量化文本排版宽度，避免逐像素重建全部可见歌词排版。
    static func textLayoutWidth(
        viewportWidth: CGFloat,
        compact: Bool
    ) -> CGFloat {
        // 紧凑与全屏歌词模式均在左右两侧保留二十点水平内边距。
        let horizontalInset: CGFloat = 40
        let availableWidth = max(viewportWidth - horizontalInset, 1)
        let quantizedWidth = (
            availableWidth / textLayoutWidthQuantum
        ).rounded(.down) * textLayoutWidthQuantum
        return max(quantizedWidth, 1)
    }

    /// 对视觉焦点纵坐标按两点步进量化，防止纯高度微调导致所有歌词行重算景深模糊。
    static func visualFocusAnchorY(
        viewportHeight: CGFloat,
        focusPosition: CGFloat
    ) -> CGFloat {
        quantizedVisualFocusAnchorY(
            max(viewportHeight, 0) * focusPosition
        )
    }

    static func quantizedVisualFocusAnchorY(
        _ anchorY: CGFloat
    ) -> CGFloat {
        return (
            anchorY / visualFocusAnchorQuantum
        ).rounded() * visualFocusAnchorQuantum
    }
}

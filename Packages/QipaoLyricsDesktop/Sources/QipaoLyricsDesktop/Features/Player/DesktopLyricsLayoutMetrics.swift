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

    /// Keeps expensive timed-text and ruby layout cache keys stable while a
    /// window is live-resized. Four-point width steps are visually
    /// indistinguishable here and avoid rebuilding every visible lyric for
    /// every single-point resize event.
    static func textLayoutWidth(
        viewportWidth: CGFloat,
        compact: Bool
    ) -> CGFloat {
        // LyricsX installs a 20-point interface inset on both horizontal
        // edges in both compact and full player presentations.
        let horizontalInset: CGFloat = 40
        let availableWidth = max(viewportWidth - horizontalInset, 1)
        let quantizedWidth = (
            availableWidth / textLayoutWidthQuantum
        ).rounded(.down) * textLayoutWidthQuantum
        return max(quantizedWidth, 1)
    }

    /// Distance blur only needs a visually stable focal point. Quantizing it
    /// prevents height-only live-resize events from invalidating every row.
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

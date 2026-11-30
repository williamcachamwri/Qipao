import CoreGraphics

struct DesktopNowPlayingLayout {
    let viewport: CGSize

    private static let expandedReferenceHeight: CGFloat = 768
    private static let expandedReferenceWidth: CGFloat = 1_200
    /// AX 实测：1239 × 600 时歌词容器 `y=88`，chrome 高 48，因此歌词面板
    /// 在 chrome 之下还有 40pt 顶部留白。
    static let lyricsTopPadding: CGFloat = 40

    private var compactHeightCompression: CGFloat {
        min(max(600 - viewport.height, 0), 50)
    }

    private var heightProgress: CGFloat {
        min(max((viewport.height - 600) / 168, 0), 1)
    }

    /// Scales proportionally on large displays while preserving breathing room for the lyrics column.
    var elementScale: CGFloat {
        min(
            max(viewport.height / Self.expandedReferenceHeight, 1),
            max(viewport.width / Self.expandedReferenceWidth, 1)
        )
    }

    var chromeHeight: CGFloat { 48 }

    var contentHeight: CGFloat {
        max(viewport.height - chromeHeight, 0)
    }

    /// MusicPlayerController.LyricsViewController constrains its named
    /// `activeBaseline` anchor to `primaryArtworkCenterY - hostedContentMinY`,
    /// keeping the focused lyric line centered horizontally across from the cover artwork.
    var hostedContentMinY: CGFloat {
        chromeHeight + Self.lyricsTopPadding
    }

    var primaryArtworkCenterY: CGFloat {
        chromeHeight + artworkTopInset + artworkSize * 0.5
    }

    var lyricsFocusAnchorOffset: CGFloat {
        max(primaryArtworkCenterY - hostedContentMinY, 0)
    }

    var lyricsViewportHeight: CGFloat {
        max(viewport.height - hostedContentMinY, 0)
    }

    var lyricsFocusLift: CGFloat {
        max(
            lyricsViewportHeight * 0.5 - lyricsFocusAnchorOffset,
            0
        )
    }

    var leading: CGFloat {
        max(viewport.width * 0.25 - playerWidth * 0.5, 0)
    }

    var trailing: CGFloat {
        max(32, viewport.width * 0.045)
    }

    var panelSpacing: CGFloat {
        max(viewport.width * 0.5 - leading - playerWidth, 0)
    }

    var panelLeading: CGFloat {
        viewport.width * 0.5
    }

    var playerWidth: CGFloat {
        (320 + heightProgress * 102) * elementScale
    }

    /// Full `1.0×` Apple Music hero artwork stage size (scales smoothly to `0.87×` when paused).
    var artworkSize: CGFloat {
        let base = 286 - compactHeightCompression * 0.52 + heightProgress * 124
        return base * elementScale
    }

    var artworkTopInset: CGFloat {
        (18 - compactHeightCompression * 0.28 + heightProgress * 42) * elementScale
    }

    var metadataTopInset: CGFloat {
        (28 - compactHeightCompression * 0.16 + heightProgress * 8) * elementScale
    }
}

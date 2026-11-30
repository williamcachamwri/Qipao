import CoreGraphics

struct DesktopNowPlayingLayout {
    let viewport: CGSize

    private static let expandedReferenceHeight: CGFloat = 768
    private static let expandedReferenceWidth: CGFloat = 1_200
    /// 标题栏下方歌词面板顶部固定留白高度。
    static let lyricsTopPadding: CGFloat = 40

    private var compactHeightCompression: CGFloat {
        min(max(600 - viewport.height, 0), 50)
    }

    private var heightProgress: CGFloat {
        min(max((viewport.height - 600) / 168, 0), 1)
    }

    /// 在大屏视口下按比例平滑放大控件尺寸并保留右侧歌词区呼吸留白。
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

    /// 将当前演唱歌词焦点基线与左侧封面垂直中心对齐的起始偏移。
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

    /// 播放态完整封面舞台边长（暂停态平滑回缩至 0.87 倍）。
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

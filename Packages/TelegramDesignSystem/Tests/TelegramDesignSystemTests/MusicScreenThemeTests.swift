import SwiftUI
import Testing
@testable import TelegramDesignSystem

/// 校验音乐界面各派生尺寸、间距与动画时序令牌的数学一致性。
@Suite("MusicScreenTheme")
struct MusicScreenThemeTests {
    @Test("迷你播放条高度等于封面高度加双侧垂直内边距")
    func miniPlayerHeight() {
        #expect(MusicMiniPlayerMetrics.art == 40)
        #expect(MusicMiniPlayerMetrics.artRadius == 6)
        #expect(MusicMiniPlayerMetrics.verticalPadding == 6)
        #expect(MusicMiniPlayerMetrics.height == 52)
        #expect(MusicMiniPlayerMetrics.height
                == MusicMiniPlayerMetrics.art + 2 * MusicMiniPlayerMetrics.verticalPadding)
    }

    @Test("播放页底部控制叠层高度等于工具栏与核心区之和")
    func nowPlayingOverlayHeights() {
        #expect(MusicNowPlayingMetrics.utilityHeight == 62)
        #expect(MusicNowPlayingMetrics.coreHeight == 279)
        #expect(MusicNowPlayingMetrics.overlayHeight == 341)
        #expect(MusicNowPlayingMetrics.overlayHeight
                == MusicNowPlayingMetrics.utilityHeight + MusicNowPlayingMetrics.coreHeight)
    }

    @Test("核心控制区四层高度与间距之和精确匹配总高度")
    func coreLayersSum() {
        let total = MusicNowPlayingMetrics.progressHeight
            + MusicNowPlayingMetrics.progressToTransport
            + MusicNowPlayingMetrics.transportRowHeight
            + MusicNowPlayingMetrics.transportToVolume
            + MusicNowPlayingMetrics.volumeHeight
            + MusicNowPlayingMetrics.volumeToSelector
            + MusicNowPlayingMetrics.selectorHeight
        #expect(abs(total - MusicNowPlayingMetrics.coreHeight) < 0.001)
    }

    @Test("封面尺寸计算预留底部核心控制区与顶部安全间距")
    func artworkReserve() {
        // 页面高度为 541 时剩余空间恰好触达 170 最小封面边长。
        #expect(MusicNowPlayingMetrics.artworkMin == 170)
        #expect(MusicNowPlayingMetrics.artworkReserve == 92)
        #expect(MusicNowPlayingMetrics.artworkMin + MusicNowPlayingMetrics.coreHeight
                + MusicNowPlayingMetrics.artworkReserve == 541)
        #expect(MusicNowPlayingMetrics.pausedArtworkScale == 0.74)
        #expect(MusicNowPlayingMetrics.artworkRadius == 12)
    }

    @Test("底部页面切换栏保持独立高度与按钮尺寸")
    func selectorInsets() {
        #expect(MusicNowPlayingMetrics.horizontal == 32)
        #expect(MusicNowPlayingMetrics.selectorHeight == 50)
        #expect(MusicNowPlayingMetrics.selectorButton == 44)
        #expect(MusicNowPlayingMetrics.badgeSize == 15)
    }

    @Test("四层控制栏显隐错峰延迟正反对称且总和恒定")
    func layerStagger() {
        #expect(MusicMotion.layerShowDelays == [0.025, 0.05, 0.075, 0.10])
        #expect(MusicMotion.layerHideDelays == [0.075, 0.05, 0.025, 0.0])
        // 每层显隐延迟之和共享同一个 0.10 秒时间窗。
        for (show, hide) in zip(MusicMotion.layerShowDelays, MusicMotion.layerHideDelays) {
            #expect(abs(show + hide - 0.10) < 0.0001)
        }
        #expect(MusicMotion.progressHiddenOffset == 180)
        #expect(MusicMotion.transportHiddenOffset == 165)
        #expect(MusicMotion.volumeHiddenOffset == 148)
        #expect(MusicMotion.selectorHiddenOffset == 128)
        #expect(MusicMotion.utilityHiddenOffset == 64)
        #expect(MusicMotion.utilityHiddenScale == 0.82)
    }

    @Test("首页推荐流分区间距为两倍边距且书架间距一致")
    func feedRhythm() {
        #expect(MusicFeedMetrics.gutter == 16)
        #expect(MusicFeedMetrics.sectionSpacing == 32)
        #expect(MusicFeedMetrics.sectionSpacing == 2 * MusicFeedMetrics.gutter)
        #expect(MusicFeedMetrics.headerToShelf == 14)
        #expect(MusicFeedMetrics.shelfSpacing == 14)
        #expect(MusicFeedMetrics.playlistCard == 166)
        #expect(MusicFeedMetrics.songCard == 154)
        #expect(MusicFeedMetrics.cardTextGap == 8)
    }

    @Test("快捷入口磁贴具有统一高度与六组互异渐变色对")
    func quickActions() {
        #expect(MusicQuickActionMetrics.compactHeight == 132)
        #expect(MusicQuickActionMetrics.compactWidth == 230)
        #expect(MusicQuickActionMetrics.radius == 14)
        #expect(MusicQuickActionMetrics.gap == MusicFeedMetrics.gutter)
        #expect(MusicQuickActionMetrics.gradientPairs.count == 6)
        #expect(MusicQuickActionMetrics.gradientPairs.allSatisfy { $0.from != $0.to })
    }

    @Test("设置卡片分割线起始位置略早于文本列左边缘")
    func settingsCard() {
        #expect(MusicSettingsMetrics.cardRadius == 26)
        #expect(MusicSettingsMetrics.rowMinHeight == 68)
        // 行内边距、图标列与图文间距之和为 62，分割线缩进为 58。
        #expect(MusicSettingsMetrics.rowPaddingH + MusicSettingsMetrics.rowIconWidth
                + MusicSettingsMetrics.rowIconGap == 62)
        #expect(MusicSettingsMetrics.dividerLeading == 58)
        #expect(MusicSettingsMetrics.headerToCard == 10)
        #expect(MusicSettingsMetrics.headerPadding == 14)
    }

    @Test("歌单详情英雄区封面与各级间距符合规范")
    func playlistHero() {
        #expect(MusicPlaylistMetrics.heroArtRadius == 12)
        #expect(MusicPlaylistMetrics.heroShadowRadius == 18)
        #expect(MusicPlaylistMetrics.heroShadowY == 10)
        #expect(MusicPlaylistMetrics.heroSidePadding == 24)
        #expect(MusicPlaylistMetrics.heroTop == 26)
        #expect(MusicPlaylistMetrics.heroArtToTitle == 24)
        #expect(MusicPlaylistMetrics.heroToActions == 17)
        #expect(MusicPlaylistMetrics.actionGap == MusicFeedMetrics.shelfSpacing)
        #expect(MusicPlaylistMetrics.addArt == 52)
        #expect(MusicPlaylistMetrics.rowArt == 54)
    }

    @Test("各级表面的封面圆角按容器层级递增")
    func artworkRadii() {
        #expect(MusicMiniPlayerMetrics.artRadius == 6)
        #expect(MusicPlaylistMetrics.trackArtRadius == 6)
        #expect(MusicPlaylistMetrics.rowArtRadius == 7)
        #expect(MusicPlaylistMetrics.addArtRadius == 7)
        #expect(MusicArtworkMetrics.radius == 10)
        #expect(MusicNowPlayingMetrics.artworkRadius == 12)
        #expect(MusicQuickActionMetrics.radius == 14)
    }

    @Test("切页动画收敛时间窗保持严格递减顺序")
    func settlement() {
        // 过阻尼弹簧约在 0.5845 秒完全静止，协调器窗口按切页类型递减。
        #expect(MusicMotion.pageSpringSettling > 0.58)
        #expect(MusicMotion.pageSpringSettling < 0.59)
        #expect(MusicMotion.settleStandard == 0.50)
        #expect(MusicMotion.settleDirectAlternate == 0.46)
        #expect(MusicMotion.settleHiddenQueue == 0.42)
        #expect(MusicMotion.settleStandard > MusicMotion.settleDirectAlternate)
        #expect(MusicMotion.settleDirectAlternate > MusicMotion.settleHiddenQueue)
    }

    @Test("待播队列胶囊圆角为高度一半且行封面与曲目行一致")
    func queue() {
        #expect(MusicQueueMetrics.pillHeight == 44)
        #expect(MusicQueueMetrics.pillRadius == MusicQueueMetrics.pillHeight / 2)
        #expect(MusicQueueMetrics.rowArt == MusicPlaylistMetrics.trackArt)
        #expect(MusicQueueMetrics.rowArtRadius == MusicMiniPlayerMetrics.artRadius)
        #expect(MusicQueueMetrics.rowArt == 48)
    }

    @Test("强调色在深色下解析为纯白并在浅色下解析为深黑")
    func tint() {
        let dark = SRGBComponents(rgb: MusicTint.darkAccentRGB)
        #expect(dark.red == 1.0)
        #expect(dark.green == 1.0)
        #expect(dark.blue == 1.0)
        let light = SRGBComponents(rgb: MusicTint.lightAccentRGB)
        #expect(light.red < 0.1)
    }
}

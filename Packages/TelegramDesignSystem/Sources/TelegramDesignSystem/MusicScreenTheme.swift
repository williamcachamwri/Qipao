#if canImport(AppKit)
import AppKit
#endif
import SwiftUI

/// 自适应黑白单色强调体系（深色纯白、浅色深黑，以及反色高对比前景墨色）。
public enum MusicTint {
    public static let darkAccentRGB: UInt32 = 0xffffff
    public static let lightAccentRGB: UInt32 = 0x0d0e11
    public static let accentRGB: UInt32 = darkAccentRGB
    public static let codaAccentRGB: UInt32 = darkAccentRGB

    /// 主界面自适应强调色（深色白、浅色黑）。
    public static let accent: Color = {
        #if canImport(AppKit)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
                    : NSColor(srgbRed: 13.0 / 255.0, green: 14.0 / 255.0, blue: 17.0 / 255.0, alpha: 1.0)
            }
        )
        #else
        return Color.primary
        #endif
    }()

    /// 实心强调底色上的高对比反色文字与图标前景（深色黑、浅色白）。
    public static let onAccent: Color = {
        #if canImport(AppKit)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(srgbRed: 13.0 / 255.0, green: 14.0 / 255.0, blue: 17.0 / 255.0, alpha: 1.0)
                    : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            }
        )
        #else
        return Color(white: 0.05)
        #endif
    }()

    public static let codaAccent: Color = accent
}

/// 专辑封面圆角、占位底色、加载淡入曲线与最大英雄封面尺寸。
public enum MusicArtworkMetrics {
    /// 卡片封面默认圆角半径。
    public static let radius: CGFloat = 10
    /// 封面加载占位背景不透明度。
    public static let placeholderFill: Double = 0.12
    /// 封面缺失占位音符字号。
    public static let placeholderGlyph = Font.title2
    /// 封面图像解码完成后的淡入曲线。
    public static let loadFade = Animation.easeOut(duration: 0.18)
    /// 歌单与播放器英雄封面的最大边长。
    public static let heroSide: CGFloat = 300
}

/// 封面色彩提取、高斯模糊半径、内存缓存限额与明暗可读性遮罩参数。
public enum MusicArtworkPalette {
    /// 色彩提取缩略图的最大采样边长。
    public static let sourceMaxSide: CGFloat = 160
    /// 背景封面色彩柔化高斯模糊半径。
    public static let blurRadius: CGFloat = 18
    /// 调色板缓存条目上限与字节预算。
    public static let cacheCount: Int = 80
    public static let cacheBytes: Int = 12 * 1_024 * 1_024

    /// 判定深浅界面的相对亮度阈值。
    public static let darkLuminanceThreshold: Double = 0.52
    /// 深浅模式背景底色的源色混合比例与提亮系数。
    public static let darkMix: Double = 0.38
    public static let darkLift: Double = 0.055
    public static let lightMix: Double = 0.30
    public static let lightLift: Double = 0.94
    /// 无封面时的深浅回退灰度值。
    public static let fallbackDark: Double = 0.16
    public static let fallbackLight: Double = 0.88
    /// Rec.709 感知亮度三通道权重。
    public static let luminanceRed: Double = 0.2126
    public static let luminanceGreen: Double = 0.7152
    public static let luminanceBlue: Double = 0.0722

    /// 详情页顶部模糊封面的叠底不透明度。
    public static let backdropOpacity: Double = 0.22
    /// 深浅模式背景上的三段文字可读性遮罩梯度。
    public static let darkWash: [Double] = [0.08, 0.24, 0.40]
    public static let lightWash: [Double] = [0.06, 0.16, 0.30]
}

/// 首页推荐流的分区间距、横向书架边距与媒体卡片尺寸。
public enum MusicFeedMetrics {
    /// 推荐流分区之间的纵向间距。
    public static let sectionSpacing: CGFloat = 32
    /// 推荐流顶部与底部的滚动留白。
    public static let feedTop: CGFloat = 8
    public static let feedBottom: CGFloat = 28
    /// 标题栏与横向滚动书架的左右边距。
    public static let gutter: CGFloat = 16
    /// 分区标题与下方书架的间距。
    public static let headerToShelf: CGFloat = 14
    /// 横向书架内相邻卡片的间距。
    public static let shelfSpacing: CGFloat = 14
    /// 歌单卡片固定宽度。
    public static let playlistCard: CGFloat = 166
    /// 单曲卡片固定宽度。
    public static let songCard: CGFloat = 154
    /// 媒体卡片默认封面边长。
    public static let cardArtwork: CGFloat = 160
    /// 卡片封面与下方标题区的间距。
    public static let cardTextGap: CGFloat = 8

    /// 自适应媒体卡片网格的边距、最小列宽与网格间距。
    public static let gridPadding: CGFloat = 16
    public static let gridMinimumItem: CGFloat = 145
    public static let gridSpacing: CGFloat = 16
}

/// 发现页分类芯片、顶部横幅与自适应歌单网格的布局参数。
public enum MusicExploreMetrics {
    /// 分类芯片栏与下方内容的间距。
    public static let sectionSpacing: CGFloat = 26
    /// 发现页左右边距与底部留白。
    public static let gutter: CGFloat = 16
    public static let bottom: CGFloat = 28
    /// 分类胶囊芯片间距与未选中底色不透明度。
    public static let chipGap: CGFloat = 8
    public static let chipIdleInk: Double = 0.14
    /// 发现页顶部横幅宽高比、圆角、暗角与文字内边距。
    public static let heroAspect: CGFloat = 1.55
    public static let heroRadius: CGFloat = 22
    public static let heroScrim: Double = 0.78
    public static let heroPadding: CGFloat = 20
    public static let heroTextGap: CGFloat = 6
    public static let heroBadgeInk: Double = 0.78
    public static let heroMetaInk: Double = 0.76
    public static let heroMetaGap: CGFloat = 8
    /// 自适应网格的最小最大列宽与行列间距。
    public static let columnMin: CGFloat = 148
    public static let columnMax: CGFloat = 220
    public static let columnSpacing: CGFloat = 16
    public static let rowSpacing: CGFloat = 22
    /// 网格标题与卡片区之间的间距。
    public static let headingGap: CGFloat = 16
    /// 网格卡片圆角与文字间距。
    public static let cardRadius: CGFloat = 12
    public static let cardTextGap: CGFloat = 8
    /// 卡片角标播放量胶囊的内边距与底色不透明度。
    public static let pillHorizontal: CGFloat = 7
    public static let pillVertical: CGFloat = 5
    public static let pillInk: Double = 0.48
    public static let pillMargin: CGFloat = 8
    /// 发现页网格卡片预请求封面缩略图的逻辑边长。
    public static let cardAsk: CGFloat = 168
}

/// 首页顶部快捷入口渐变磁贴的尺寸、圆角、水印与配色组。
public enum MusicQuickActionMetrics {
    /// 紧凑快捷磁贴的默认宽高。
    public static let compactWidth: CGFloat = 230
    public static let compactHeight: CGFloat = 132
    /// 标准磁贴相对容器宽度比例与最大宽度。
    public static let standardWidthRatio: CGFloat = 0.86
    public static let standardWidthMax: CGFloat = 340
    /// 快捷磁贴横向间距。
    public static let gap: CGFloat = 16
    /// 快捷磁贴圆角半径。
    public static let radius: CGFloat = 14
    /// 紧凑磁贴内边距。
    public static let padding: CGFloat = 14
    /// 图标与标题之间的最小间距。
    public static let glyphToTitle: CGFloat = 8
    /// 紧凑磁贴标题行间距。
    public static let textSpacing: CGFloat = 4
    /// 背景装饰水印字号与不透明度。
    public static let watermarkGlyph: CGFloat = 72
    public static let watermarkOpacity: Double = 0.24
    /// 叠层标题内边距、渐变框宽高比与文字间距。
    public static let overlayTitlePadding: CGFloat = 18
    public static let overlayAspectRatio: CGFloat = 1.48
    public static let copyToTile: CGFloat = 8
    /// 六组对角线主题渐变色对。
    public static let gradientPairs: [(from: Color, to: Color)] = [
        (.pink, .red),
        (.orange, .red),
        (.pink, .purple),
        (.indigo, .purple),
        (.cyan, .blue),
        (.mint, .teal)
    ]
}

/// 底部迷你播放条的封面、按钮、内边距与滑动切歌阈值。
public enum MusicMiniPlayerMetrics {
    /// 常规与内联收起态的封面尺寸及圆角。
    public static let art: CGFloat = 40
    public static let artInline: CGFloat = 30
    public static let artRadius: CGFloat = 6
    /// 控件横向间距与双行标题间距。
    public static let spacing: CGFloat = 10
    public static let spacingInline: CGFloat = 8
    public static let textSpacing: CGFloat = 1
    /// 播放条圆形按钮命中尺寸。
    public static let button: CGFloat = 36
    /// 常规与内联态的水平及垂直内边距。
    public static let horizontalPadding: CGFloat = 12
    public static let verticalPadding: CGFloat = 6
    public static let horizontalPaddingInline: CGFloat = 8
    public static let verticalPaddingInline: CGFloat = 3
    /// 播放条控制图标字重。
    public static let glyph = Font.title3.weight(.semibold)
    /// 迷你播放条总高度（封面加双侧垂直内边距）。
    public static var height: CGFloat { art + 2 * verticalPadding }
    /// 横向滑动切歌最小触发位移。
    public static let swipeDistance: CGFloat = 28
}

/// 歌单列表、歌单详情英雄区、新建弹窗与曲目行的几何参数。
public enum MusicPlaylistMetrics {
    /// 歌单列表行间距与封面尺寸圆角。
    public static let rowSpacing: CGFloat = 12
    public static let rowArt: CGFloat = 54
    public static let rowArtRadius: CGFloat = 7
    /// 歌单名称与曲目数行间距。
    public static let rowTextGap: CGFloat = 4

    /// 歌单详情英雄区封面圆角、阴影与各级标题垂直间距。
    public static let heroArtRadius: CGFloat = 12
    /// 英雄封面相对容器宽度比例。
    public static let heroWidthFactor: CGFloat = 0.68
    public static let heroShadowOpacity: Double = 0.18
    public static let heroShadowRadius: CGFloat = 18
    public static let heroShadowY: CGFloat = 10
    public static let heroTop: CGFloat = 26
    public static let heroArtToTitle: CGFloat = 24
    public static let heroTitleToSubtitle: CGFloat = 8
    public static let heroSubtitleToCount: CGFloat = 7
    public static let heroToActions: CGFloat = 17
    public static let heroBottom: CGFloat = 22
    public static let heroSidePadding: CGFloat = 24

    /// 歌单详情底部留白（含底部悬浮播放栏避让高度）。
    public static let detailBottom: CGFloat = 32 + 88

    /// 英雄区操作按钮组间距与图标框尺寸。
    public static let actionGap: CGFloat = 14
    public static let actionGlyph: CGFloat = 30

    /// 新建歌单弹窗输入框宽度。
    public static let creationFieldWidth: CGFloat = 420

    /// 添加到歌单弹窗的行封面尺寸、圆角与间距。
    public static let addArt: CGFloat = 52
    public static let addArtRadius: CGFloat = 7
    public static let addRowSpacing: CGFloat = 12
    public static let addTextGap: CGFloat = 3

    /// 歌单曲目行的序号列宽、封面尺寸与内外边距。
    public static let trackRowGap: CGFloat = 12
    public static let trackIndexWidth: CGFloat = 40
    public static let trackIndexCircle: CGFloat = 32
    public static let trackArt: CGFloat = 48
    public static let trackArtRadius: CGFloat = 6
    public static let trackRowLeading: CGFloat = 20
    public static let trackRowTrailing: CGFloat = 8
    public static let trackRowVertical: CGFloat = 11
    public static let trackRowVerticalWithArt: CGFloat = 8
    public static let trackTextGap: CGFloat = 3

    /// 详情无封面曲目行的外间距、内间距与状态圆环参数。
    public static let listRowOuterGap: CGFloat = 4
    /// 列表行按钮内部横向间距。
    public static let listRowGap: CGFloat = 12
    public static let listRowTextGap: CGFloat = 3
    /// 当前播放曲目的序号列圆环尺寸与描边参数。
    public static let listIndexColumn: CGFloat = 40
    public static let listMarkCircle: CGFloat = 32
    public static let listMarkStroke: CGFloat = 1.5
    public static let listMarkInk: Double = 0.60
    /// 行尾更多菜单按钮的命中区域尺寸。
    public static let listMenuWidth: CGFloat = 42
    public static let listMenuHeight: CGFloat = 44
    /// 列表行分割线的左右缩进与墨色不透明度。
    public static let listDividerInset: CGFloat = 66
    public static let listDividerTrailing: CGFloat = 20
    public static let listDividerInk: Double = 0.12
    /// 定位闪烁高亮与当前播放态的行底色不透明度。
    public static let listRowHighlight: Double = 0.16
    public static let listRowCurrent: Double = 0.10
}

/// 搜索发现页分类磁贴与搜索结果曲目、歌手、歌单行的尺寸参数。
public enum MusicSearchMetrics {
    /// 搜索发现页分区间距与垂直内边距。
    public static let sectionSpacing: CGFloat = 28
    public static let verticalPadding: CGFloat = 8
    /// 分区标题与下方内容的间距。
    public static let headingToContent: CGFloat = 14
    /// 横向书架卡片宽度、间距与边缘留白。
    public static let shelfCard: CGFloat = 172
    public static let shelfGap: CGFloat = 14
    public static let shelfMargin: CGFloat = 16
    /// 双列分类网格的列数与间距。
    public static let gridColumns: Int = 2
    public static let gridSpacing: CGFloat = 12
    /// 分类磁贴宽高比、圆角、内边距与旋转水印参数。
    public static let tileAspect: CGFloat = 1.55
    public static let tileRadius: CGFloat = 14
    public static let tilePadding: CGFloat = 14
    public static let tileGlyph: CGFloat = 60
    public static let tileGlyphInk: Double = 0.22
    public static let tileGlyphRotation: Double = -8
    public static let tileLabelMinScale: CGFloat = 0.75
    /// 搜索结果单曲行的封面尺寸、圆角与间距。
    public static let songArt: CGFloat = 44
    public static let songArtRadius: CGFloat = 6
    public static let songGap: CGFloat = 12
    public static let songTextGap: CGFloat = 3
    public static let songTrailingGap: CGFloat = 8
    /// 搜索结果歌手与歌单行的封面尺寸、圆角与间距。
    public static let mediaArt: CGFloat = 54
    public static let mediaArtRadius: CGFloat = 7
    public static let mediaGap: CGFloat = 12
    public static let mediaTextGap: CGFloat = 4
    /// 滑动收藏操作的强调色。
    public static let favoriteInk: Color = .pink
}

/// 播放页待播队列的模式切换胶囊与队列行几何参数。
public enum MusicQueueMetrics {
    /// 待播队列分区标题字体。
    public static let headingFont = Font.title2.bold()
    /// 播放模式切换胶囊高度与圆角。
    public static let pillHeight: CGFloat = 44
    public static let pillRadius: CGFloat = 22
    /// 队列曲目行封面尺寸与圆角。
    public static let rowArt: CGFloat = 48
    public static let rowArtRadius: CGFloat = 6

    /// 模式胶囊行间距、行高与垂直内边距。
    public static let pillGap: CGFloat = 14
    public static let pillRowHeight: CGFloat = 60
    public static let pillRowPadding: CGFloat = 8
    /// 模式胶囊图标字重与选中未选中态透明度。
    public static let pillGlyph = Font.title3.weight(.semibold)
    public static let pillIdleFill: Double = 0.12
    public static let pillIdleInk: Double = 0.86
    public static let pillOnFill: Double = 0.7
    public static let pillOnInk: Double = 0.62
    /// 播放模式切换平滑过渡曲线。
    public static let pillToggle = Animation.smooth(duration: 0.34)

    /// 队列标题上下留白。
    public static let headingTop: CGFloat = 14
    public static let headingBottom: CGFloat = 10

    /// 队列行横向间距、行间距、副标题透明度与内缩。
    public static let rowGap: CGFloat = 12
    public static let rowTextGap: CGFloat = 2
    public static let rowArtistOpacity: Double = 0.58
    public static let rowInset: CGFloat = 4
    /// 拖拽重排曲目落位动画。
    public static let reorder = Animation.smooth(duration: 0.28)

    /// 吸顶队列头部预留附加高度。
    public static let headerReserveExtra: CGFloat = 60
    /// 空队列占位垂直内边距。
    public static let emptyRowInset: CGFloat = 24
}

/// 设置页分组卡片、列表行、应用徽标与账号卡片的几何参数。
public enum MusicSettingsMetrics {
    /// 设置页分组间距、左右边距与上下留白。
    public static let sectionSpacing: CGFloat = 32
    public static let sidePadding: CGFloat = 16
    public static let contentTop: CGFloat = 14
    public static let contentBottom: CGFloat = 88
    /// 分组标题与下方卡片的间距。
    public static let headerToCard: CGFloat = 10
    /// 分组标题水平内边距。
    public static let headerPadding: CGFloat = 14
    /// 设置行分割线左侧缩进。
    public static let dividerLeading: CGFloat = 58
    /// 设置分组卡片连续圆角半径。
    public static let cardRadius: CGFloat = 26
    /// 设置行图标列宽度与文字间距。
    public static let rowIconGap: CGFloat = 14
    public static let rowIconWidth: CGFloat = 30
    /// 设置行主副标题垂直间距。
    public static let rowTextGap: CGFloat = 3
    /// 设置行水平垂直内边距与最小高度。
    public static let rowPaddingH: CGFloat = 18
    public static let rowPaddingV: CGFloat = 13
    public static let rowMinHeight: CGFloat = 68
    /// 右侧跳转箭头字重。
    public static let chevronFont = Font.caption.weight(.semibold)

    /// 顶栏应用图标尺寸、圆角与标题间距。
    public static let logoSide: CGFloat = 28
    public static let logoRadius: CGFloat = 7
    public static let logoGap: CGFloat = 8

    /// 账号信息卡片的头像尺寸、圆角、内边距与最小高度。
    public static let accountGap: CGFloat = 16
    public static let accountAvatar: CGFloat = 60
    public static let accountTextGap: CGFloat = 5
    public static let accountPaddingH: CGFloat = 18
    public static let accountPaddingV: CGFloat = 16
    public static let accountMinHeight: CGFloat = 100
    public static let accountRadius: CGFloat = 28

    /// 退出登录独立卡片的垂直内边距与最小高度。
    public static let logoutPaddingV: CGFloat = 14
    public static let logoutMinHeight: CGFloat = 60
}

/// 正在播放全屏页的封面缩放、阴影、进度条、传输控制与顶栏头部布局参数。
public enum MusicNowPlayingMetrics {
    /// 全屏播放页水平内边距。
    public static let horizontal: CGFloat = 32

    /// 顶部下拉抓手胶囊的尺寸、透明度与容器高度。
    public static let gripWidth: CGFloat = 60
    public static let gripHeight: CGFloat = 5
    public static let gripOpacity: Double = 0.52
    public static let gripTop: CGFloat = 8
    public static let gripBox: CGFloat = 34

    /// 播放与暂停态的封面圆角、最小边长与缩放比。
    public static let artworkRadius: CGFloat = 12
    public static let artworkMin: CGFloat = 170
    public static let artworkSideLeeway: CGFloat = 16
    public static let artworkReserve: CGFloat = 92
    public static let pausedArtworkScale: CGFloat = 0.74
    /// 播放态与暂停态封面的投影透明度、模糊半径与纵向偏移。
    public static let playingShadowOpacity: Double = 0.34
    public static let playingShadowRadius: CGFloat = 26
    public static let playingShadowY: CGFloat = 15
    public static let pausedShadowOpacity: Double = 0.18
    public static let pausedShadowRadius: CGFloat = 14
    public static let pausedShadowY: CGFloat = 8

    /// 底部控制区工具条与核心控制区的高度。
    public static let utilityHeight: CGFloat = 62
    public static let coreHeight: CGFloat = 279
    public static var overlayHeight: CGFloat { utilityHeight + coreHeight }
    /// 核心控制区四层控件之间的纵向间距。
    public static let progressToTransport: CGFloat = 19
    public static let transportToVolume: CGFloat = 31
    public static let volumeToSelector: CGFloat = 3

    /// 播放进度条区域高度。
    public static let progressHeight: CGFloat = 52
    /// 音质徽标胶囊的内边距、圆角、底色与图标字号。
    public static let chipPaddingH: CGFloat = 9
    public static let chipPaddingV: CGFloat = 4
    public static let chipRadius: CGFloat = 7
    public static let chipFill: Double = 0.12
    public static let chipGlyph: CGFloat = 9

    /// 上一首、播放暂停、下一首按钮的圆框尺寸、行高与图标字号。
    public static let transportCircle: CGFloat = 64
    public static let transportRowHeight: CGFloat = 82
    public static let transportSkipGlyph: CGFloat = 34
    public static let transportPlayGlyph: CGFloat = 48

    /// 音量滑块行高、滑轨高度、扬声器图标间距与不透明度。
    public static let volumeHeight: CGFloat = 42
    public static let volumeSliderHeight: CGFloat = 32
    public static let volumeGlyphGap: CGFloat = 10
    public static let volumeOpacity: Double = 0.62

    /// 底部页面切换栏行高、按钮尺寸、选中圆盘透明度与角标尺寸。
    public static let selectorHeight: CGFloat = 50
    public static let selectorButton: CGFloat = 44
    public static let selectorOpacity: Double = 0.72
    public static let selectorDiscFill: Double = 0.68
    public static let selectorDiscInk: Double = 0.68
    public static let badgeSize: CGFloat = 15
    public static let badgeGlyph: CGFloat = 7
    public static let badgeOffset: CGSize = CGSize(width: 3, height: 1)

    /// 曲目标题与歌手副标题的行距及透明度。
    public static let titleSpacing: CGFloat = 2
    public static let artistOpacity: Double = 0.64

    /// 歌词与队列页顶部吸顶歌曲头部的高度、圆角、入场位移与间距。
    public static let songHeaderHeight: CGFloat = 72
    public static let songHeaderArtRadius: CGFloat = 12
    public static let songHeaderTravel: CGFloat = 40
    /// 吸顶歌曲头部封面与标题间距。
    public static let songHeaderGap: CGFloat = 12

    /// 静态回退背景封面的放大倍率与高斯模糊半径。
    public static let backdropScale: CGFloat = 1.35
    public static let backdropBlur: CGFloat = 90
    /// 背景暗化薄纱与纵向可读性遮罩梯度。
    public static let veilOpacity: Double = 0.10
    public static let legibilityStops: [Double] = [0.04, 0.12, 0.48]
    /// 切歌时背景封面的交叉淡入曲线。
    public static let washCrossFade = Animation.timingCurve(0, 0, 0.3, 1, duration: 0.8)

    /// 封面上下留白高度。
    public static let artworkTopSpacer: CGFloat = 8
    public static let artworkBottomSpacer: CGFloat = 22

    /// 标题栏内部按钮与徽标的横向间距。
    public static let titleGap: CGFloat = 14
    public static let badgeGap: CGFloat = 8

    /// 歌曲操作圆钮尺寸、间距与圆盘底色不透明度。
    public static let actionDisc: CGFloat = 40
    public static let actionDiscGap: CGFloat = 10
    public static let menuDiscFill: Double = 0.15
    /// 收藏星标圆盘底色不透明度。
    public static let starDiscFill: Double = 0.13

    /// 歌词页顶栏封面尺寸、圆角、标题间距与底部内缩。
    public static let lyricsHeaderSide: CGFloat = 72
    public static let lyricsHeaderRadius: CGFloat = 12
    public static let lyricsHeaderGap: CGFloat = 12
    /// 歌词页头部与歌词列间距及底部留白。
    public static let lyricsColumnGap: CGFloat = 16
    public static let lyricsBottomInset: CGFloat = 12

    /// 进度条时间戳行间距与文字透明度。
    public static let progressLabelGap: CGFloat = 2
    public static let progressLabelOpacity: Double = 0.5

    /// 音量滑块两端扬声器图标字体。
    public static let volumeGlyphLow = Font.caption2
    public static let volumeGlyphHigh = Font.caption

    /// 生成指定字号的中等字重传输控制图标字体。
    public static func transportGlyph(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium)
    }
}

/// 播放页切页弹簧、分层显隐错峰、按钮按压反馈与封面呼吸节拍动画令牌。
public enum MusicMotion {
    /// 过阻尼切页弹簧（1/350/40）的稳定收敛时长。
    public static let pageSpringSettling: TimeInterval = 0.5845

    /// 页面空间切换的过阻尼物理弹簧曲线。
    public static let pageSpring = Animation.interpolatingSpring(mass: 1, stiffness: 350, damping: 40,
                                                                initialVelocity: 0)
    /// 页面交叉淡入淡出的三次贝塞尔曲线。
    public static func fade(_ duration: TimeInterval, _ delay: TimeInterval = 0) -> Animation {
        var animation = Animation.timingCurve(0.42, 0, 0.58, 1, duration: duration)
        if delay > 0 { animation = animation.delay(delay) }
        return animation
    }

    /// 页面选择、歌词队列互切与出入场平滑动画。
    public static let pageSelection = Animation.smooth(duration: 0.30)
    public static let pageDirectAlternate = Animation.smooth(duration: 0.44)
    public static let pageOutgoing = Animation.smooth(duration: 0.24)
    public static let pageIncoming = Animation.smooth(duration: 0.22).delay(0.07)
    /// 封面页切换时的纵向退场位移。
    public static let artworkTravel: CGFloat = -300
    /// 顶部歌曲栏入场、驻留元素延迟入场与播放暂停封面缩放动画。
    public static let songHeaderIncoming = Animation.smooth(duration: 0.40).delay(0.08)
    public static let delayedResidentEntrance = Animation.smooth(duration: 0.34).delay(0.11)
    public static let artworkResize = Animation.smooth(duration: 0.48)
    /// 播放状态变化时的封面阴影过渡动画。
    public static let artworkShadow = Animation.easeInOut(duration: 0.3)

    /// 页面退居背景层时的缩放系数。
    public static let alternateContentScale: CGFloat = 0.92
    public static let presentationScale: CGFloat = 0.90
    /// 转场协调器等待各模式动画收敛的时长阈值。
    public static let settleStandard: TimeInterval = 0.50
    public static let settleDirectAlternate: TimeInterval = 0.46
    public static let settleHiddenQueue: TimeInterval = 0.42

    /// 核心控制区与工具栏显隐动画、位移及缩放参数。
    public static let coreShow = Animation.smooth(duration: 0.34)
    public static let coreHide = Animation.smooth(duration: 0.34)
    public static let utilityShow = Animation.smooth(duration: 0.24)
    public static let utilityHide = Animation.smooth(duration: 0.24).delay(0.10)
    public static let utilityHiddenOffset: CGFloat = 64
    public static let utilityHiddenScale: CGFloat = 0.82

    /// 核心控制区四层控件隐藏位移与正反错峰延迟数组。
    public static let progressHiddenOffset: CGFloat = 180
    public static let transportHiddenOffset: CGFloat = 165
    public static let volumeHiddenOffset: CGFloat = 148
    public static let selectorHiddenOffset: CGFloat = 128
    public static let layerShowDelays: [TimeInterval] = [0.025, 0.05, 0.075, 0.10]
    public static let layerHideDelays: [TimeInterval] = [0.075, 0.05, 0.025, 0.0]

    /// 传输控制按钮按压缩放、高亮圆盘扩散与松手恢复曲线。
    public static let pressedIconScale: CGFloat = 0.8
    public static let pressedHighlightScale: CGFloat = 0.86
    public static let highlightOpacity: Double = 0.1
    public static let press = Animation.easeInOut(duration: 0.16)
    public static let release = Animation.easeInOut(duration: 0.4)
    public static let highlightExpansion = Animation.easeOut(duration: 0.18)

    /// 播放与暂停符号切换的瞬时弹性曲线。
    public static let symbolSwap = Animation.snappy(duration: 0.2, extraBounce: 0)

    /// 开始播放瞬间封面的起跳放大、保持与弹性回落参数。
    public static let bounceScale: CGFloat = 1.055
    public static let bounceRise = Animation.easeOut(duration: 0.17)
    public static let bounceHold: TimeInterval = 0.17
    public static let bounceSettle = Animation.spring(duration: 0.42, bounce: 0.24)

    /// 无交互操作后控制栏自动隐藏的等待时长。
    public static let autoHide: TimeInterval = 5.0

    /// 液态玻璃按钮、芯片与抬升卡片的交互弹簧别名。
    public static let liquidGlassPress = QipaoGlassMotion.pressSpring
    public static let liquidGlassHover = QipaoGlassMotion.hoverSpring
    public static let cardHoverSpring = QipaoGlassMotion.cardLiftSpring
}

/// 推入式音乐详情页的调色板延迟、淡入、列表加载与选中过渡动画。
public enum MusicScreenMotion {
    /// 路由转场结束后延迟切换背景调色板的等待时长。
    public static let settle: Duration = .milliseconds(350)
    /// 背景调色板与模糊底图切换的淡入曲线。
    public static let paletteFade = Animation.easeOut(duration: 0.18)
    /// 列表加载或错误占位切换的交叉淡入曲线。
    public static let contentSwap = Animation.easeInOut(duration: 0.2)
    /// 曲目行选中态切换动画。
    public static let rowToggle = Animation.easeInOut(duration: 0.15)
}

/// 存储空间管理页面的图标框、行间距与容量条间距参数。
public enum MusicStorageMetrics {
    /// 存储条目图标框边长、文字间距与垂直内边距。
    public static let glyphBox: CGFloat = 34
    public static let rowGap: CGFloat = 12
    public static let textGap: CGFloat = 2
    public static let rowVertical: CGFloat = 6
    /// 已管理空间概览块与设备容量条之间的间距。
    public static let overviewGap: CGFloat = 14
    /// 操作行标题与右侧字节数之间的最小间距。
    public static let valueFloor: CGFloat = 8
}

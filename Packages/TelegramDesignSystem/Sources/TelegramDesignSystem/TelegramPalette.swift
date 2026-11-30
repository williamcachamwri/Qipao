import SwiftUI

/// 日间与夜间主题色板令牌，供列表、导航栏、搜索框与未读角标复用。
public struct TelegramPalette: Sendable {
    public let accent: Color
    public let chatListBackground: Color
    public let chatListSeparator: Color
    public let chatListItemHighlighted: Color
    public let chatListItemSelected: Color
    public let chatListPinnedItemBackground: Color
    public let chatListTitle: Color
    public let chatListDateText: Color
    public let chatListMessageText: Color
    public let chatListDraftText: Color
    public let navPrimaryText: Color
    public let navSecondaryText: Color
    public let navControl: Color
    public let navSeparator: Color
    public let navBadge: Color
    public let tabBarSeparator: Color
    public let tabBarIcon: Color
    public let searchInputFill: Color
    public let searchPlaceholder: Color
    /// 搜索框清除按钮墨色。
    public let searchClearButton: Color
    /// 导航栏不透明底色。
    public let navOpaqueBackground: Color
    /// 音频列表行的播放态与空闲态控制色。
    public let mediaActiveControl: Color
    public let mediaInactiveControl: Color
    /// 音频控制圆钮内部的符号前景色。
    public let mediaControlGlyph: Color
    /// 顶栏与标签栏的毛玻璃叠底色。
    public let barBlurredBackground: Color
    /// 标签栏选中态图标颜色。
    public let tabBarSelectedIcon: Color
    /// 标签栏文字颜色。
    public let tabBarText: Color
    /// 推入式二级页面的背景底色。
    public let listModalBackground: Color
    /// 列表主标题与副标题文字色。
    public let listPrimaryText: Color
    public let listSecondaryText: Color
    /// 列表破坏性操作警示色。
    public let listDestructive: Color
    /// 分段选择器的轨道底色、选中滑块色与分割线色。
    public let segmentedFill: Color
    public let segmentedSelected: Color
    public let segmentedDivider: Color
    /// 活跃状态胶囊徽标的底色与文字色。
    public let unreadBadgeFill: Color
    public let unreadBadgeText: Color
    /// 静默状态胶囊徽标的底色与文字色。
    public let unreadBadgeInactiveFill: Color
    public let unreadBadgeInactiveText: Color
    /// 无原生液态玻璃环境时的胶囊回退底色。
    public let glassFallback: Color
    /// 搜索命中高亮与选中芯片的强调蓝色。
    public let highlight: Color

    public init(
        accent: Color,
        chatListBackground: Color,
        chatListSeparator: Color,
        chatListItemHighlighted: Color,
        chatListItemSelected: Color,
        chatListPinnedItemBackground: Color,
        chatListTitle: Color,
        chatListDateText: Color,
        chatListMessageText: Color,
        chatListDraftText: Color,
        navPrimaryText: Color,
        navSecondaryText: Color,
        navControl: Color,
        navSeparator: Color,
        navBadge: Color,
        tabBarSeparator: Color,
        tabBarIcon: Color,
        searchInputFill: Color,
        searchPlaceholder: Color,
        searchClearButton: Color,
        navOpaqueBackground: Color,
        mediaActiveControl: Color,
        mediaInactiveControl: Color,
        mediaControlGlyph: Color,
        barBlurredBackground: Color,
        tabBarSelectedIcon: Color,
        tabBarText: Color,
        listModalBackground: Color,
        listPrimaryText: Color,
        listSecondaryText: Color,
        listDestructive: Color,
        segmentedFill: Color,
        segmentedSelected: Color,
        segmentedDivider: Color,
        unreadBadgeFill: Color,
        unreadBadgeText: Color,
        unreadBadgeInactiveFill: Color,
        unreadBadgeInactiveText: Color,
        glassFallback: Color,
        highlight: Color
    ) {
        self.accent = accent
        self.chatListBackground = chatListBackground
        self.chatListSeparator = chatListSeparator
        self.chatListItemHighlighted = chatListItemHighlighted
        self.chatListItemSelected = chatListItemSelected
        self.chatListPinnedItemBackground = chatListPinnedItemBackground
        self.chatListTitle = chatListTitle
        self.chatListDateText = chatListDateText
        self.chatListMessageText = chatListMessageText
        self.chatListDraftText = chatListDraftText
        self.navPrimaryText = navPrimaryText
        self.navSecondaryText = navSecondaryText
        self.navControl = navControl
        self.navSeparator = navSeparator
        self.navBadge = navBadge
        self.tabBarSeparator = tabBarSeparator
        self.tabBarIcon = tabBarIcon
        self.searchInputFill = searchInputFill
        self.searchPlaceholder = searchPlaceholder
        self.searchClearButton = searchClearButton
        self.navOpaqueBackground = navOpaqueBackground
        self.mediaActiveControl = mediaActiveControl
        self.mediaInactiveControl = mediaInactiveControl
        self.mediaControlGlyph = mediaControlGlyph
        self.barBlurredBackground = barBlurredBackground
        self.tabBarSelectedIcon = tabBarSelectedIcon
        self.tabBarText = tabBarText
        self.listModalBackground = listModalBackground
        self.listPrimaryText = listPrimaryText
        self.listSecondaryText = listSecondaryText
        self.listDestructive = listDestructive
        self.segmentedFill = segmentedFill
        self.segmentedSelected = segmentedSelected
        self.segmentedDivider = segmentedDivider
        self.unreadBadgeFill = unreadBadgeFill
        self.unreadBadgeText = unreadBadgeText
        self.unreadBadgeInactiveFill = unreadBadgeInactiveFill
        self.unreadBadgeInactiveText = unreadBadgeInactiveText
        self.glassFallback = glassFallback
        self.highlight = highlight
    }

    /// 浅色日间主题色板。
    public static let day = TelegramPalette(
        accent: Color(rgb: 0x0088ff),
        chatListBackground: Color(rgb: 0xffffff),
        chatListSeparator: Color(rgb: 0xc8c7cc),
        chatListItemHighlighted: Color(rgb: 0xe5e5ea),
        chatListItemSelected: Color(rgb: 0xe9f0fa),
        chatListPinnedItemBackground: Color(rgb: 0xf7f7f7),
        chatListTitle: Color(rgb: 0x000000),
        chatListDateText: Color(rgb: 0x8e8e93),
        chatListMessageText: Color(rgb: 0x8e8e93),
        chatListDraftText: Color(rgb: 0xdd4b39),
        navPrimaryText: Color(rgb: 0x000000),
        navSecondaryText: Color(rgb: 0x787878),
        navControl: Color(rgb: 0x7e8791),
        navSeparator: Color(rgb: 0xc8c7cc),
        navBadge: Color(rgb: 0xff3b30),
        tabBarSeparator: Color(rgb: 0xb2b2b2),
        tabBarIcon: Color(rgb: 0x959595),
        searchInputFill: Color(rgb: 0x000000, alpha: 0.06),
        searchPlaceholder: Color(rgb: 0x8e8e93),
        searchClearButton: Color(rgb: 0x7b7b81),
        navOpaqueBackground: Color(rgb: 0xf8f8f8),
        mediaActiveControl: Color(rgb: 0x0088ff),
        mediaInactiveControl: Color(rgb: 0xcacaca),
        mediaControlGlyph: Color(rgb: 0xffffff),
        barBlurredBackground: Color(rgb: 0xf2f2f2, alpha: 0.9),
        tabBarSelectedIcon: Color(rgb: 0x0088ff),
        tabBarText: Color(rgb: 0x000000, alpha: 0.8),
        listModalBackground: Color(rgb: 0xffffff),
        listPrimaryText: Color(rgb: 0x000000),
        listSecondaryText: Color(rgb: 0x8e8e93),
        listDestructive: Color(rgb: 0xff3b30),
        segmentedFill: Color(rgb: 0x000000, alpha: 0.06),
        segmentedSelected: Color(rgb: 0xf7f7f7),
        segmentedDivider: Color(rgb: 0xd6d6dc),
        unreadBadgeFill: Color(rgb: 0x0088ff),
        unreadBadgeText: Color(rgb: 0xffffff),
        unreadBadgeInactiveFill: Color(rgb: 0xb6b6bb),
        unreadBadgeInactiveText: Color(rgb: 0xffffff),
        glassFallback: Color(rgb: 0xf2f2f2, alpha: 0.9),
        highlight: Color(rgb: 0x0088ff)
    )

    /// 深色夜间主题色板（纯白主强调色搭配高亮蓝）。
    public static let dark = TelegramPalette(
        accent: Color(rgb: 0xffffff),
        chatListBackground: Color(rgb: 0x000000),
        chatListSeparator: Color(rgb: 0x545458, alpha: 0.55),
        chatListItemHighlighted: Color(rgb: 0x121212),
        chatListItemSelected: Color(rgb: 0x191919),
        chatListPinnedItemBackground: Color(rgb: 0x1c1c1d),
        chatListTitle: Color(rgb: 0xffffff),
        chatListDateText: Color(rgb: 0x8d8e93),
        chatListMessageText: Color(rgb: 0x8d8e93),
        chatListDraftText: Color(rgb: 0xeb5545),
        navPrimaryText: Color(rgb: 0xffffff),
        navSecondaryText: Color(rgb: 0xffffff, alpha: 0.5),
        navControl: Color(rgb: 0x767676),
        navSeparator: Color(rgb: 0x545458, alpha: 0.55),
        navBadge: Color(rgb: 0xffffff),
        tabBarSeparator: Color(rgb: 0x545458, alpha: 0.55),
        tabBarIcon: Color(rgb: 0xffffff),
        searchInputFill: Color(rgb: 0xffffff, alpha: 0.1),
        searchPlaceholder: Color(rgb: 0x8f8f8f),
        searchClearButton: Color(rgb: 0x8f8f8f),
        navOpaqueBackground: Color(rgb: 0x1a1a1a),
        mediaActiveControl: Color(rgb: 0xffffff),
        mediaInactiveControl: Color(rgb: 0xffffff, alpha: 0.4),
        mediaControlGlyph: Color(rgb: 0x262628),
        barBlurredBackground: Color(rgb: 0x1d1d1d, alpha: 0.9),
        tabBarSelectedIcon: Color(rgb: 0xffffff),
        tabBarText: Color(rgb: 0xffffff),
        listModalBackground: Color(rgb: 0x1c1c1d),
        listPrimaryText: Color(rgb: 0xffffff),
        listSecondaryText: Color(rgb: 0x98989e),
        listDestructive: Color(rgb: 0xeb5545),
        segmentedFill: Color(rgb: 0xffffff, alpha: 0.11),
        segmentedSelected: Color(rgb: 0xffffff, alpha: 0.36),
        segmentedDivider: Color(rgb: 0x505155),
        unreadBadgeFill: Color(rgb: 0xffffff),
        unreadBadgeText: Color(rgb: 0x000000),
        unreadBadgeInactiveFill: Color(rgb: 0x666666),
        unreadBadgeInactiveText: Color(rgb: 0x000000),
        glassFallback: Color(rgb: 0x3e3e40),
        highlight: Color(rgb: 0x3e88f7)
    )
}

/// 将十六进制颜色字面量拆解为独立可测试的 sRGB 归一化通道分量。
public struct SRGBComponents: Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(rgb: UInt32, alpha: Double = 1.0) {
        self.red = Double((rgb >> 16) & 0xff) / 255.0
        self.green = Double((rgb >> 8) & 0xff) / 255.0
        self.blue = Double(rgb & 0xff) / 255.0
        self.alpha = alpha
    }
}

extension Color {
    /// 在标准 sRGB 色彩空间下用十六进制整数构造颜色，避免默认色域偏移。
    public init(rgb: UInt32, alpha: Double = 1.0) {
        let c = SRGBComponents(rgb: rgb, alpha: alpha)
        self.init(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }
}

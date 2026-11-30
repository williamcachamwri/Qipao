import SwiftUI

/// 根据屏幕倍率计算一物理像素宽度的极细分割线高度。
public enum TelegramGeometry {
    public static func hairline(displayScale: CGFloat) -> CGFloat { 1.0 / max(1.0, displayScale) }
}

/// 曲库列表行、封面槽位、状态胶囊与搜索栏的几何尺寸令牌。
public enum TelegramLibraryMetrics {
    /// 列表排版基准字号。
    public static let base: CGFloat = 17

    /// 按基准字号比例向下取整计算派生尺寸。
    public static func scaled(_ ratio: CGFloat) -> CGFloat { floor(base * ratio / 17.0) }

    /// 标题行框高度。
    public static let lineHeight: CGFloat = scaled(20)
    /// 曲库列表标准行高。
    public static let rowHeight: CGFloat = 4.0 * lineHeight - 8.0

    /// 列表行封面边长上限。
    public static let artSide: CGFloat = min(60, scaled(60))
    /// 封面在列表行内垂直居中的顶部偏移。
    public static let artTop: CGFloat = floor((rowHeight - artSide) / 2)
    /// 封面暗角薄纱不透明度。
    public static let artScrim: Double = 0.3 / 4.0
    /// 封面占位图标尺寸。
    public static let artGlyph: CGFloat = floor(artSide / 3.0)

    /// 封面列左侧外边距。
    public static let leading: CGFloat = 16
    /// 文本列起始横坐标与图文间距。
    public static let textColumnLeft: CGFloat = 24 + artSide + 2
    public static let artToText: CGFloat = textColumnLeft - leading - artSide
    /// 右侧时间戳与分割线外边距。
    public static let trailing: CGFloat = 16
    /// 副标题与右侧时间戳之间的最小安全间距。
    public static let minGapToTimestamp: CGFloat = 18

    /// 内容矩形顶部偏移。
    public static let contentTop: CGFloat = scaled(8)
    /// 标题距离行顶部的偏移。
    public static let titleTop: CGFloat = contentTop
    /// 标题与下方预览行之间的紧凑负间距。
    public static let titleToPreview: CGFloat = -2
    /// 右侧日期与时长标签的顶部偏移。
    public static let dateTop: CGFloat = contentTop + 2

    /// 下载状态角标槽位边长。
    public static let stateSide: CGFloat = scaled(20)
    /// 下载状态角标贴合内容区底部的纵向坐标。
    public static let stateTop: CGFloat = contentTop + (rowHeight - 21.0) - stateSide - 4.0 * base / 17.0
    /// 状态胶囊内部图标字号。
    public static let stateGlyph: CGFloat = scaled(12)

    /// 收藏心形标记字号。
    public static let favoriteMark: CGFloat = 12

    public static let navigationBarHeight: CGFloat = 44
    /// 顶部搜索输入框固定高度。
    public static let searchFieldHeight: CGFloat = 36
    /// 搜索输入框圆角半径。
    public static let searchCornerRadius: CGFloat = 21.0 / 2.0
    /// 搜索栏水平外边距。
    public static let searchPadding: CGFloat = 10
    /// 搜索框底部距分割线的间距。
    public static let searchBelow: CGFloat = 10
    /// 搜索放大镜缩进、图标边长与输入文本左缩进。
    public static let loupeInset: CGFloat = 5
    public static let loupeSide: CGFloat = 14
    public static let fieldTextInset: CGFloat = 24
    /// 搜索框清除按钮列宽度。
    public static let clearWidth: CGFloat = 27
    /// 清除按钮隐藏态的缩放比例。
    public static let clearHiddenScale: CGFloat = 0.2
}

/// 曲库列表标题、预览、等宽时长、导航栏与搜索框的字体令牌。
public enum TelegramLibraryTypography {
    /// 列表行主标题半粗体。
    public static let title = Font.system(size: TelegramLibraryMetrics.scaled(16), weight: .semibold)
    /// 列表行副标题常规体。
    public static let preview = Font.system(size: TelegramLibraryMetrics.scaled(15), weight: .regular)
    /// 时间戳常规体。
    public static let date = Font.system(size: TelegramLibraryMetrics.scaled(14), weight: .regular)
    /// 等宽数字时长字体。
    public static let duration = date.monospacedDigit()
    /// 导航栏主副标题字体。
    public static let barTitle = Font.system(size: 17, weight: .semibold)
    public static let barSubtitle = Font.system(size: 13, weight: .regular)
    /// 搜索输入框固定字号字体。
    public static let searchField = Font.system(size: 17, weight: .regular)
}

/// 无封面曲目按稳定数值标识确定性选取的七组纵向渐变配色。
public enum TelegramTrackGradient {
    /// 七组自底向顶的柔和双色渐变对。
    public static let pairs: [(bottom: Color, top: Color)] = [
        (Color(rgb: 0xff516a), Color(rgb: 0xff885e)),
        (Color(rgb: 0xffa85c), Color(rgb: 0xffcd6a)),
        (Color(rgb: 0x665fff), Color(rgb: 0x82b1ff)),
        (Color(rgb: 0x54cb68), Color(rgb: 0xa0de7e)),
        (Color(rgb: 0x4acccd), Color(rgb: 0x00fcfd)),
        (Color(rgb: 0x2a9ef1), Color(rgb: 0x72d5fd)),
        (Color(rgb: 0xd669ed), Color(rgb: 0xe0a2f3))
    ]

    private static let cachedGradients: [LinearGradient] = pairs.map { pair in
        LinearGradient(colors: [pair.bottom, pair.top], startPoint: .bottom, endPoint: .top)
    }

    /// 根据种子的绝对值对七取模计算稳定色组索引。
    public static func index(for seed: Int64) -> Int {
        // 避免最小有符号整数取绝对值溢出。
        let magnitude = seed == .min ? Int64.max : abs(seed)
        return Int(magnitude % Int64(pairs.count))
    }

    /// 返回对应种子的预缓存纵向线性渐变。
    public static func linear(_ seed: Int64) -> LinearGradient {
        cachedGradients[index(for: seed)]
    }
}

/// 封面缺失时的中性渐变占位方块与居中符号视图。
public struct MissingArtwork: View {
    public let side: CGFloat
    /// 区分单曲或歌单类型的占位系统符号名。
    public let glyph: String

    private static let tileGradient = LinearGradient(
        colors: [
            Color.missingArtworkFill.opacity(1.15),
            Color.missingArtworkFill.opacity(0.75)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public init(side: CGFloat, glyph: String = "music.note") {
        self.side = side
        self.glyph = glyph
    }

    public var body: some View {
        ZStack {
            Self.tileGradient
            Image(systemName: glyph)
                .font(.system(size: side * 0.40, weight: .medium))
                .foregroundStyle(Color.missingArtworkGlyph)
        }
    }
}

#if canImport(UIKit)
import UIKit
#endif

/// 跨平台封面占位底色与前景符号色。
private extension Color {
    static var missingArtworkFill: Color {
        #if canImport(UIKit)
        return Color(uiColor: .secondarySystemFill)
        #else
        return Color.gray.opacity(0.18)
        #endif
    }

    static var missingArtworkGlyph: Color {
        #if canImport(UIKit)
        return Color(uiColor: .tertiaryLabel)
        #else
        return Color.gray.opacity(0.4)
        #endif
    }
}

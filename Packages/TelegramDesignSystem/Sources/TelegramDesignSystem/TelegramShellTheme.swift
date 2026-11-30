import SwiftUI

/// 主壳层传输控制按钮框尺寸令牌。
public enum TelegramShellMetrics {
    /// 传输控制栏单个按钮的宽高边长。
    public static let transportButton: CGFloat = 64
}

/// 播放控制栏时间戳标签字体令牌。
public enum TelegramShellTypography {
    /// 播放进度两侧时间戳中等字重字体。
    public static let timestamp = Font.system(size: 12, weight: .medium)
}

/// 壳层状态角标、封面淡入与路由切换的动画令牌。
public enum TelegramShellMotion {
    /// 状态角标显现动画。
    public static let appear = Animation.easeInOut(duration: 0.15)
    /// 状态角标淡出动画。
    public static let disappear = Animation.easeInOut(duration: 0.15)
    /// 状态角标收起缩放动画。
    public static let collapse = Animation.easeInOut(duration: 0.12)
    /// 状态角标弹出超调动画。
    public static let pop = Animation.easeOut(duration: 0.2)
    /// 状态角标入场起始上移距离。
    public static let slideIn: CGFloat = 8
    /// 封面图像替换占位图的交叉淡入动画。
    public static let crossfade = Animation.easeInOut(duration: 0.15)
    /// 桌面壳层液态玻璃控件按压、悬停与路由切换弹簧。
    public static let springPress = QipaoGlassMotion.pressSpring
    public static let springHover = QipaoGlassMotion.hoverSpring
    public static let routeTransition = QipaoGlassMotion.morphSpring
}

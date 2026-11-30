import SwiftUI

/// 登录鉴权流程的日间与夜间列表色彩令牌。
public struct TelegramListPalette: Sendable {
    public let background: Color
    public let primaryText: Color
    public let secondaryText: Color
    public let disabledText: Color
    public let accent: Color
    public let destructive: Color
    public let placeholder: Color
    public let separator: Color
    public let checkFill: Color
    public let checkForeground: Color
    /// 禁用态勾选与圆角按钮混合底色。
    public let disabledCheckFill: Color
    /// 验证码校验通过瞬间的正向反馈绿色。
    public let constructive: Color

    public init(
        background: Color,
        primaryText: Color,
        secondaryText: Color,
        disabledText: Color,
        accent: Color,
        destructive: Color,
        placeholder: Color,
        separator: Color,
        checkFill: Color,
        checkForeground: Color,
        disabledCheckFill: Color,
        constructive: Color
    ) {
        self.background = background
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.disabledText = disabledText
        self.accent = accent
        self.destructive = destructive
        self.placeholder = placeholder
        self.separator = separator
        self.checkFill = checkFill
        self.checkForeground = checkForeground
        self.disabledCheckFill = disabledCheckFill
        self.constructive = constructive
    }

    public static let day = TelegramListPalette(
        background: Color(rgb: 0xffffff),
        primaryText: Color(rgb: 0x000000),
        secondaryText: Color(rgb: 0x8e8e93),
        disabledText: Color(rgb: 0x8e8e93),
        accent: Color(rgb: 0x0088ff),
        destructive: Color(rgb: 0xff3b30),
        placeholder: Color(rgb: 0xc8c8ce),
        separator: Color(rgb: 0xc8c7cc),
        checkFill: Color(rgb: 0x0088ff),
        checkForeground: Color(rgb: 0xffffff),
        disabledCheckFill: Color(rgb: 0xeeeeee),
        constructive: Color(rgb: 0x00c900)
    )

    /// 夜间鉴权色板（纯黑底色搭配自适应单色强调色）。
    public static let night = TelegramListPalette(
        background: Color(rgb: 0x000000),
        primaryText: Color(rgb: 0xffffff),
        secondaryText: Color(rgb: 0x98989e),
        disabledText: Color(rgb: 0x8d8e93),
        accent: MusicTint.accent,
        destructive: Color(rgb: 0xeb5545),
        placeholder: Color(rgb: 0x8f8f8f),
        separator: Color(rgb: 0x545458, alpha: 0.55),
        checkFill: MusicTint.accent,
        checkForeground: Color(rgb: 0xffffff),
        disabledCheckFill: Color(rgb: 0x151516),
        constructive: Color(rgb: 0x30d15b)
    )
}

/// 登录鉴权页面的标题、输入框、等宽验证码与按钮字体令牌。
public enum TelegramLoginTypography {
    public static let phoneTitleIdle = Font.system(size: 30, weight: .light)
    public static let phoneTitleActive = Font.system(size: 28, weight: .bold)
    public static let title = Font.system(size: 28, weight: .semibold)
    public static let subtitle = Font.system(size: 17, weight: .regular)
    /// 区号、手机号与密码输入框的标准字号。
    public static let field = Font.system(size: 20, weight: .regular)
    public static let link = Font.system(size: 17, weight: .regular)
    public static let footnote = Font.system(size: 13, weight: .regular)
    public static let digit = Font.system(size: 23, weight: .regular, design: .monospaced)
    public static let digitCompact = Font.system(size: 20, weight: .regular, design: .monospaced)
    public static let buttonTitle = Font.system(size: 15, weight: .bold, design: .rounded)
}

/// 登录鉴权页面的边距、徽章尺寸、输入框高度与验证码方格自适应宽度参数。
public enum TelegramLoginMetrics {
    public static let horizontalInset: CGFloat = 24
    public static let topInset: CGFloat = 18
    /// 顶部品牌徽章标准边长。
    public static let crestSide: CGFloat = 100
    /// 键盘弹出时顶部品牌徽章收起边长。
    public static let crestTuckedSide: CGFloat = 64
    /// 徽章、标题、副标题与输入区之间的垂直节奏间距。
    public static let crestToTitle: CGFloat = 32
    public static let titleToSubtitle: CGFloat = 18
    public static let subtitleToField: CGFloat = 30
    public static let fieldToResend: CGFloat = 50
    /// 主按钮距键盘顶部或底部安全区的间距。
    public static let buttonToBottom: CGFloat = 24
    public static let buttonHeight: CGFloat = 50
    public static let buttonCornerRadius: CGFloat = 25

    public static let countryRowHeight: CGFloat = 57
    public static let numberRowHeight: CGFloat = 58
    /// 区号列与手机号数字列的左对齐起始偏移。
    public static let dialCodeLeading: CGFloat = 18
    public static let numberLeading: CGFloat = 107
    /// 国家名称文本左缩进。
    public static let countryLeading: CGFloat = 40
    public static let countryChevronWidth: CGFloat = 10
    public static let plainFieldHeight: CGFloat = 44

    public static let codeBoxWidth: CGFloat = 43
    public static let codeBoxHeight: CGFloat = 51
    public static let codeBoxCompactWidth: CGFloat = 37
    public static let codeBoxCompactHeight: CGFloat = 44
    public static let codeBoxSpacing: CGFloat = 15
    public static let codeBoxCornerRadius: CGFloat = 15

    /// 根据验证码位数与可用宽度自动选择标准、紧凑或均分方格宽度以防溢出。
    public static func fitCodeBoxWidth(digits: Int, available: CGFloat) -> CGFloat {
        let count = CGFloat(max(digits, 1))
        let spacing = CGFloat(max(digits - 1, 0)) * codeBoxSpacing
        for width in [codeBoxWidth, codeBoxCompactWidth] where count * width + spacing <= available {
            return width
        }
        // 紧凑尺寸仍放不下时按可用宽度均分并保底最小宽度。
        return max(12, (available - spacing) / count)
    }

    /// 透明顶部导航栏高度。
    public static let navigationBarHeight: CGFloat = 44
    /// 导航栏左上角返回按钮命中边长。
    public static let backButtonSide: CGFloat = 44
}

/// 登录鉴权流程的切页过渡、错误抖动轨迹与数字弹入动画令牌。
public enum TelegramLoginMotion {
    /// 页面交接的三次贝塞尔过渡曲线。
    public static let spring = Animation.timingCurve(0.380, 0.700, 0.125, 1.000, duration: 0.3)

    /// 透明度与缩放过渡的标准缓入缓出曲线。
    public static func easeInOut(_ duration: Double) -> Animation {
        Animation.timingCurve(0.42, 0.0, 0.58, 1.0, duration: duration)
    }

    /// 临界阻尼弹出弹簧曲线。
    public static let presentation = Animation.spring(response: 0.2667, dampingFraction: 1.0)

    /// 退场标题块向上抛出的纵向位移。
    public static let ghostTextOffset: CGFloat = -140
    /// 退场输入块向上抛出的纵向位移。
    public static let ghostFieldOffset: CGFloat = -100
    /// 退场输入块缩小终态比例。
    public static let ghostFieldScale: CGFloat = 0.3
    /// 退场快照淡出与缩放动画。
    public static let ghostFade = easeInOut(0.2)
    public static let ghostScale = easeInOut(0.4)
    /// 入场页面淡入动画。
    public static let fadeIn = easeInOut(0.3)

    /// 入场品牌徽章起始缩放比例。
    public static let crestFrom: CGFloat = 0.3

    /// 登录完成退场放大系数。
    public static let leaveScale: CGFloat = 1.18

    /// 生成校验失败时的水平往复衰减抖动关键帧序列。
    public static func shakeOffsets(amplitude: CGFloat, count: Int, decay: Bool) -> [CGFloat] {
        var values: [CGFloat] = [0]
        for i in 0..<count {
            let sign: CGFloat = i % 2 == 0 ? 1.0 : -1.0
            let multiplier = decay ? 1.0 / CGFloat(i + 1) : 1.0
            values.append(amplitude * sign * multiplier)
        }
        values.append(0)
        return values
    }

    /// 验证码输入错误的衰减抖动序列与时长。
    public static let codeShake = shakeOffsets(amplitude: -30, count: 6, decay: true)
    public static let codeShakeDuration: Double = 0.5
    /// 密码或词组输入错误的等幅抖动序列与时长。
    public static let wordShake = shakeOffsets(amplitude: 3, count: 4, decay: false)
    public static let wordShakeDuration: Double = 0.3

    /// 验证码通过时的脉冲放大关键帧与时长。
    public static let successPulse: [CGFloat] = [1.0, 1.1, 1.0]
    public static let successPulseDuration: Double = 0.4

    /// 验证码被拒绝后保持红色警示的停留时长。
    public static let failedResetDelay: Double = 0.85
    /// 方格边框颜色线性过渡动画。
    public static let borderColour = Animation.linear(duration: 0.15)

    /// 根据屏幕宽度计算输入框下方错误提示行的纵向间距。
    public static func errorOffset(screenWidth: CGFloat) -> CGFloat {
        screenWidth > 320 ? 24 : 11
    }

    /// 单个数字填入方格时的上浮弹簧动画与位移比例。
    public static let digitEnter = Animation.spring(response: 0.4683, dampingFraction: 0.5218)
    public static let digitRiseFraction: CGFloat = 0.35
    /// 单个数字删除退场时的淡出下坠动画与位移比例。
    public static let digitLeave = easeInOut(0.2)
    public static let digitFallFraction: CGFloat = 0.5

    /// 在均匀分布的关键帧序列中按归一化进度线性插值采样抖动位移。
    public static func shakeOffset(at t: Double, offsets: [CGFloat]) -> CGFloat {
        guard offsets.count > 1 else { return 0 }
        let position = min(max(t, 0), 1) * Double(offsets.count - 1)
        let index = min(Int(position), offsets.count - 2)
        let fraction = CGFloat(position - Double(index))
        return offsets[index] + (offsets[index + 1] - offsets[index]) * fraction
    }
}

// 移动端歌词运动学配置令牌（桌面端使用独立副本）
#if os(iOS)
import Foundation

/// 定义同步歌词焦点定位、模糊过渡与音节抬升的运动学常量。
public struct AppleMusicLyricsMotionProfile: Equatable, Sendable {
    public let firstLineStartOffset: Double
    /// 同步模式下扣除字形上伸部前的有效视口高度焦点占比。
    public let selectedLineTopRelativePercent: Double
    /// 静态歌词模式的上下垂直内边距，不与同步模式叠加。
    public let staticTopContentInset: Double
    public let staticBottomContentInset: Double
    public let paragraphSpacing: Double
    public let lineSpacing: Double
    public let backgroundVocalsTopSpacing: Double
    public let backgroundVocalsDeselectedScale: Double
    public let backgroundVocalsFontCoefficient: Double
    public let translationBackgroundVocalsFontCoefficient: Double
    public let transliterationBackgroundVocalsFontCoefficient: Double
    public let cascadeDelay: TimeInterval
    public let deselectedScale: Double
    public let nonFocusedBlurRadius: Double
    public let maximumNonFocusedBlurRadius: Double
    public let selectedTextOpacity: Double
    public let selectedUpcomingTextOpacity: Double
    public let deselectedTextOpacity: Double
    public let increasedContrastSelectedTextOpacity: Double
    public let increasedContrastSelectedUpcomingTextOpacity: Double
    public let increasedContrastDeselectedTextOpacity: Double
    /// 行焦点模糊过渡同时联动控制亮度滤镜。
    public let focusBlurTransitionDuration: TimeInterval
    public let focusBlurTransitionControlPoint1X: Double
    public let focusBlurTransitionControlPoint1Y: Double
    public let focusBlurTransitionControlPoint2X: Double
    public let focusBlurTransitionControlPoint2Y: Double
    public let animationHeadstart: TimeInterval
    /// 逐字音节长音强调的缩放区间，不作用于整行容器。
    public let emphasisScaleRange: ClosedRange<Double>
    public let lineFinishProgressAnimationDuration: TimeInterval
    public let lineProgressionGradientFeather: Double
    public let glowRadius: Double
    public let syllableLift: Double
    /// 默认行焦点切换与滚动的物理弹簧参数。
    public let lineChangeSpring: LyricPhysicalSpringParameters
    /// 强制追赶与快速换行路径使用的物理弹簧参数。
    public let forcedLineCatchUpSpring: LyricPhysicalSpringParameters
    /// 翻译与注音副文本展开显现的物理弹簧参数。
    public let supplementalTextShowSpring: LyricPhysicalSpringParameters
    /// 翻译与注音副文本收起隐藏的物理弹簧参数。
    public let supplementalTextHideSpring: LyricPhysicalSpringParameters

    public static let iOS26_6 = Self(
        firstLineStartOffset: 60,
        selectedLineTopRelativePercent: 12,
        staticTopContentInset: 22,
        staticBottomContentInset: 30,
        paragraphSpacing: 39,
        lineSpacing: 25,
        backgroundVocalsTopSpacing: 15,
        backgroundVocalsDeselectedScale: 0.9,
        backgroundVocalsFontCoefficient: 0.63,
        translationBackgroundVocalsFontCoefficient: 0.36,
        transliterationBackgroundVocalsFontCoefficient: 0.27,
        cascadeDelay: 0.05,
        deselectedScale: 0.98,
        nonFocusedBlurRadius: 3,
        maximumNonFocusedBlurRadius: 4,
        selectedTextOpacity: 1,
        selectedUpcomingTextOpacity: 0.35,
        deselectedTextOpacity: 0.175,
        increasedContrastSelectedTextOpacity: 1,
        increasedContrastSelectedUpcomingTextOpacity: 0.85,
        increasedContrastDeselectedTextOpacity: 0.4,
        focusBlurTransitionDuration: 0.12,
        focusBlurTransitionControlPoint1X: 0.33,
        focusBlurTransitionControlPoint1Y: 0,
        focusBlurTransitionControlPoint2X: 0.2,
        focusBlurTransitionControlPoint2Y: 0.1,
        animationHeadstart: 0.1,
        emphasisScaleRange: 1...1.14,
        lineFinishProgressAnimationDuration: 0.25,
        lineProgressionGradientFeather: 30,
        glowRadius: 5,
        syllableLift: 2,
        lineChangeSpring: LyricPhysicalSpringParameters(
            mass: 1,
            stiffness: 100,
            damping: 18
        ),
        forcedLineCatchUpSpring: LyricPhysicalSpringParameters(
            mass: 2,
            stiffness: 260,
            damping: 50
        ),
        supplementalTextShowSpring: LyricPhysicalSpringParameters(
            mass: 1,
            stiffness: 150,
            damping: 30
        ),
        supplementalTextHideSpring: LyricPhysicalSpringParameters(
            mass: 1,
            stiffness: 130,
            damping: 30
        )
    )

    public func dynamicSpring(
        sourceDuration: TimeInterval
    ) -> LyricPhysicalSpringParameters {
        AppleMusicLyricsDynamicSpring.parameters(
            sourceDuration: sourceDuration
        )
    }
}
#endif

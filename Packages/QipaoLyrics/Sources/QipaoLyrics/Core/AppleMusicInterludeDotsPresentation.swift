// 移动端间奏圆点呈现模块（桌面端使用独立实现）
#if os(iOS)
import CoreGraphics
import Foundation

/// 纯时钟驱动的间奏圆点动画状态计算器，流式求解过渡值以消除每帧临时数组分配。
public struct AppleMusicInterludeDotsPresentation: Equatable, Sendable {
    private static let hiddenThreeDots = AppleMusicInterludeDotsPresentation(
        dotOpacities: [0, 0, 0],
        scale: 1,
        opacity: 0
    )

    public let dotOpacities: [Double]
    public let scale: CGFloat
    public let opacity: Double

    public static func make(
        playbackTime: TimeInterval,
        interlude: LyricInterlude,
        reducesMotion: Bool,
        profile: AppleMusicInterludeMotionProfile = .iOS26_6
    ) -> AppleMusicInterludeDotsPresentation {
        let timing = profile.timing(for: interlude)
        guard playbackTime.isFinite,
              playbackTime >= timing.startTime,
              playbackTime < timing.visualEndTime else {
            return hidden(profile: profile)
        }

        if reducesMotion {
            return reducedMotionPresentation(
                at: playbackTime,
                timing: timing,
                profile: profile
            )
        }

        var dotOpacities: [Double] = []
        dotOpacities.reserveCapacity(max(profile.dotCount, 0))
        for dotIndex in 0..<profile.dotCount {
            dotOpacities.append(
                fillOpacity(
                    at: playbackTime,
                    dotIndex: dotIndex,
                    timing: timing,
                    profile: profile
                )
            )
        }
        let exitStartTime = timing.cueOutTime
            + profile.cuePeakDuration
        let opacity: Double
        if playbackTime < exitStartTime {
            opacity = 1
        } else {
            opacity = ScalarTransition(
                startTime: exitStartTime,
                duration: profile.cueFadeDuration,
                fromValue: 1,
                toValue: 0,
                curve: .easeIn
            ).value(at: playbackTime)
        }

        return AppleMusicInterludeDotsPresentation(
            dotOpacities: dotOpacities,
            scale: cueScale(
                at: playbackTime,
                timing: timing,
                profile: profile
            ),
            opacity: opacity
        )
    }

    private static func hidden(
        profile: AppleMusicInterludeMotionProfile
    ) -> AppleMusicInterludeDotsPresentation {
        if profile.dotCount == 3 {
            return hiddenThreeDots
        }
        return AppleMusicInterludeDotsPresentation(
            dotOpacities: Array(repeating: 0, count: max(profile.dotCount, 0)),
            scale: 1,
            opacity: 0
        )
    }

    private static func reducedMotionPresentation(
        at playbackTime: TimeInterval,
        timing: AppleMusicInterludeMotionTiming,
        profile: AppleMusicInterludeMotionProfile
    ) -> AppleMusicInterludeDotsPresentation {
        let exitStartTime = timing.cueOutTime
            + profile.cuePeakDuration
        guard playbackTime < exitStartTime else {
            return hidden(profile: profile)
        }

        let completedDotCount: Int
        if playbackTime < timing.fillStartTime {
            completedDotCount = 0
        } else if timing.fillStageInterval > 0 {
            completedDotCount = min(
                Int(
                    floor(
                        (playbackTime - timing.fillStartTime)
                            / timing.fillStageInterval
                    )
                ) + 1,
                profile.dotCount
            )
        } else {
            completedDotCount = profile.dotCount
        }
        var dotOpacities: [Double] = []
        dotOpacities.reserveCapacity(max(profile.dotCount, 0))
        for index in 0..<profile.dotCount {
            if completedDotCount == 0 {
                dotOpacities.append(0.0)
            } else {
                dotOpacities.append(index < completedDotCount ? 1.0 : profile.inactiveDotOpacity)
            }
        }
        return AppleMusicInterludeDotsPresentation(
            dotOpacities: dotOpacities,
            scale: 1,
            opacity: 1
        )
    }

    private static func fillOpacity(
        at playbackTime: TimeInterval,
        dotIndex: Int,
        timing: AppleMusicInterludeMotionTiming,
        profile: AppleMusicInterludeMotionProfile
    ) -> Double {
        guard profile.dotCount >= 1 else { return 0 }
        var activeTransition: ScalarTransition?
        for completedCount in 1...profile.dotCount {
            let startTime = timing.fillStartTime
                + Double(completedCount - 1) * timing.fillStageInterval
                + Double(dotIndex) * profile.fillStagger
            guard playbackTime >= startTime else {
                return activeTransition?.value(at: playbackTime) ?? 0
            }
            let fromValue = activeTransition?.value(at: startTime) ?? 0
            activeTransition = ScalarTransition(
                startTime: startTime,
                duration: profile.fillAnimationDuration,
                fromValue: fromValue,
                toValue: dotIndex < completedCount ? 1 : profile.inactiveDotOpacity,
                curve: .linear
            )
        }
        return activeTransition?.value(at: playbackTime) ?? 0
    }

    private static func cueScale(
        at playbackTime: TimeInterval,
        timing: AppleMusicInterludeMotionTiming,
        profile: AppleMusicInterludeMotionProfile
    ) -> CGFloat {
        guard playbackTime >= timing.cueOutTime else {
            return breathScale(
                at: playbackTime,
                timing: timing,
                profile: profile
            )
        }

        let scaleAtCueOut = breathScale(
            at: timing.cueOutTime,
            timing: timing,
            profile: profile
        )
        let peakTransition = ScalarTransition(
            startTime: timing.cueOutTime,
            duration: profile.cuePeakDuration,
            fromValue: Double(scaleAtCueOut),
            toValue: Double(profile.cuePeakScale),
            curve: .cuePeak
        )
        let terminalStartTime = timing.cueOutTime
            + profile.cuePeakDuration
        guard playbackTime >= terminalStartTime else {
            return CGFloat(peakTransition.value(at: playbackTime))
        }
        return CGFloat(
            ScalarTransition(
                startTime: terminalStartTime,
                duration: profile.cueTerminalScaleDuration,
                fromValue: Double(profile.cuePeakScale),
                toValue: Double(profile.cueTerminalScale),
                curve: .easeIn
            ).value(at: playbackTime)
        )
    }

    private static func breathScale(
        at playbackTime: TimeInterval,
        timing: AppleMusicInterludeMotionTiming,
        profile: AppleMusicInterludeMotionProfile
    ) -> CGFloat {
        guard timing.breathHalfCycleDuration > 0 else { return 1 }
        let clampedTime = min(playbackTime, timing.cueOutTime)
        let phaseCount = max(
            Int(
                ceil(
                    (timing.cueOutTime - timing.startTime)
                        / timing.breathHalfCycleDuration
                )
            ),
            1
        )
        let animationDuration = max(
            timing.breathHalfCycleDuration
                - profile.breathAnimationInset,
            0
        )
        var activeTransition: ScalarTransition?
        for phase in 0..<phaseCount {
            let startTime = timing.startTime
                + Double(phase) * timing.breathHalfCycleDuration
                + profile.breathDelay
            guard clampedTime >= startTime else {
                return CGFloat(activeTransition?.value(at: clampedTime) ?? 1)
            }
            let fromValue = activeTransition?.value(at: startTime) ?? 1
            let targetValue = Double(
                phase.isMultiple(of: 2)
                    ? profile.breathUpperScale
                    : profile.breathLowerScale
            )
            activeTransition = ScalarTransition(
                startTime: startTime,
                duration: animationDuration,
                fromValue: fromValue,
                toValue: targetValue,
                curve: .easeOut
            )
        }
        return CGFloat(activeTransition?.value(at: clampedTime) ?? 1)
    }
}

private struct ScalarTransition {
    public let startTime: TimeInterval
    public let duration: TimeInterval
    public let fromValue: Double
    public let toValue: Double
    public let curve: AppleMusicInterludeTimingCurve

    public func value(at playbackTime: TimeInterval) -> Double {
        guard duration > 0 else { return toValue }
        let progress = min(
            max((playbackTime - startTime) / duration, 0),
            1
        )
        let curvedProgress = curve.value(at: progress)
        return fromValue + (toValue - fromValue) * curvedProgress
    }
}

private enum AppleMusicInterludeTimingCurve {
    case linear
    case easeIn
    case easeOut
    case cuePeak

    private static let easeInBezier = CubicBezier(
        firstControlPoint: (0.42, 0),
        secondControlPoint: (1, 1)
    )
    private static let easeOutBezier = CubicBezier(
        firstControlPoint: (0, 0),
        secondControlPoint: (0.58, 1)
    )
    private static let cuePeakBezier = CubicBezier(
        firstControlPoint: (0.25, 0.1),
        secondControlPoint: (0.25, 1)
    )

    public func value(at progress: Double) -> Double {
        switch self {
        case .linear:
            return progress
        case .easeIn:
            return Self.easeInBezier.value(at: progress)
        case .easeOut:
            return Self.easeOutBezier.value(at: progress)
        case .cuePeak:
            return Self.cuePeakBezier.value(at: progress)
        }
    }
}

private struct CubicBezier: Sendable {
    public let firstControlPoint: (x: Double, y: Double)
    public let secondControlPoint: (x: Double, y: Double)

    public func value(at progress: Double) -> Double {
        let progress = min(max(progress, 0), 1)
        guard progress > 0, progress < 1 else { return progress }

        var parameter = progress
        for _ in 0..<8 {
            let difference = component(
                at: parameter,
                first: firstControlPoint.x,
                second: secondControlPoint.x
            ) - progress
            let derivative = componentDerivative(
                at: parameter,
                first: firstControlPoint.x,
                second: secondControlPoint.x
            )
            guard abs(derivative) > 0.000_001 else { break }
            let candidate = parameter - difference / derivative
            guard candidate >= 0, candidate <= 1 else { break }
            parameter = candidate
        }

        var lowerBound = 0.0
        var upperBound = 1.0
        for _ in 0..<20 {
            let x = component(
                at: parameter,
                first: firstControlPoint.x,
                second: secondControlPoint.x
            )
            if abs(x - progress) < 0.000_001 {
                break
            }
            if x < progress {
                lowerBound = parameter
            } else {
                upperBound = parameter
            }
            parameter = (lowerBound + upperBound) * 0.5
        }

        return component(
            at: parameter,
            first: firstControlPoint.y,
            second: secondControlPoint.y
        )
    }

    private func component(
        at parameter: Double,
        first: Double,
        second: Double
    ) -> Double {
        let inverse = 1 - parameter
        return 3 * inverse * inverse * parameter * first
            + 3 * inverse * parameter * parameter * second
            + parameter * parameter * parameter
    }

    private func componentDerivative(
        at parameter: Double,
        first: Double,
        second: Double
    ) -> Double {
        let inverse = 1 - parameter
        return 3 * inverse * inverse * first
            + 6 * inverse * parameter * (second - first)
            + 3 * parameter * parameter * (1 - second)
    }
}
#endif

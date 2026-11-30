// 移动端物理弹簧参数结构（桌面端使用独立副本）
#if os(iOS)
import Foundation

/// 创建时归一化质量、刚度与阻尼参数，防止非有限或非物理数值传入动画引擎。
public nonisolated struct LyricPhysicalSpringParameters: Equatable, Sendable {
    public let mass: Double
    public let stiffness: Double
    public let damping: Double

    public init(
        mass: Double,
        stiffness: Double,
        damping: Double
    ) {
        self.mass = Self.positiveFinite(mass, fallback: 1)
        self.stiffness = Self.positiveFinite(stiffness, fallback: 1)
        self.damping = Self.nonnegativeFinite(damping, fallback: 0)
    }

    public var dampingRatio: Double {
        damping / (2 * sqrt(mass * stiffness))
    }

    public var undampedPeriod: TimeInterval {
        2 * .pi * sqrt(mass / stiffness)
    }

    private static func positiveFinite(
        _ value: Double,
        fallback: Double
    ) -> Double {
        value.isFinite && value > 0 ? value : fallback
    }

    private static func nonnegativeFinite(
        _ value: Double,
        fallback: Double
    ) -> Double {
        value.isFinite && value >= 0 ? value : fallback
    }
}
#endif

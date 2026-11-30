import Foundation

/// 为有线声卡挑选最佳原生或整数倍频目标采样率的确定性匹配器
public enum BitPerfectSampleRateMatcher {
    /// 音乐级输出采样率下限（排除通话窄带采样率）
    public static let minimumHiFiSampleRateHz: Double = 44_100.0

    public struct SampleRateRange: Equatable, Sendable {
        public let min: Double
        public let max: Double

        public init(min: Double, max: Double) {
            self.min = Swift.min(min, max)
            self.max = Swift.max(min, max)
        }

        public func contains(_ hz: Double, tolerance: Double = 1.0) -> Bool {
            hz >= (min - tolerance) && hz <= (max + tolerance)
        }

        public func clamped(_ hz: Double) -> Double {
            Swift.min(Swift.max(hz, min), max)
        }
    }

    /// 按原生直通、整数倍频、最小上采样及硬件上限四级优先级选择声卡采样率
    public static func selectTargetSampleRate(
        sourceHz: Double,
        supportedRanges: [SampleRateRange]
    ) -> Double? {
        guard sourceHz >= 8_000, sourceHz.isFinite else { return nil }

        let hiFiRanges = supportedRanges.compactMap { range -> SampleRateRange? in
            guard range.max >= minimumHiFiSampleRateHz - 1.0 else { return nil }
            let clampedMin = max(range.min, minimumHiFiSampleRateHz)
            return SampleRateRange(min: clampedMin, max: max(clampedMin, range.max))
        }
        guard !hiFiRanges.isEmpty else { return nil }

        let desiredHz = max(sourceHz, minimumHiFiSampleRateHz)

        // 第一优先级精确匹配音源原生采样率
        if let hit = hiFiRanges.first(where: { $0.contains(desiredHz) }) {
            return roundedStandardRate(hit.clamped(desiredHz))
        }

        // 第二优先级匹配零相位误差的整数倍频或分频采样率
        let harmonicCandidates: [Double] = [
            desiredHz * 2.0,
            desiredHz / 2.0,
            desiredHz * 4.0,
            desiredHz / 4.0,
        ].filter { $0 >= minimumHiFiSampleRateHz - 1.0 }

        for candidate in harmonicCandidates {
            if let hit = hiFiRanges.first(where: { $0.contains(candidate) }) {
                return roundedStandardRate(hit.clamped(candidate))
            }
        }

        // 第三优先级挑选高于音源且最接近的采样率以完整保留奈奎斯特带宽
        let upwardCandidates = hiFiRanges
            .filter { $0.max >= desiredHz - 1.0 }
            .map { $0.clamped(desiredHz) }
            .sorted()
        if let lowestAbove = upwardCandidates.first {
            return roundedStandardRate(lowestAbove)
        }

        // 第四优先级回退至声卡支持的最高音乐级采样率
        if let maxSupported = hiFiRanges.map(\.max).max() {
            return roundedStandardRate(maxSupported)
        }

        return nil
    }

    /// 将赫兹采样率格式化为简洁的千赫兹展示文本
    public static func formatKHz(_ hz: Double) -> String {
        guard hz >= 1_000, hz.isFinite else { return "—" }
        let khz = hz / 1_000.0
        let roundedTenth = (khz * 10.0).rounded() / 10.0
        if abs(roundedTenth.rounded() - roundedTenth) < 0.01 {
            return "\(Int(roundedTenth.rounded())) kHz"
        }
        return String(format: "%.1f kHz", roundedTenth)
    }

    private static func roundedStandardRate(_ hz: Double) -> Double {
        let standardRates: [Double] = [
            44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 352_800, 384_000, 705_600, 768_000,
        ]
        if let exact = standardRates.first(where: { abs($0 - hz) <= 2.0 }) {
            return exact
        }
        return hz.rounded()
    }
}

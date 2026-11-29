import Foundation

/// Pure, deterministic sample-rate matcher for Bit-Perfect CoreAudio output switching.
/// Selects the optimal hardware nominal sample rate (`>= 44.1 kHz`) from a DAC's supported `AudioValueRange` list.
public enum BitPerfectSampleRateMatcher {
    /// Minimum music-grade output sample rate (`44.1 kHz`).
    /// Rates below this (`8 kHz`, `16 kHz`, `24 kHz`) belong to telephony / hands-free profiles and are strictly excluded.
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

    /// Picks the best supported nominal sample rate on the output DAC for a given source track sample rate:
    /// 1. Exact native rate match (`44.1`, `48`, `88.2`, `96`, `176.4`, `192`, `352.8`, `384` kHz) within supported range.
    /// 2. Integer-harmonic rate (`×2`, `×4`, `÷2`, `÷4` `>= 44.1 kHz`) so any resampling stays synchronous & zero-fractional-phase.
    /// 3. Nearest supported rate `>= sourceHz` (lossless upsampling ceiling), or highest supported Hi-Fi rate on the DAC.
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

        // 1. Exact native match (discrete or continuous hardware range)
        if let hit = hiFiRanges.first(where: { $0.contains(desiredHz) }) {
            return roundedStandardRate(hit.clamped(desiredHz))
        }

        // 2. Synchronous integer harmonic match (e.g. 176.4k -> 88.2k or 44.1k; 44.1k -> 88.2k)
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

        // 3. Closest supported rate >= desiredHz (preserves full Nyquist bandwidth)
        let upwardCandidates = hiFiRanges
            .filter { $0.max >= desiredHz - 1.0 }
            .map { $0.clamped(desiredHz) }
            .sorted()
        if let lowestAbove = upwardCandidates.first {
            return roundedStandardRate(lowestAbove)
        }

        // 4. Highest rate supported by the DAC (e.g. 192k track on a 96k max MacBook speaker/jack)
        if let maxSupported = hiFiRanges.map(\.max).max() {
            return roundedStandardRate(maxSupported)
        }

        return nil
    }

    /// Formats a sample rate in Hz into clean audiophile kHz notation (`"44.1 kHz"`, `"48 kHz"`, `"96 kHz"`, `"192 kHz"`).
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

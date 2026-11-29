import Support
import Testing

@Suite("Bit-Perfect Hardware Sample Rate Matcher")
struct QipaoBitPerfectSampleRateTests {
    @Test("Selects exact discrete sample rate when DAC supports 44.1 / 48 / 88.2 / 96 / 192 kHz")
    func exactMatchSelection() {
        let usbDACRanges: [BitPerfectSampleRateMatcher.SampleRateRange] = [
            .init(min: 44_100, max: 44_100),
            .init(min: 48_000, max: 48_000),
            .init(min: 88_200, max: 88_200),
            .init(min: 96_000, max: 96_000),
            .init(min: 176_400, max: 176_400),
            .init(min: 192_000, max: 192_000),
        ]

        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 44_100, supportedRanges: usbDACRanges) == 44_100)
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 48_000, supportedRanges: usbDACRanges) == 48_000)
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 96_000, supportedRanges: usbDACRanges) == 96_000)
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 192_000, supportedRanges: usbDACRanges) == 192_000)
    }

    @Test("Prefers synchronous integer harmonic rate over fractional 48 kHz family when exact rate is absent")
    func integerHarmonicFallback() {
        // DAC supports 44.1k, 48k, 88.2k, 96k (Apple Silicon built-in 3.5mm / speakers profile)
        let macBookRanges: [BitPerfectSampleRateMatcher.SampleRateRange] = [
            .init(min: 44_100, max: 44_100),
            .init(min: 48_000, max: 48_000),
            .init(min: 88_200, max: 88_200),
            .init(min: 96_000, max: 96_000),
        ]

        // 176.4 kHz Hi-Res master divides cleanly by 2 into 88.2 kHz (zero fractional phase error)
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 176_400, supportedRanges: macBookRanges) == 88_200)
        // 192 kHz Hi-Res master divides cleanly by 2 into 96 kHz
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 192_000, supportedRanges: macBookRanges) == 96_000)
    }

    @Test("Rejects low-fi telephony / hands-free sample rates below 44.1 kHz")
    func rejectsTelephonyRates() {
        let handsFreeOnly: [BitPerfectSampleRateMatcher.SampleRateRange] = [
            .init(min: 8_000, max: 8_000),
            .init(min: 16_000, max: 24_000),
        ]
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 44_100, supportedRanges: handsFreeOnly) == nil)

        // Continuous range spanning 16k..96k clamps cleanly to >= 44.1k even for 22.05k voice memo
        let wideContinuous: [BitPerfectSampleRateMatcher.SampleRateRange] = [
            .init(min: 16_000, max: 96_000),
        ]
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 22_050, supportedRanges: wideContinuous) == 44_100)
    }

    @Test("Formats kHz display strings cleanly without trailing .0 clutter")
    func formatKHzStrings() {
        #expect(BitPerfectSampleRateMatcher.formatKHz(44_100) == "44.1 kHz")
        #expect(BitPerfectSampleRateMatcher.formatKHz(48_000) == "48 kHz")
        #expect(BitPerfectSampleRateMatcher.formatKHz(88_200) == "88.2 kHz")
        #expect(BitPerfectSampleRateMatcher.formatKHz(96_000) == "96 kHz")
        #expect(BitPerfectSampleRateMatcher.formatKHz(192_000) == "192 kHz")
        #expect(BitPerfectSampleRateMatcher.formatKHz(0) == "—")
    }
}

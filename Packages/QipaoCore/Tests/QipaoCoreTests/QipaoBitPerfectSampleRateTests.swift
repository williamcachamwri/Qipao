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
        // 模拟内置扬声器与耳机孔支持的四档标准高解析采样率
        let macBookRanges: [BitPerfectSampleRateMatcher.SampleRateRange] = [
            .init(min: 44_100, max: 44_100),
            .init(min: 48_000, max: 48_000),
            .init(min: 88_200, max: 88_200),
            .init(min: 96_000, max: 96_000),
        ]

        // 一百七十六点四千赫兹母带精确二分频匹配至八十八点二千赫兹
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 176_400, supportedRanges: macBookRanges) == 88_200)
        // 一百九十二千赫兹母带精确二分频匹配至九十六千赫兹
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 192_000, supportedRanges: macBookRanges) == 96_000)
    }

    @Test("Rejects low-fi telephony / hands-free sample rates below 44.1 kHz")
    func rejectsTelephonyRates() {
        let handsFreeOnly: [BitPerfectSampleRateMatcher.SampleRateRange] = [
            .init(min: 8_000, max: 8_000),
            .init(min: 16_000, max: 24_000),
        ]
        #expect(BitPerfectSampleRateMatcher.selectTargetSampleRate(sourceHz: 44_100, supportedRanges: handsFreeOnly) == nil)

        // 宽连续采样率区间对低采样率语音仍稳健钳制至音乐级下限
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

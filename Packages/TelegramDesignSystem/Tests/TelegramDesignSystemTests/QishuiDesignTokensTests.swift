import Testing
@testable import TelegramDesignSystem

@Suite("Qishui Design Tokens")
struct QishuiDesignTokensTests {
    @Test("QR login card metrics maintain crisp proportion")
    func loginCardProportions() {
        #expect(QishuiLoginMetrics.qrImageSide < QishuiLoginMetrics.qrBoxSide)
        #expect(QishuiLoginMetrics.cardWidth == 780)
        #expect(QishuiLoginMetrics.cardHeight == 468)
        #expect(QishuiLoginMetrics.cardCornerRadius == 26)
    }

    @Test("Desktop lyrics palette presets expose five distinct schemes")
    func desktopLyricsPalettes() {
        #expect(QishuiDesktopLyricsTokens.PalettePreset.allCases.count == 5)
        let starts = Set(QishuiDesktopLyricsTokens.PalettePreset.allCases.map(\.activeStartRGB))
        #expect(starts.count == 5)
    }
}

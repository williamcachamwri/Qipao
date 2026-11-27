import Testing
@testable import TelegramDesignSystem

@Suite("Qishui Design Tokens")
struct QishuiDesignTokensTests {
    @Test("QR login container metrics maintain crisp Apple HIG proportion")
    func loginCardProportions() {
        #expect(QishuiLoginMetrics.qrImageSide < QishuiLoginMetrics.qrBoxSide)
        #expect(QishuiLoginMetrics.windowWidth == 376)
        #expect(QishuiLoginMetrics.windowHeight == 468)
        #expect(QishuiLoginMetrics.cardCornerRadius == 24)
    }

    @Test("Desktop lyrics palette presets expose five distinct schemes")
    func desktopLyricsPalettes() {
        #expect(QishuiDesktopLyricsTokens.PalettePreset.allCases.count == 5)
        let starts = Set(QishuiDesktopLyricsTokens.PalettePreset.allCases.map(\.activeStartRGB))
        #expect(starts.count == 5)
    }
}

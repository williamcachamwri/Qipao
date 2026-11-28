import Testing
@testable import TelegramDesignSystem

@Suite("Qipao Design Tokens")
struct QipaoDesignTokensTests {
    @Test("QR login container metrics maintain crisp Apple HIG proportion")
    func loginCardProportions() {
        #expect(QipaoLoginMetrics.qrImageSide < QipaoLoginMetrics.qrBoxSide)
        #expect(QipaoLoginMetrics.windowWidth == 376)
        #expect(QipaoLoginMetrics.windowHeight == 416)
        #expect(QipaoLoginMetrics.cardCornerRadius == 24)
    }

    @Test("Desktop lyrics palette presets expose five distinct schemes")
    func desktopLyricsPalettes() {
        #expect(QipaoDesktopLyricsTokens.PalettePreset.allCases.count == 5)
        let starts = Set(QipaoDesktopLyricsTokens.PalettePreset.allCases.map(\.activeStartRGB))
        #expect(starts.count == 5)
    }
}

import Testing
@testable import TelegramDesignSystem

@Suite("Qipao Design Tokens")
struct QipaoDesignTokensTests {
    @Test("QR login container metrics maintain crisp Apple HIG proportion")
    func loginCardProportions() {
        #expect(QipaoLoginMetrics.qrImageSide < QipaoLoginMetrics.qrBoxSide)
        #expect(QipaoLoginMetrics.windowWidth == 396)
        #expect(QipaoLoginMetrics.windowHeight == 468)
        #expect(QipaoLoginMetrics.cardCornerRadius == 24)
    }

    @Test("Desktop lyrics palette presets expose five distinct schemes")
    func desktopLyricsPalettes() {
        #expect(QipaoDesktopLyricsTokens.PalettePreset.allCases.count == 5)
        let starts = Set(QipaoDesktopLyricsTokens.PalettePreset.allCases.map(\.activeStartRGB))
        #expect(starts.count == 5)
    }

    @Test("Monochrome companion tokens match adaptive white/black palette")
    func codaCrimsonPalette() {
        #expect(QipaoBrandTokens.codaCrimsonRGB == 0xFFFFFF)
        #expect(QipaoBrandTokens.codaCrimsonDeepRGB == 0x0D0E11)
        #expect(MusicTint.codaAccentRGB == QipaoBrandTokens.codaCrimsonRGB)
    }
}

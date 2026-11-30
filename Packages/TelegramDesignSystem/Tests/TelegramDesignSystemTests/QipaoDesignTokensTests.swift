import Testing
@testable import TelegramDesignSystem

@Suite("品牌与窗口设计令牌测试")
struct QipaoDesignTokensTests {
    @Test("扫码登录窗口尺寸与圆角保持规范比例")
    func loginCardProportions() {
        #expect(QipaoLoginMetrics.qrImageSide < QipaoLoginMetrics.qrBoxSide)
        #expect(QipaoLoginMetrics.windowWidth == 396)
        #expect(QipaoLoginMetrics.windowHeight == 468)
        #expect(QipaoLoginMetrics.cardCornerRadius == 24)
    }

    @Test("桌面悬浮歌词预设提供五种互不重复的渐变配色")
    func desktopLyricsPalettes() {
        #expect(QipaoDesktopLyricsTokens.PalettePreset.allCases.count == 5)
        let starts = Set(QipaoDesktopLyricsTokens.PalettePreset.allCases.map(\.activeStartRGB))
        #expect(starts.count == 5)
    }

    @Test("自适应黑白单色令牌与主强调色保持一致")
    func codaCrimsonPalette() {
        #expect(QipaoBrandTokens.codaCrimsonRGB == 0xFFFFFF)
        #expect(QipaoBrandTokens.codaCrimsonDeepRGB == 0x0D0E11)
        #expect(MusicTint.codaAccentRGB == QipaoBrandTokens.codaCrimsonRGB)
    }
}

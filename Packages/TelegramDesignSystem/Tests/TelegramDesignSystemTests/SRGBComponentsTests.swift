import Testing
@testable import TelegramDesignSystem

@Suite("SRGBComponents")
struct SRGBComponentsTests {
    @Test("十六进制颜色字面量正确拆分为三通道分量")
    func splitsBytes() {
        let grey = SRGBComponents(rgb: 0x8e8e93)
        #expect(grey.red == 142.0 / 255.0)
        #expect(grey.green == 142.0 / 255.0)
        #expect(grey.blue == 147.0 / 255.0)
        #expect(grey.alpha == 1.0)

        let accent = SRGBComponents(rgb: 0x0088ff)
        #expect(accent.red == 0.0)
        #expect(accent.blue == 1.0)
        #expect(SRGBComponents(rgb: 0xffffff).green == 1.0)
        #expect(SRGBComponents(rgb: 0x000000).blue == 0.0)
    }

    @Test("透明度分量独立透传且不预乘颜色通道")
    func alpha() {
        let blurred = SRGBComponents(rgb: 0xf2f2f2, alpha: 0.9)
        #expect(blurred.alpha == 0.9)
        #expect(blurred.red == 242.0 / 255.0)
    }

    /// 校验不透明导航栏底色混合公式计算的字节值。
    @Test("导航栏混合底色通道计算结果准确")
    func mixedNavBackground() {
        let base = SRGBComponents(rgb: 0xf7f7f7)
        let mixed = base.red * 0.86 + 1.0 * 0.14
        #expect((mixed * 255.0).rounded() == 248.0)
    }
}

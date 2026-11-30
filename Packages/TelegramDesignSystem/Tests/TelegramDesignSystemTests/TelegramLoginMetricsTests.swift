import Foundation
import Testing
@testable import TelegramDesignSystem

/// 校验登录验证码方格行在不同位数与容器宽度下的自适应防溢出规则。
@Suite("Login metrics")
struct TelegramLoginMetricsTests {
    private let spacing = TelegramLoginMetrics.codeBoxSpacing

    private func row(_ digits: Int, _ width: CGFloat) -> CGFloat {
        CGFloat(digits) * width + CGFloat(digits - 1) * spacing
    }

    @Test("可用宽度充足时优先采用标准尺寸验证码方格")
    func fullSizeWhenItFits() {
        // 六个 43 点方格含间距共宽 333 点，可完整放入 342 点内容带。
        #expect(TelegramLoginMetrics.fitCodeBoxWidth(digits: 5, available: 342)
            == TelegramLoginMetrics.codeBoxWidth)
        #expect(TelegramLoginMetrics.fitCodeBoxWidth(digits: 6, available: 342)
            == TelegramLoginMetrics.codeBoxWidth)
        #expect(row(6, TelegramLoginMetrics.codeBoxWidth) <= 342)
    }

    @Test("宽度不足时依次降级为紧凑方格或按可用宽度均分")
    func compactWhenItDoesNot() {
        // 七位验证码在 360 点宽度下刚好命中紧凑方格档位。
        #expect(TelegramLoginMetrics.fitCodeBoxWidth(digits: 7, available: 360)
            == TelegramLoginMetrics.codeBoxCompactWidth)
        // 更窄宽度下自动等分缩小避免横向裁切。
        let narrowed = TelegramLoginMetrics.fitCodeBoxWidth(digits: 7, available: 342)
        #expect(narrowed < TelegramLoginMetrics.codeBoxCompactWidth)
        #expect(row(7, narrowed) <= 342)
    }

    @Test("任意验证码位数与常见屏幕宽度组合下总宽均不溢出")
    func neverOverflows() {
        for available in [296.0, 342.0, 375.0, 430.0] {
            for digits in 4...10 {
                let width = TelegramLoginMetrics.fitCodeBoxWidth(digits: digits, available: available)
                #expect(width > 0, "\(digits) digits at \(available) pt")
                #expect(row(digits, width) <= available + 0.001,
                        "\(digits) boxes of \(width) pt in a \(available) pt band")
            }
        }
    }

    @Test("零宽或零位极端输入仍返回合法正数方格宽度")
    func degenerate() {
        #expect(TelegramLoginMetrics.fitCodeBoxWidth(digits: 6, available: 0) == 12)
        #expect(TelegramLoginMetrics.fitCodeBoxWidth(digits: 0, available: 342)
            == TelegramLoginMetrics.codeBoxWidth)
    }
}

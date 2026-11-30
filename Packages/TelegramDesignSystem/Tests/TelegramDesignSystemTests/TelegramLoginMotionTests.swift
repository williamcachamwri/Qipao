import Testing
import Foundation
@testable import TelegramDesignSystem

/// 校验登录流程错误抖动轨迹、边界钳制与切页位移数值。
@Suite("Login motion")
struct TelegramLoginMotionTests {
    @Test("验证码错误抖动序列与衰减关键帧精确一致")
    func codeShakeTrack() {
        // 振幅 -30、步数 6 的正负交替衰减关键帧序列。
        #expect(TelegramLoginMotion.codeShake == [0, -30, 15, -10, 7.5, -6, 5, 0])

        let samples: [(Double, CGFloat)] = [
            (0.0, 0), (1.0 / 7.0, -30), (2.0 / 7.0, 15), (3.0 / 7.0, -10),
            (4.0 / 7.0, 7.5), (5.0 / 7.0, -6), (6.0 / 7.0, 5), (1.0, 0)
        ]
        for (at, expected) in samples {
            let value = TelegramLoginMotion.shakeOffset(at: at, offsets: TelegramLoginMotion.codeShake)
            #expect(abs(value - expected) < 0.0001, "offset at progress \(at)")
        }
    }

    @Test("密码输入框错误抖动使用等幅往复关键帧")
    func wordShakeTrack() {
        #expect(TelegramLoginMotion.wordShake == [0, 3, -3, 3, -3, 0])
        #expect(
            abs(TelegramLoginMotion.shakeOffset(at: 0.4, offsets: TelegramLoginMotion.wordShake) + 3) < 0.0001
        )
    }

    @Test("超出单位区间的归一化进度安全钳制到首尾端点")
    func clamped() {
        #expect(TelegramLoginMotion.shakeOffset(at: -1, offsets: TelegramLoginMotion.codeShake) == 0)
        #expect(TelegramLoginMotion.shakeOffset(at: 4, offsets: TelegramLoginMotion.codeShake) == 0)
        #expect(TelegramLoginMotion.shakeOffset(at: 0.5, offsets: []) == 0)
    }

    @Test("屏幕宽度超过 320 点时错误提示行纵向间距增大")
    func errorOffset() {
        #expect(TelegramLoginMotion.errorOffset(screenWidth: 320) == 11)
        #expect(TelegramLoginMotion.errorOffset(screenWidth: 375) == 24)
        #expect(TelegramLoginMotion.errorOffset(screenWidth: 430) == 24)
    }

    @Test("页面切换快照中标题上抛幅度大于输入框上抛幅度")
    func handOver() {
        #expect(TelegramLoginMotion.ghostTextOffset == -140)
        #expect(TelegramLoginMotion.ghostFieldOffset == -100)
        #expect(TelegramLoginMotion.ghostFieldScale == 0.3)
        #expect(TelegramLoginMotion.failedResetDelay == 0.85)
    }
}

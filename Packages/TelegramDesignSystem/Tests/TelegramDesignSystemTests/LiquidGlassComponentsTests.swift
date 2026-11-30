import SwiftUI
import Testing
@testable import TelegramDesignSystem

@Suite("液态玻璃原语与尺寸令牌测试")
struct LiquidGlassComponentsTests {
    @Test("操作栏与曲目行封面尺寸令牌符合设计规范")
    func codaProportions() {
        #expect(QipaoGlassTokens.codaPlayMinWidth == 142)
        #expect(QipaoGlassTokens.codaPlayHeight == 40)
        #expect(QipaoGlassTokens.codaCircleSize == 38)
        #expect(QipaoGlassTokens.codaBackCircleSize == 34)
        #expect(QipaoGlassTokens.trackRowArtworkSide == 42)
        #expect(QipaoGlassTokens.trackRowArtworkRadius == 8)
        #expect(QipaoGlassTokens.sidebarPlaylistArtworkSide == 28)
        #expect(QipaoGlassTokens.sidebarPlaylistArtworkRadius == 6.5)
    }

    @Test("交互缩放支持悬停抬升、按压缩小并在减弱动态效果时锁定原尺寸")
    func interactiveScalePhysics() {
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: false, isPressed: false, reduceMotion: false) == 1.0
        )
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: false, reduceMotion: false)
                == QipaoGlassTokens.buttonHoverScale
        )
        // 按压状态优先于指针悬停。
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: true, reduceMotion: false)
                == QipaoGlassTokens.buttonPressedScale
        )
        // 开启减弱动态效果时完全禁用空间缩放弹性。
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: false, reduceMotion: true) == 1.0
        )
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: true, reduceMotion: true) == 1.0
        )
        #expect(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: true) == nil)
        #expect(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: false) != nil)
    }

    @Test("四柱均衡器波形保持在归一化区间内并在暂停或减弱动态效果时静止")
    func equalizerWaveformLevels() {
        for bar in 0..<4 {
            let pausedA = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: 1.0, isPlaying: false, reduceMotion: false)
            let pausedB = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: 9.5, isPlaying: false, reduceMotion: false)
            #expect(pausedA == pausedB)
            #expect(pausedA >= 0.22 && pausedA <= 1.0)

            let reducedA = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: 2.0, isPlaying: true, reduceMotion: true)
            #expect(reducedA == pausedA)
        }

        // 正常播放且未减弱动态效果时音柱在合理区间内平滑律动。
        var distinctSamples = Set<Int>()
        for step in 0..<12 {
            let t = Double(step) * 0.11
            for bar in 0..<4 {
                let level = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: t, isPlaying: true, reduceMotion: false)
                #expect(level >= 0.22 && level <= 1.0)
                distinctSamples.insert(Int((level * 1000).rounded()))
            }
        }
        #expect(distinctSamples.count > 6)
    }

    @MainActor
    @Test("液态玻璃形状、层级与按钮样式配置正常初始化")
    func shapeAndButtonStyles() {
        #expect(QipaoGlassShape.capsule != QipaoGlassShape.circle)
        #expect(QipaoGlassShape.roundedRect(cornerRadius: 8) == QipaoGlassShape.roundedRect(cornerRadius: 8))
        #expect(QipaoGlassProminence.regular != QipaoGlassProminence.prominent)

        let codaPlay = QipaoCodaPrimaryPlayButtonStyle()
        #expect(codaPlay.minWidth == 142)
        #expect(codaPlay.height == 40)
        #expect(codaPlay.useAccentTint == false)

        let circle = QipaoGlassCircleButtonStyle()
        #expect(circle.size == 38)
        #expect(circle.isSelected == false)

        let pill = QipaoGlassPillButtonStyle()
        #expect(pill.minHeight == 34)

        let chip = QipaoGlassChipButtonStyle(isSelected: true)
        #expect(chip.isSelected == true)
    }
}

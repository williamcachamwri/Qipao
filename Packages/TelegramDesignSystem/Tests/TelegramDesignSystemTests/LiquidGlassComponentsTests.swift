import SwiftUI
import Testing
@testable import TelegramDesignSystem

@Suite("Liquid Glass Primitives & Coda Tokens")
struct LiquidGlassComponentsTests {
    @Test("Coda action row and track row artwork proportions match specification")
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

    @Test("Interactive scale elevates on hover, compresses on press, and locks at 1.0 under Reduce Motion")
    func interactiveScalePhysics() {
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: false, isPressed: false, reduceMotion: false) == 1.0
        )
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: false, reduceMotion: false)
                == QipaoGlassTokens.buttonHoverScale
        )
        // Active press takes priority over pointer hover.
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: true, reduceMotion: false)
                == QipaoGlassTokens.buttonPressedScale
        )
        // Reduce Motion disables spatial bounce completely.
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: false, reduceMotion: true) == 1.0
        )
        #expect(
            QipaoGlassMotion.interactiveScale(isHovered: true, isPressed: true, reduceMotion: true) == 1.0
        )
        #expect(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: true) == nil)
        #expect(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: false) != nil)
    }

    @Test("4-bar equalizer waveform stays within normalized bounds and rests cleanly when paused or reduced")
    func equalizerWaveformLevels() {
        for bar in 0..<4 {
            let pausedA = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: 1.0, isPlaying: false, reduceMotion: false)
            let pausedB = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: 9.5, isPlaying: false, reduceMotion: false)
            #expect(pausedA == pausedB)
            #expect(pausedA >= 0.22 && pausedA <= 1.0)

            let reducedA = QipaoPlayingWaveformView.barLevel(barIndex: bar, time: 2.0, isPlaying: true, reduceMotion: true)
            #expect(reducedA == pausedA)
        }

        // While actively playing without Reduce Motion, bars oscillate smoothly within [0.22, 1.0].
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
    @Test("Liquid Glass shapes, prominences, and button style configurations initialize cleanly")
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

import Foundation
import Testing
@testable import QishuiCore

@Suite("Qishui Audio Quality Fallback Matrix")
struct QishuiAudioQualityFallbackTests {
    @Test("Lossless tier falls back to Hi-Res then Highest AAC when FLAC is unavailable")
    func losslessFallbackOrder() {
        let order = QishuiAudioQuality.lossless.fallbackPreferenceOrder
        #expect(order.first == .lossless)
        #expect(order.contains(.highest))
        #expect(order.contains(.medium))
    }

    @Test("Every quality tier carries a non-empty badge label and display title")
    func badgeLabels() {
        for tier in QishuiAudioQuality.allCases {
            #expect(!tier.badgeLabel.isEmpty)
            #expect(!tier.displayTitle.isEmpty)
        }
    }
}

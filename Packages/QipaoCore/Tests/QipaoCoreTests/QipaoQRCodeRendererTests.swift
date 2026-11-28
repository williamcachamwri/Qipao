import AppKit
import CoreImage
import Foundation
import Testing
@testable import QipaoCore

@Suite("Qipao QR Code Renderer")
struct QipaoQRCodeRendererTests {
    @Test("Generates crisp QR image with embedded Qipao mark that decodes 100% verbatim via CIDetector")
    func qrImageGenerationAndDecodability() throws {
        let scanURL = "https://bff-pc.qishui.com/light/invoke/scan_login?token=demo_token_123&os=Mac&computer_name=MacBook%20Pro"
        let image = try #require(QipaoQRCodeRenderer.makeImage(from: scanURL, pixelSide: 512, embedsBrandMark: true))
        #expect(image.size.width == 512)
        #expect(image.size.height == 512)

        var rect = CGRect(origin: .zero, size: image.size)
        let cgImage = try #require(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
        let ciImage = CIImage(cgImage: cgImage)
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        let features = detector.features(in: ciImage).compactMap { $0 as? CIQRCodeFeature }
        #expect(!features.isEmpty)
        #expect(features.first?.messageString == scanURL)
    }
}

import AppKit
import Foundation
import Testing
@testable import QishuiCore

@Suite("Qishui QR Code Renderer")
struct QishuiQRCodeRendererTests {
    @Test("Generates crisp non-empty NSImage for official bff-pc scan_login URL")
    func qrImageGeneration() {
        let scanURL = "https://bff-pc.qishui.com/light/invoke/scan_login?token=demo_token_123&os=Mac&computer_name=MacBook%20Pro"
        let image = QishuiQRCodeRenderer.makeImage(from: scanURL, pixelSide: 360)
        #expect(image != nil)
        #expect(image?.size.width == 360)
        #expect(image?.size.height == 360)
    }
}

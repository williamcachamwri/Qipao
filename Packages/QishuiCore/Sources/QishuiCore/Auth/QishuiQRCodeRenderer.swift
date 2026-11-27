import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Renders razor-sharp, nearest-neighbor vector-scaled QR code images from Qishui scan URLs.
public enum QishuiQRCodeRenderer {
    public static func makeImage(from payload: String, pixelSide: CGFloat = 512) -> NSImage? {
        guard !payload.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }

        // Invert/falseColor so modules are crisp obsidian (#0C0D12) on pure white (#FFFFFF)
        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = output
        colorFilter.color0 = CIColor(red: 0.047, green: 0.051, blue: 0.071, alpha: 1.0)
        colorFilter.color1 = CIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

        guard let colored = colorFilter.outputImage else { return nil }
        let scaleX = pixelSide / extent.width
        let scaleY = pixelSide / extent.height
        let scaled = colored.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: pixelSide, height: pixelSide))
    }
}

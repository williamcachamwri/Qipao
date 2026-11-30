import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// 渲染高容错超椭圆定位眼与中心气泡音徽标的矢量二维码绘制器
public enum QipaoQRCodeRenderer {
    public static func makeImage(
        from payload: String,
        pixelSide: CGFloat = 640,
        embedsBrandMark: Bool = true
    ) -> NSImage? {
        guard !payload.isEmpty, pixelSide >= 64 else { return nil }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "H"

        guard let rawCI = filter.outputImage else { return nil }
        let integral = rawCI.extent.integral
        let gridW = Int(integral.width)
        let gridH = Int(integral.height)
        guard gridW > 10, gridH == gridW else { return nil }

        // 从系统滤镜提取每模块单像素亮度矩阵
        var pixels = [UInt8](repeating: 255, count: gridW * gridH * 4)
        let ciContext = CIContext(options: [.useSoftwareRenderer: true])
        ciContext.render(
            rawCI,
            toBitmap: &pixels,
            rowBytes: gridW * 4,
            bounds: integral,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )

        func rawDark(_ col: Int, _ row: Int) -> Bool {
            let idx = (row * gridW + col) * 4
            return pixels[idx] < 128
        }

        // 裁掉滤镜自带静区使左上角对齐零号模块
        var minCol = gridW, maxCol = -1, minRow = gridH, maxRow = -1
        for r in 0..<gridH {
            for c in 0..<gridW where rawDark(c, r) {
                if c < minCol { minCol = c }
                if c > maxCol { maxCol = c }
                if r < minRow { minRow = r }
                if r > maxRow { maxRow = r }
            }
        }
        guard maxCol > minCol, maxRow > minRow else { return nil }
        let moduleCount = max(maxCol - minCol + 1, maxRow - minRow + 1)

        func isDarkModule(_ col: Int, _ row: Int) -> Bool {
            let c = minCol + col
            let r = minRow + row
            guard (0..<gridW).contains(c), (0..<gridH).contains(r) else { return false }
            return rawDark(c, r)
        }

        func isFinderModule(_ col: Int, _ row: Int) -> Bool {
            if col < 7 && row < 7 { return true }
            if col >= moduleCount - 7 && row < 7 { return true }
            if col < 7 && row >= moduleCount - 7 { return true }
            return false
        }

        let bitmapSide = Int(pixelSide.rounded())
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: bitmapSide,
                  height: bitmapSide,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        // 翻转画布为左上角原点的自上而下坐标系
        ctx.translateBy(x: 0, y: CGFloat(bitmapSide))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let side = CGFloat(bitmapSide)
        let inkColor = CGColor(srgbRed: 0.043, green: 0.047, blue: 0.059, alpha: 1.0) // 深曜石前景墨色
        let paperColor = CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

        ctx.setFillColor(paperColor)
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))

        let quietModules: CGFloat = 2.0
        let totalUnits = CGFloat(moduleCount) + quietModules * 2.0
        let mod = side / totalUnits
        let origin = quietModules * mod
        let qrSpan = CGFloat(moduleCount) * mod

        // 预留中心徽标镂空区并控制在最高容错阈值以内
        let emblemSide = embedsBrandMark ? qrSpan * 0.205 : 0
        let clearHalf = emblemSide * 0.56
        let centerPt = CGPoint(x: side * 0.5, y: side * 0.5)

        // 将非定位区数据模块绘制为微圆角曜石矩阵点
        ctx.setFillColor(inkColor)
        let dotInset = mod * 0.045
        let dotRadius = mod * 0.26
        for row in 0..<moduleCount {
            for col in 0..<moduleCount {
                guard !isFinderModule(col, row), isDarkModule(col, row) else { continue }
                let rect = CGRect(
                    x: origin + CGFloat(col) * mod + dotInset,
                    y: origin + CGFloat(row) * mod + dotInset,
                    width: mod - dotInset * 2,
                    height: mod - dotInset * 2
                )
                if embedsBrandMark {
                    let dx = abs(rect.midX - centerPt.x)
                    let dy = abs(rect.midY - centerPt.y)
                    if dx < clearHalf && dy < clearHalf {
                        continue
                    }
                }
                let path = CGPath(
                    roundedRect: rect,
                    cornerWidth: dotRadius,
                    cornerHeight: dotRadius,
                    transform: nil
                )
                ctx.addPath(path)
                ctx.fillPath()
            }
        }

        // 绘制三个七乘七超椭圆外环加三乘三实心内核定位眼
        let finderOrigins = [
            (0, 0),
            (moduleCount - 7, 0),
            (0, moduleCount - 7)
        ]
        for (fc, fr) in finderOrigins {
            let outerRect = CGRect(
                x: origin + CGFloat(fc) * mod,
                y: origin + CGFloat(fr) * mod,
                width: 7.0 * mod,
                height: 7.0 * mod
            )
            let innerCutout = outerRect.insetBy(dx: mod, dy: mod)
            let coreRect = outerRect.insetBy(dx: 2.0 * mod, dy: 2.0 * mod)

            let ringPath = CGMutablePath()
            ringPath.addRoundedRect(in: outerRect, cornerWidth: mod * 1.75, cornerHeight: mod * 1.75)
            ringPath.addRoundedRect(in: innerCutout, cornerWidth: mod * 1.05, cornerHeight: mod * 1.05)
            ctx.setFillColor(inkColor)
            ctx.addPath(ringPath)
            ctx.fillPath(using: .evenOdd)

            let corePath = CGPath(
                roundedRect: coreRect,
                cornerWidth: mod * 0.85,
                cornerHeight: mod * 0.85,
                transform: nil
            )
            ctx.addPath(corePath)
            ctx.fillPath()
        }

        // 在中心安全区绘制无缝超椭圆品牌徽标
        if embedsBrandMark {
            let badgeRect = CGRect(
                x: centerPt.x - emblemSide * 0.5,
                y: centerPt.y - emblemSide * 0.5,
                width: emblemSide,
                height: emblemSide
            )
            let haloRect = badgeRect.insetBy(dx: -mod * 0.42, dy: -mod * 0.42)
            let haloRadius = haloRect.width * 0.25
            ctx.setFillColor(paperColor)
            ctx.addPath(CGPath(roundedRect: haloRect, cornerWidth: haloRadius, cornerHeight: haloRadius, transform: nil))
            ctx.fillPath()

            let badgeRadius = badgeRect.width * 0.235
            let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: badgeRadius, cornerHeight: badgeRadius, transform: nil)
            ctx.setFillColor(paperColor)
            ctx.addPath(badgePath)
            ctx.fillPath()

            drawQipaoBrandMark(in: ctx, rect: badgeRect, cornerRadius: badgeRadius, fallbackColor: inkColor)

            ctx.setStrokeColor(CGColor(srgbRed: 0.043, green: 0.047, blue: 0.059, alpha: 0.12))
            ctx.setLineWidth(max(1.0, side * 0.0022))
            ctx.addPath(badgePath)
            ctx.strokePath()
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: pixelSide, height: pixelSide))
    }

    private static func loadCanonicalBrandCGImage() -> CGImage? {
        if let bundled = Bundle.main.image(forResource: "QipaoMark") ?? NSImage(named: "QipaoMark") {
            var r = CGRect(origin: .zero, size: bundled.size)
            if let cg = bundled.cgImage(forProposedRect: &r, context: nil, hints: nil) {
                return cg
            }
        }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // 定位认证源码目录
            .deletingLastPathComponent() // 定位核心模块目录
            .deletingLastPathComponent() // 定位源码根目录
            .deletingLastPathComponent() // 定位核心包目录
            .deletingLastPathComponent() // 定位本地包集合目录
            .deletingLastPathComponent() // 定位仓库根目录
        let candidates = [
            repoRoot.appendingPathComponent("Shared/Assets.xcassets/QipaoMark.imageset/qipao-mark.png").path,
            repoRoot.appendingPathComponent("Docs/qipao.png").path
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            if let img = NSImage(contentsOfFile: path) {
                var r = CGRect(origin: .zero, size: img.size)
                if let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil) {
                    return cg
                }
            }
        }
        return nil
    }

    /// 将气泡音品牌图标裁剪为连续超椭圆并绘制到画布
    public static func drawQipaoBrandMark(
        in ctx: CGContext,
        rect: CGRect,
        cornerRadius: CGFloat,
        fallbackColor: CGColor
    ) {
        if let cg = loadCanonicalBrandCGImage() {
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
            ctx.clip()
            // 局部翻转坐标系以在自上而下画布中正立绘制位图
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(origin: .zero, size: rect.size))
            ctx.restoreGState()
            return
        }

        // 图标资源缺失时使用纯矢量图形回退绘制
        ctx.saveGState()
        ctx.setFillColor(fallbackColor)
        ctx.fillEllipse(in: rect.insetBy(dx: rect.width * 0.18, dy: rect.height * 0.18))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillEllipse(in: rect.insetBy(dx: rect.width * 0.38, dy: rect.height * 0.38))
        ctx.restoreGState()
    }
}

#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a pure, minimalist Apple-native Light Mode Retina DMG background (@1x 600x360, @2x 1200x720).
// Matches a 600x388 Finder window frame (388 - 28pt titlebar = 360pt content view) 1:1 with zero scrollbars.
// Zero rings, zero dashed circles, zero HUD borders, zero marketing slogans — pure Light Mode alabaster
// (#F5F5F7 -> #EEEEF1) with a single crisp geometric arrow between 气泡音.app and Applications.

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/qipao-dmg-bg"
try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let logicalW: CGFloat = 600
let logicalH: CGFloat = 360

func renderPNG(scale: Int, to path: String) throws {
    let pw = Int(logicalW) * scale
    let ph = Int(logicalH) * scale
    guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: pw,
              height: ph,
              bitsPerComponent: 8,
              bytesPerRow: pw * 4,
              space: cs,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        throw NSError(domain: "DMGRender", code: 1)
    }

    ctx.translateBy(x: 0, y: CGFloat(ph))
    ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)

    // 1. Apple canonical Light Mode surface (#F5F5F7 top -> #EEEEF1 bottom)
    if let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(srgbRed: 0.961, green: 0.961, blue: 0.969, alpha: 1.0),
            CGColor(srgbRed: 0.933, green: 0.933, blue: 0.945, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: logicalW * 0.5, y: 0),
            end: CGPoint(x: logicalW * 0.5, y: logicalH),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // 2. Single minimal geometric arrow centered at (300, 170) on the icon axis
    let cx = logicalW * 0.5
    let cy: CGFloat = 170
    let halfShaft: CGFloat = 11.0
    let headSize: CGFloat = 6.5

    ctx.setStrokeColor(CGColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 0.32))
    ctx.setLineWidth(2.0)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    ctx.move(to: CGPoint(x: cx - halfShaft, y: cy))
    ctx.addLine(to: CGPoint(x: cx + halfShaft, y: cy))
    ctx.move(to: CGPoint(x: cx + halfShaft - headSize, y: cy - headSize))
    ctx.addLine(to: CGPoint(x: cx + halfShaft, y: cy))
    ctx.addLine(to: CGPoint(x: cx + halfShaft - headSize, y: cy + headSize))
    ctx.strokePath()

    guard let cgImg = ctx.makeImage() else {
        throw NSError(domain: "DMGRender", code: 2)
    }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    rep.size = NSSize(width: logicalW, height: logicalH)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "DMGRender", code: 3)
    }
    try png.write(to: URL(fileURLWithPath: path), options: .atomic)
}

let png1x = "\(outDir)/background.png"
let png2x = "\(outDir)/background@2x.png"
let tiffOut = "\(outDir)/background.tiff"

try renderPNG(scale: 1, to: png1x)
try renderPNG(scale: 2, to: png2x)

let tiffProc = Process()
tiffProc.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
tiffProc.arguments = ["-cathidpicheck", png1x, png2x, "-out", tiffOut]
try tiffProc.run()
tiffProc.waitUntilExit()
guard tiffProc.terminationStatus == 0 else {
    throw NSError(domain: "DMGRender", code: Int(tiffProc.terminationStatus))
}
print("Rendered minimalist Light Mode Retina DMG background -> \(tiffOut)")

import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import SwiftUI
import TelegramDesignSystem

/// Perceptual multi-color cover palette powering Qipao's Apple Music living fluid Now Playing canvas,
/// cover shadow bloom, detail screen tinting, and the floating Liquid Glass mini-player ambient wash.
/// Preserves 100% source compatibility with `ArtworkAccentColorProvider` (`backgroundRGB`, `prefersDarkAppearance`).
struct ArtworkDetailPalette: Equatable, Sendable {
    /// Primary surface background, in sRGB components 0…1.
    let backgroundRGB: SIMD3<Double>
    /// Whether the interface this palette dresses should read as dark.
    let prefersDarkAppearance: Bool

    /// Dominant vibrant hue extracted from the cover (gently boosted when cover is desaturated, brightness-clamped).
    let dominantVibrantRGB: SIMD3<Double>
    /// Secondary harmonic or contrasting accent hue from the cover.
    let secondaryAccentRGB: SIMD3<Double>
    /// Tertiary mid-tone color lobe for multi-lobe fluid depth.
    let tertiaryBloomRGB: SIMD3<Double>
    /// Deep hue-tinted shadow base (`L ≈ 0.05…0.10`) so dark regions carry cover warmth/coolness instead of flat grey.
    let deepShadowRGB: SIMD3<Double>
    /// Warm/cool luminous silk highlight lobe (`L ≤ 0.44`) keeping white lyrics & Liquid Glass ultra-legible.
    let luminousHighlightRGB: SIMD3<Double>
    /// Saturated ambient glow used for Now Playing artwork bloom and Bottom Mini-Player glass tint.
    let ambientGlowRGB: SIMD3<Double>

    init(
        backgroundRGB: SIMD3<Double>,
        prefersDarkAppearance: Bool,
        dominantVibrantRGB: SIMD3<Double>? = nil,
        secondaryAccentRGB: SIMD3<Double>? = nil,
        tertiaryBloomRGB: SIMD3<Double>? = nil,
        deepShadowRGB: SIMD3<Double>? = nil,
        luminousHighlightRGB: SIMD3<Double>? = nil,
        ambientGlowRGB: SIMD3<Double>? = nil
    ) {
        self.backgroundRGB = backgroundRGB
        self.prefersDarkAppearance = prefersDarkAppearance

        let derived = ArtworkFluidColorMath.deriveFluidStops(fromAverage: backgroundRGB)
        self.dominantVibrantRGB = dominantVibrantRGB ?? derived.dominant
        self.secondaryAccentRGB = secondaryAccentRGB ?? derived.secondary
        self.tertiaryBloomRGB = tertiaryBloomRGB ?? derived.tertiary
        self.deepShadowRGB = deepShadowRGB ?? derived.deepShadow
        self.luminousHighlightRGB = luminousHighlightRGB ?? derived.highlight
        self.ambientGlowRGB = ambientGlowRGB ?? derived.ambientGlow
    }

    /// What a screen wears when there is nothing to read: a calm atmospheric obsidian/slate fluid palette.
    static func fallback(prefersDarkAppearance: Bool) -> Self {
        let baseScalar = prefersDarkAppearance
            ? MusicArtworkPalette.fallbackDark
            : MusicArtworkPalette.fallbackLight
        return Self(
            backgroundRGB: SIMD3<Double>(repeating: baseScalar),
            prefersDarkAppearance: prefersDarkAppearance,
            dominantVibrantRGB: SIMD3<Double>(0.20, 0.16, 0.34),
            secondaryAccentRGB: SIMD3<Double>(0.11, 0.24, 0.38),
            tertiaryBloomRGB: SIMD3<Double>(0.28, 0.13, 0.26),
            deepShadowRGB: SIMD3<Double>(0.055, 0.058, 0.082),
            luminousHighlightRGB: SIMD3<Double>(0.26, 0.22, 0.40),
            ambientGlowRGB: SIMD3<Double>(0.30, 0.22, 0.48)
        )
    }

    static let nowPlayingDefault = Self.fallback(prefersDarkAppearance: true)

    var colorScheme: ColorScheme {
        prefersDarkAppearance ? .dark : .light
    }

    var backgroundColor: Color {
        Self.makeColor(backgroundRGB)
    }

    var dominantColor: Color {
        Self.makeColor(dominantVibrantRGB)
    }

    var secondaryColor: Color {
        Self.makeColor(secondaryAccentRGB)
    }

    var tertiaryColor: Color {
        Self.makeColor(tertiaryBloomRGB)
    }

    var deepShadowColor: Color {
        Self.makeColor(deepShadowRGB)
    }

    var luminousHighlightColor: Color {
        Self.makeColor(luminousHighlightRGB)
    }

    var ambientGlowColor: Color {
        Self.makeColor(ambientGlowRGB)
    }

    /// 16 perceptually balanced colors arranged for a `4×4` `SwiftUI.MeshGradient` so adjacent vertices
    /// weave dominant, secondary, tertiary, highlight, and deep-shadow stops like Apple Music silk.
    var fluidMeshColors: [Color] {
        let s = deepShadowRGB
        let d = dominantVibrantRGB
        let a = secondaryAccentRGB
        let t = tertiaryBloomRGB
        let h = luminousHighlightRGB

        let mixSD = ArtworkFluidColorMath.mix(s, d, t: 0.58)
        let mixSA = ArtworkFluidColorMath.mix(s, a, t: 0.54)
        let mixDT = ArtworkFluidColorMath.mix(d, t, t: 0.50)
        let mixAH = ArtworkFluidColorMath.mix(a, h, t: 0.52)
        let mixTD = ArtworkFluidColorMath.mix(t, s, t: 0.42)
        let bottomAnchor = ArtworkFluidColorMath.mix(s, t, t: 0.30)

        let stops: [SIMD3<Double>] = [
            // Row 0 (top atmospheric rim)
            mixSD, d, mixAH, mixSA,
            // Row 1 (upper luminous silk band)
            d, h, a, mixDT,
            // Row 2 (lower rich bloom band)
            t, mixDT, d, a,
            // Row 3 (grounded shadow base for bottom controls legibility)
            s, mixTD, bottomAnchor, s,
        ]
        return stops.map(Self.makeColor)
    }

    private static func makeColor(_ rgb: SIMD3<Double>) -> Color {
        Color(red: rgb.x, green: rgb.y, blue: rgb.z)
    }
}

/// The palette and the picture a backdrop is drawn from, computed together because both read the
/// same downsampled bitmap.
struct ArtworkDetailAssets: Sendable {
    let palette: ArtworkDetailPalette
    /// Already blurred at the reference's own 160 px, so a screen can scale it to fill without a live
    /// filter chasing the scroll.
    let blurredBackdrop: CGImage?

    static func fallback(prefersDarkAppearance: Bool) -> Self {
        Self(palette: .fallback(prefersDarkAppearance: prefersDarkAppearance), blurredBackdrop: nil)
    }
}

// MARK: - Perceptual Multi-Color Extractor (HSV / Luminance Clamped for Legibility)

enum ArtworkFluidColorMath {
    struct FluidStops: Sendable {
        let dominant: SIMD3<Double>
        let secondary: SIMD3<Double>
        let tertiary: SIMD3<Double>
        let deepShadow: SIMD3<Double>
        let highlight: SIMD3<Double>
        let ambientGlow: SIMD3<Double>
    }

    struct HSBSample: Sendable {
        var h: Double // 0..<1
        var s: Double // 0...1
        var b: Double // 0...1
        var rgb: SIMD3<Double>
        var quadrant: Int // 0..3
    }

    static func relativeLuminance(_ c: SIMD3<Double>) -> Double {
        c.x * MusicArtworkPalette.luminanceRed
            + c.y * MusicArtworkPalette.luminanceGreen
            + c.z * MusicArtworkPalette.luminanceBlue
    }

    static func clamped(_ c: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3<Double>(
            min(max(c.x, 0), 1),
            min(max(c.y, 0), 1),
            min(max(c.z, 0), 1)
        )
    }

    static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, t: Double) -> SIMD3<Double> {
        let k = min(max(t, 0), 1)
        return clamped(a * (1 - k) + b * k)
    }

    static func rgbToHSB(_ c: SIMD3<Double>) -> (h: Double, s: Double, b: Double) {
        let r = min(max(c.x, 0), 1)
        let g = min(max(c.y, 0), 1)
        let b = min(max(c.z, 0), 1)
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        let sat = maxC > 0.0001 ? (delta / maxC) : 0
        var hue = 0.0
        if delta > 0.0001 {
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                hue = ((b - r) / delta) + 2
            } else {
                hue = ((r - g) / delta) + 4
            }
            hue /= 6.0
            if hue < 0 { hue += 1.0 }
        }
        return (hue, sat, maxC)
    }

    static func hsbToRGB(h: Double, s: Double, b: Double) -> SIMD3<Double> {
        let wrappedH = ((h.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let sat = min(max(s, 0), 1)
        let bri = min(max(b, 0), 1)
        if sat <= 0.0001 {
            return SIMD3<Double>(repeating: bri)
        }
        let sector = wrappedH * 6.0
        let i = Int(floor(sector))
        let f = sector - Double(i)
        let p = bri * (1.0 - sat)
        let q = bri * (1.0 - sat * f)
        let t = bri * (1.0 - sat * (1.0 - f))
        switch i % 6 {
        case 0: return SIMD3<Double>(bri, t, p)
        case 1: return SIMD3<Double>(q, bri, p)
        case 2: return SIMD3<Double>(p, bri, t)
        case 3: return SIMD3<Double>(p, q, bri)
        case 4: return SIMD3<Double>(t, p, bri)
        default: return SIMD3<Double>(bri, p, q)
        }
    }

    static func hueDistance(_ h1: Double, _ h2: Double) -> Double {
        let diff = abs(h1 - h2)
        return min(diff, 1.0 - diff)
    }

    /// Gently boosts desaturated covers while clamping peak perceptual luminance so white lyrics
    /// and Liquid Glass capsules always remain razor-sharp without neon blowout.
    static func tuneFluidStop(
        hue: Double,
        saturation: Double,
        brightness: Double,
        minSaturation: Double,
        maxSaturation: Double = 0.86,
        minBrightness: Double,
        maxBrightness: Double,
        maxLuminance: Double
    ) -> SIMD3<Double> {
        let boostedS: Double
        if saturation < 0.08 {
            boostedS = minSaturation
        } else if saturation < 0.32 {
            boostedS = max(minSaturation, saturation * 1.42)
        } else {
            boostedS = min(maxSaturation, saturation * 1.12)
        }
        let targetB = min(max(brightness, minBrightness), maxBrightness)
        var rgb = hsbToRGB(h: hue, s: boostedS, b: targetB)
        let lum = relativeLuminance(rgb)
        if lum > maxLuminance, lum > 0.001 {
            let scale = maxLuminance / lum
            rgb *= scale
        }
        return clamped(rgb)
    }

    static func deriveFluidStops(fromAverage avg: SIMD3<Double>) -> FluidStops {
        let hsb = rgbToHSB(avg)
        let baseHue = hsb.s < 0.06 ? 0.68 : hsb.h
        let dom = tuneFluidStop(
            hue: baseHue,
            saturation: hsb.s,
            brightness: max(hsb.b, 0.42),
            minSaturation: 0.28,
            minBrightness: 0.28,
            maxBrightness: 0.56,
            maxLuminance: 0.34
        )
        let sec = tuneFluidStop(
            hue: baseHue + 0.095,
            saturation: hsb.s * 0.95,
            brightness: max(hsb.b * 0.92, 0.36),
            minSaturation: 0.24,
            minBrightness: 0.24,
            maxBrightness: 0.50,
            maxLuminance: 0.30
        )
        let ter = tuneFluidStop(
            hue: baseHue - 0.085,
            saturation: hsb.s * 0.90,
            brightness: max(hsb.b * 0.85, 0.32),
            minSaturation: 0.22,
            minBrightness: 0.20,
            maxBrightness: 0.46,
            maxLuminance: 0.28
        )
        let shadow = hsbToRGB(
            h: baseHue,
            s: min(max(hsb.s * 0.72, 0.18), 0.58),
            b: 0.10
        )
        let highlight = tuneFluidStop(
            hue: baseHue + 0.04,
            saturation: hsb.s * 0.88,
            brightness: max(hsb.b * 1.15, 0.48),
            minSaturation: 0.24,
            maxSaturation: 0.78,
            minBrightness: 0.34,
            maxBrightness: 0.62,
            maxLuminance: 0.38
        )
        let glow = tuneFluidStop(
            hue: baseHue,
            saturation: max(hsb.s, 0.36),
            brightness: max(hsb.b * 1.18, 0.56),
            minSaturation: 0.34,
            maxSaturation: 0.88,
            minBrightness: 0.42,
            maxBrightness: 0.72,
            maxLuminance: 0.46
        )
        return FluidStops(
            dominant: dom,
            secondary: sec,
            tertiary: ter,
            deepShadow: clamped(shadow),
            highlight: highlight,
            ambientGlow: glow
        )
    }

    /// Extracts a 6-color perceptual Apple Music palette from a `12×12` sRGB sample grid.
    static func extractFluidStops(from cgImage: CGImage) -> (average: SIMD3<Double>, stops: FluidStops) {
        let side = 12
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            let fallbackAvg = SIMD3<Double>(repeating: MusicArtworkPalette.fallbackDark)
            return (fallbackAvg, deriveFluidStops(fromAverage: fallbackAvg))
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var samples: [HSBSample] = []
        samples.reserveCapacity(side * side)
        var sumRGB = SIMD3<Double>.zero

        for y in 0..<side {
            for x in 0..<side {
                let offset = (y * side + x) * 4
                let r = Double(bytes[offset]) / 255.0
                let g = Double(bytes[offset + 1]) / 255.0
                let b = Double(bytes[offset + 2]) / 255.0
                let rgb = SIMD3<Double>(r, g, b)
                sumRGB += rgb
                let hsb = rgbToHSB(rgb)
                let quad = (y >= side / 2 ? 2 : 0) + (x >= side / 2 ? 1 : 0)
                samples.append(HSBSample(h: hsb.h, s: hsb.s, b: hsb.b, rgb: rgb, quadrant: quad))
            }
        }

        let avg = sumRGB / Double(side * side)
        let avgHSB = rgbToHSB(avg)

        // Score 12 hue buckets (30° each) weighted by chroma & mid-tone perceptual presence
        let bucketCount = 12
        var bucketWeight = [Double](repeating: 0, count: bucketCount)
        var bucketHueX = [Double](repeating: 0, count: bucketCount)
        var bucketHueY = [Double](repeating: 0, count: bucketCount)
        var bucketSat = [Double](repeating: 0, count: bucketCount)
        var bucketBri = [Double](repeating: 0, count: bucketCount)

        var brightestChromatic: HSBSample?
        var brightestScore = -1.0

        for sample in samples {
            let midToneBell = 1.0 - abs(sample.b - 0.56) * 1.15
            let weight = pow(max(sample.s, 0.04), 1.35) * max(midToneBell, 0.18) * max(sample.b, 0.08)
            let bIdx = min(bucketCount - 1, max(0, Int(sample.h * Double(bucketCount))))
            bucketWeight[bIdx] += weight
            let angle = sample.h * 2.0 * .pi
            bucketHueX[bIdx] += cos(angle) * weight
            bucketHueY[bIdx] += sin(angle) * weight
            bucketSat[bIdx] += sample.s * weight
            bucketBri[bIdx] += sample.b * weight

            let highlightScore = (0.35 + sample.s * 0.65) * min(sample.b, 0.92)
            if highlightScore > brightestScore && sample.b > 0.18 {
                brightestScore = highlightScore
                brightestChromatic = sample
            }
        }

        let sortedBuckets = (0..<bucketCount).sorted { bucketWeight[$0] > bucketWeight[$1] }

        func resolvedBucketHSB(_ idx: Int) -> (h: Double, s: Double, b: Double) {
            let w = max(bucketWeight[idx], 0.0001)
            var h = atan2(bucketHueY[idx] / w, bucketHueX[idx] / w) / (2.0 * .pi)
            if h < 0 { h += 1.0 }
            return (h, bucketSat[idx] / w, bucketBri[idx] / w)
        }

        let primaryBucket = sortedBuckets[0]
        let primaryRaw = bucketWeight[primaryBucket] > 0.02
            ? resolvedBucketHSB(primaryBucket)
            : (h: avgHSB.s < 0.06 ? 0.67 : avgHSB.h, s: avgHSB.s, b: max(avgHSB.b, 0.35))

        let isNearMonochrome = primaryRaw.s < 0.10 && avgHSB.s < 0.09
        let domHue = isNearMonochrome ? (avgHSB.b > 0.5 ? 0.61 : 0.68) : primaryRaw.h

        // Pick secondary bucket with meaningful angular hue separation (>= 28°) if present
        var secondaryRaw: (h: Double, s: Double, b: Double)?
        for idx in sortedBuckets.dropFirst() where bucketWeight[idx] > bucketWeight[primaryBucket] * 0.14 {
            let candidate = resolvedBucketHSB(idx)
            if hueDistance(candidate.h, domHue) >= 0.078 {
                secondaryRaw = candidate
                break
            }
        }
        let resolvedSecondary = secondaryRaw ?? (
            h: (domHue + (isNearMonochrome ? 0.08 : 0.105)).truncatingRemainder(dividingBy: 1.0),
            s: max(primaryRaw.s * 0.92, 0.22),
            b: max(primaryRaw.b * 0.92, 0.38)
        )

        // Pick tertiary bucket distinct from both dominant and secondary
        var tertiaryRaw: (h: Double, s: Double, b: Double)?
        for idx in sortedBuckets.dropFirst() where bucketWeight[idx] > bucketWeight[primaryBucket] * 0.08 {
            let candidate = resolvedBucketHSB(idx)
            if hueDistance(candidate.h, domHue) >= 0.065,
               hueDistance(candidate.h, resolvedSecondary.h) >= 0.065 {
                tertiaryRaw = candidate
                break
            }
        }
        let resolvedTertiary = tertiaryRaw ?? (
            h: ((domHue - 0.095) + 1.0).truncatingRemainder(dividingBy: 1.0),
            s: max(primaryRaw.s * 0.86, 0.20),
            b: max(primaryRaw.b * 0.84, 0.34)
        )

        let dominantStop = tuneFluidStop(
            hue: domHue,
            saturation: isNearMonochrome ? 0.26 : primaryRaw.s,
            brightness: max(primaryRaw.b, 0.44),
            minSaturation: isNearMonochrome ? 0.24 : 0.34,
            maxSaturation: 0.86,
            minBrightness: 0.30,
            maxBrightness: 0.60,
            maxLuminance: 0.35
        )
        let secondaryStop = tuneFluidStop(
            hue: resolvedSecondary.h,
            saturation: isNearMonochrome ? 0.22 : resolvedSecondary.s,
            brightness: max(resolvedSecondary.b, 0.40),
            minSaturation: isNearMonochrome ? 0.20 : 0.30,
            maxSaturation: 0.84,
            minBrightness: 0.26,
            maxBrightness: 0.56,
            maxLuminance: 0.32
        )
        let tertiaryStop = tuneFluidStop(
            hue: resolvedTertiary.h,
            saturation: isNearMonochrome ? 0.20 : resolvedTertiary.s,
            brightness: max(resolvedTertiary.b, 0.36),
            minSaturation: isNearMonochrome ? 0.18 : 0.28,
            maxSaturation: 0.80,
            minBrightness: 0.22,
            maxBrightness: 0.50,
            maxLuminance: 0.29
        )

        let shadowStop = hsbToRGB(
            h: domHue,
            s: isNearMonochrome ? 0.22 : min(max(primaryRaw.s * 0.78, 0.26), 0.66),
            b: 0.095
        )

        let hiSource = brightestChromatic
        let hiHue = isNearMonochrome
            ? (domHue + 0.04).truncatingRemainder(dividingBy: 1.0)
            : (hiSource.map { $0.s > 0.12 ? $0.h : domHue } ?? domHue)
        let hiSat = isNearMonochrome ? 0.22 : max(hiSource?.s ?? primaryRaw.s, primaryRaw.s * 0.85)
        let hiBri = max(hiSource?.b ?? primaryRaw.b, 0.52)

        let highlightStop = tuneFluidStop(
            hue: hiHue,
            saturation: hiSat,
            brightness: hiBri,
            minSaturation: isNearMonochrome ? 0.20 : 0.30,
            maxSaturation: 0.80,
            minBrightness: 0.36,
            maxBrightness: 0.66,
            maxLuminance: 0.40
        )

        let ambientGlowStop = tuneFluidStop(
            hue: domHue,
            saturation: isNearMonochrome ? 0.28 : max(primaryRaw.s, 0.42),
            brightness: max(primaryRaw.b * 1.18, 0.60),
            minSaturation: isNearMonochrome ? 0.26 : 0.40,
            maxSaturation: 0.90,
            minBrightness: 0.46,
            maxBrightness: 0.76,
            maxLuminance: 0.48
        )

        let stops = FluidStops(
            dominant: dominantStop,
            secondary: secondaryStop,
            tertiary: tertiaryStop,
            deepShadow: clamped(shadowStop),
            highlight: highlightStop,
            ambientGlow: ambientGlowStop
        )
        return (clamped(avg), stops)
    }
}

/// Fast lock-backed palette cache shared by `DesktopNowPlayingBackdrop`, `DesktopNowPlayingArtwork`,
/// and `DesktopBottomPlayer` so cover bloom & fluid mesh colors resolve with zero main-thread stalls.
final class ArtworkFluidPaletteStore: @unchecked Sendable {
    static let shared = ArtworkFluidPaletteStore()

    private let lock = NSLock()
    private var entries: [String: ArtworkDetailPalette] = [:]
    private var order: [String] = []
    private let capacity = 96

    func cached(for key: String) -> ArtworkDetailPalette? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]
    }

    func store(_ palette: ArtworkDetailPalette, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        if entries[key] == nil {
            order.append(key)
            if order.count > capacity, let oldest = order.first {
                order.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }
        entries[key] = palette
    }

    func extractAndCache(from cgImage: CGImage, key: String) -> ArtworkDetailPalette {
        if let hit = cached(for: key) { return hit }
        let extracted = ArtworkFluidColorMath.extractFluidStops(from: cgImage)
        let avg = extracted.average
        let prefersDark = ArtworkFluidColorMath.relativeLuminance(avg) < MusicArtworkPalette.darkLuminanceThreshold
        let background: SIMD3<Double>
        if prefersDark {
            background = avg * MusicArtworkPalette.darkMix
                + SIMD3<Double>(repeating: MusicArtworkPalette.darkLift) * (1 - MusicArtworkPalette.darkMix)
        } else {
            background = avg * MusicArtworkPalette.lightMix
                + SIMD3<Double>(repeating: MusicArtworkPalette.lightLift) * (1 - MusicArtworkPalette.lightMix)
        }
        let palette = ArtworkDetailPalette(
            backgroundRGB: ArtworkFluidColorMath.clamped(background),
            prefersDarkAppearance: prefersDark,
            dominantVibrantRGB: extracted.stops.dominant,
            secondaryAccentRGB: extracted.stops.secondary,
            tertiaryBloomRGB: extracted.stops.tertiary,
            deepShadowRGB: extracted.stops.deepShadow,
            luminousHighlightRGB: extracted.stops.highlight,
            ambientGlowRGB: extracted.stops.ambientGlow
        )
        store(palette, for: key)
        return palette
    }
}

/// A cover's palette, read the way MeloX reads one. The reference downloads a 160 px version of the
/// artwork to do it (`:159-173`); this starts from the decoded bitmap already held and never touches the
/// network. GPU-side work during a scrolling list, hence the actor.
actor ArtworkPaletteProvider {
    static let shared = ArtworkPaletteProvider()

    private nonisolated static let cache = ArtworkPaletteCache()

    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A cover already read, without waiting on the actor. A detail screen seeds its palette from this at
    /// init so the colours are right from the zoom transition's first frame, not 350 ms into it
    /// (`PlaylistDetailView.swift:42-53`).
    nonisolated static func cached(forKey key: String) -> ArtworkDetailAssets? {
        cache.assets(forKey: key)
    }

    /// The palette and blurred backdrop for one cover. `key` names the picture, and a cover the user
    /// replaced is a different key, so nothing needs invalidating.
    func assets(from source: CGImage?, key: String,
                fallbackPrefersDarkAppearance: Bool) -> ArtworkDetailAssets {
        guard let source else {
            return .fallback(prefersDarkAppearance: fallbackPrefersDarkAppearance)
        }
        if let held = Self.cache.assets(forKey: key) { return held }

        let prepared = downsampled(CIImage(cgImage: source))
        let fluidPalette = ArtworkFluidPaletteStore.shared.extractAndCache(from: source, key: key)
        let avg = averageColor(of: prepared)
        let basePalette = makePalette(from: avg, fluidSource: fluidPalette)
        let assets = ArtworkDetailAssets(
            palette: basePalette,
            blurredBackdrop: makeBlurredBackdrop(from: prepared)
        )
        Self.cache.insert(assets, forKey: key)
        return assets
    }

    /// To 160 px on the longest side, which is what the reference reads and blurs (`:175-185`).
    private func downsampled(_ image: CIImage) -> CIImage {
        let maximumDimension = max(image.extent.width, image.extent.height)
        guard maximumDimension > MusicArtworkPalette.sourceMaxSide else { return image }

        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(MusicArtworkPalette.sourceMaxSide / maximumDimension)
        filter.aspectRatio = 1
        return filter.outputImage ?? image
    }

    /// `:187-204` — clamped at the edges so the blur has something to sample past the border, then cropped
    /// back to the picture's own extent.
    private func makeBlurredBackdrop(from image: CIImage) -> CGImage? {
        let extent = image.extent.integral
        guard !extent.isEmpty, !extent.isInfinite else { return nil }

        let filter = CIFilter.gaussianBlur()
        filter.inputImage = image.clampedToExtent()
        filter.radius = Float(MusicArtworkPalette.blurRadius)
        guard let output = filter.outputImage?.cropped(to: extent) else { return nil }

        return context.createCGImage(output, from: extent, format: .RGBA8, colorSpace: colorSpace)
    }

    /// One `areaAverage` down to a single pixel, read back as bytes (`:206-237`).
    private func averageColor(of image: CIImage) -> SIMD3<Double> {
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = image.extent
        guard let output = filter.outputImage else {
            return SIMD3<Double>(repeating: MusicArtworkPalette.fallbackLight)
        }

        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: colorSpace)
        return SIMD3<Double>(Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }

    /// `:273-291` — the luminance picks the appearance, and the background is the average pulled
    /// toward black or toward white so text laid over it keeps its contrast either way.
    private func makePalette(from source: SIMD3<Double>, fluidSource: ArtworkDetailPalette) -> ArtworkDetailPalette {
        let prefersDark = relativeLuminance(source) < MusicArtworkPalette.darkLuminanceThreshold
        let background: SIMD3<Double>
        if prefersDark {
            background = source * MusicArtworkPalette.darkMix
                + SIMD3<Double>(repeating: MusicArtworkPalette.darkLift) * (1 - MusicArtworkPalette.darkMix)
        } else {
            background = source * MusicArtworkPalette.lightMix
                + SIMD3<Double>(repeating: MusicArtworkPalette.lightLift) * (1 - MusicArtworkPalette.lightMix)
        }
        return ArtworkDetailPalette(
            backgroundRGB: clamped(background),
            prefersDarkAppearance: prefersDark,
            dominantVibrantRGB: fluidSource.dominantVibrantRGB,
            secondaryAccentRGB: fluidSource.secondaryAccentRGB,
            tertiaryBloomRGB: fluidSource.tertiaryBloomRGB,
            deepShadowRGB: fluidSource.deepShadowRGB,
            luminousHighlightRGB: fluidSource.luminousHighlightRGB,
            ambientGlowRGB: fluidSource.ambientGlowRGB
        )
    }

    private func relativeLuminance(_ color: SIMD3<Double>) -> Double {
        ArtworkFluidColorMath.relativeLuminance(color)
    }

    private func clamped(_ color: SIMD3<Double>) -> SIMD3<Double> {
        ArtworkFluidColorMath.clamped(color)
    }
}

/// The read results, kept by the picture's own name: 80 covers, 12 MB, costed by the blurred
/// bitmap's bytes (`ArtworkAccentColorProvider.swift:45-71`).
private nonisolated final class ArtworkPaletteCache: @unchecked Sendable {
    private final class Box: NSObject {
        let assets: ArtworkDetailAssets

        init(_ assets: ArtworkDetailAssets) {
            self.assets = assets
        }
    }

    private let storage = NSCache<NSString, Box>()

    init() {
        storage.countLimit = MusicArtworkPalette.cacheCount
        storage.totalCostLimit = MusicArtworkPalette.cacheBytes
    }

    func assets(forKey key: String) -> ArtworkDetailAssets? {
        storage.object(forKey: key as NSString)?.assets
    }

    func insert(_ assets: ArtworkDetailAssets, forKey key: String) {
        let cost = assets.blurredBackdrop.map { $0.width * $0.height * 4 } ?? 0
        storage.setObject(Box(assets), forKey: key as NSString, cost: cost)
    }

    func removeAll() {
        storage.removeAllObjects()
    }
}

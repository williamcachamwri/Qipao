import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import QipaoLyrics
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

// MARK: - Poster Aspect Ratios (`9:16` Story Default + `4:5` + `1:1`)

enum LyricPosterAspect: String, CaseIterable, Identifiable {
    case story = "9:16"
    case editorial = "4:5"
    case square = "1:1"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .story: tr("9:16 竖版")
        case .editorial: tr("4:5 画报")
        case .square: tr("1:1 方形")
        }
    }

    var canvasSize: CGSize {
        switch self {
        case .story: CGSize(width: 360, height: 640)
        case .editorial: CGSize(width: 400, height: 500)
        case .square: CGSize(width: 440, height: 440)
        }
    }

    var exportPixelLabel: String {
        let s = canvasSize
        return "\(Int(s.width * 3)) × \(Int(s.height * 3))"
    }
}

struct LyricPosterExcerptLine: Identifiable, Equatable {
    let id: Int
    let timeSeconds: TimeInterval
    let primary: String
    let translation: String?
}

// MARK: - CoreImage Velvety Artwork Color-Field Backdrop Generator

private enum PosterBackdropRenderer {
    struct Assets {
        var backdropImage: NSImage?
        var cardTintRGB: (Double, Double, Double)

        static let fallback = Assets(backdropImage: nil, cardTintRGB: (0.20, 0.12, 0.19))
    }

    private static let ciContext: CIContext = {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: srgb,
            .outputColorSpace: srgb
        ])
    }()

    /// Synthesizes an Apple Music–style multi-lobe organic blurred artwork mesh (`CIGaussianBlur` + tonal balance)
    /// so both live preview and `@3x` `ImageRenderer` export look silky, deep, and zero-banding.
    static func render(from source: NSImage?) -> Assets {
        guard let source,
              let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .fallback
        }

        let avg = sampleAverageRGB(cg)

        // Compose a rich 540x960 canvas with 3 offset/rotated cover crops so color blobs flow organically across 9:16
        let w = 540
        let h = 960
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let bmp = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return Assets(backdropImage: nil, cardTintRGB: avg)
        }

        bmp.interpolationQuality = .high
        bmp.setFillColor(CGColor(red: avg.0 * 0.45, green: avg.1 * 0.45, blue: avg.2 * 0.48, alpha: 1.0))
        bmp.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Clean centered aspect-fill cover image (no scrambled rotated lobes, preserving natural cover composition)
        let srcW = CGFloat(max(cg.width, 1))
        let srcH = CGFloat(max(cg.height, 1))
        let scale = max(CGFloat(w) / srcW, CGFloat(h) / srcH) * 1.06
        let drawW = srcW * scale
        let drawH = srcH * scale
        let drawRect = CGRect(
            x: (CGFloat(w) - drawW) * 0.5,
            y: (CGFloat(h) - drawH) * 0.5,
            width: drawW,
            height: drawH
        )
        bmp.draw(cg, in: drawRect)

        guard let composedCG = bmp.makeImage() else {
            return Assets(backdropImage: nil, cardTintRGB: avg)
        }

        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        let ciInput = CIImage(cgImage: composedCG, options: [.colorSpace: cs])

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = ciInput.clampedToExtent()
        blur.radius = 34.0

        guard let blurred = blur.outputImage?.cropped(to: extent),
              let finalCG = ciContext.createCGImage(blurred, from: extent, format: .RGBA8, colorSpace: cs) else {
            return Assets(backdropImage: nil, cardTintRGB: avg)
        }

        return Assets(
            backdropImage: NSImage(cgImage: finalCG, size: NSSize(width: w, height: h)),
            cardTintRGB: avg
        )
    }

    private static func sampleAverageRGB(_ cg: CGImage) -> (Double, Double, Double) {
        let side = 8
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &px,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0.22, 0.13, 0.20)
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var r = 0.0, g = 0.0, b = 0.0
        let count = Double(side * side)
        for i in 0..<(side * side) {
            r += Double(px[i * 4]) / 255.0
            g += Double(px[i * 4 + 1]) / 255.0
            b += Double(px[i * 4 + 2]) / 255.0
        }
        r /= count; g /= count; b /= count
        // Clamp luminance so ultra-white covers still yield rich smoked colored cards
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let scale = lum > 0.58 ? (0.46 / max(lum, 0.01)) : 0.78
        return (
            min(max(r * scale + 0.04, 0.08), 0.48),
            min(max(g * scale + 0.04, 0.07), 0.46),
            min(max(b * scale + 0.05, 0.09), 0.50)
        )
    }
}

// MARK: - Share Lyrics Studio Sheet (Left Pill Line Selector + Right 1:1 Apple Music Card)

struct DesktopLyricPosterStudioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var artwork: CoverArtwork

    let track: any Playable

    @State private var aspect: LyricPosterAspect = .story
    @State private var availableLines: [LyricPosterExcerptLine] = []
    @State private var selectedLineIDs: Set<Int> = []
    @State private var customQuoteText = ""
    @State private var includeTranslation = false
    @State private var isLoadingLyrics = false

    @State private var coverImage: NSImage?
    @State private var backdropAssets: PosterBackdropRenderer.Assets = .fallback

    private var hasTranslations: Bool {
        availableLines.contains { ($0.translation?.isEmpty == false) }
    }

    private var selectedExcerptLines: [LyricPosterExcerptLine] {
        let picked = availableLines.filter { selectedLineIDs.contains($0.id) }
        if !picked.isEmpty { return Array(picked.prefix(5)) }
        let trimmedCustom = customQuoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let split = trimmedCustom
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return split.prefix(5).enumerated().map { idx, text in
                LyricPosterExcerptLine(id: 9000 + idx, timeSeconds: 0, primary: text, translation: nil)
            }
        }
        return [
            LyricPosterExcerptLine(
                id: 9999,
                timeSeconds: track.chorusSegment?.start ?? 0,
                primary: track.displayTitle,
                translation: nil
            )
        ]
    }

    var body: some View {
        let lang = AppLocalization.shared.language

        HStack(spacing: 0) {
            lyricSelectorColumn
                .frame(width: 368)
                .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            previewStage(language: lang)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 920, height: 676)
        .task(id: track.uniqueId) {
            await prepareAssetsAndLyrics()
        }
    }

    // MARK: - Left Column: Apple Music–Style Pill Lyric Line Selector (`5 lines selected`)

    private var lyricSelectorColumn: some View {
        let accentTint = Color(
            red: backdropAssets.cardTintRGB.0,
            green: backdropAssets.cardTintRGB.1,
            blue: backdropAssets.cardTintRGB.2
        )

        return VStack(alignment: .leading, spacing: 0) {
            // Header with mini cover + `"N lines selected"` + close button
            HStack(alignment: .center, spacing: 11) {
                Group {
                    if let coverImage {
                        Image(nsImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.primary.opacity(0.08)
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(.rect(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        selectedLineIDs.isEmpty
                            ? tr("分享歌词海报")
                            : tr("已选 \(selectedLineIDs.count) 行歌词")
                    )
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.primary)

                    Text(tr("点击点选最多 5 行歌词生成海报"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(PlayerGlassCircleButtonStyle(size: 28))
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 14)

            Divider().opacity(0.55)

            // Aspect Ratio & Quick Actions Bar
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Picker("", selection: Binding(
                        get: { aspect },
                        set: { next in
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.06)) {
                                aspect = next
                            }
                        }
                    )) {
                        ForEach(LyricPosterAspect.allCases) { ratio in
                            Text(ratio.label).tag(ratio)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if !availableLines.isEmpty {
                        Button(tr("定位副歌")) {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.80)) {
                                selectDefaultLines()
                            }
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                horizontalPadding: 10,
                                verticalPadding: 4.5
                            )
                        )
                    }
                }

                if hasTranslations {
                    HStack {
                        Toggle(tr("附带翻译歌词"), isOn: $includeTranslation)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))

                        Spacer()

                        if !selectedLineIDs.isEmpty {
                            Button(tr("清空")) {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                                    selectedLineIDs.removeAll()
                                }
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .buttonStyle(
                                PlayerGlassCapsuleButtonStyle(
                                    horizontalPadding: 9,
                                    verticalPadding: 3
                                )
                            )
                        }
                    }
                } else if !selectedLineIDs.isEmpty {
                    HStack {
                        Spacer()
                        Button(tr("清空")) {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                                selectedLineIDs.removeAll()
                            }
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                horizontalPadding: 9,
                                verticalPadding: 3
                            )
                        )
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider().opacity(0.45)

            // Scrollable Rounded Pill Lyric Lines (faithful to Apple Music's lyric line selector)
            ScrollView {
                if isLoadingLyrics {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                } else if availableLines.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("该曲目暂无逐行歌词，可输入自定义寄语或摘句："))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        TextField(tr("输入你想印在海报上的文字（换行分隔）…"), text: $customQuoteText, axis: .vertical)
                            .lineLimit(4...7)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13))
                    }
                    .padding(18)
                } else {
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(availableLines) { item in
                            let picked = selectedLineIDs.contains(item.id)
                            Button {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80)) {
                                    toggleLine(item.id)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.primary)
                                        .font(.system(size: 14, weight: .bold))
                                        .kerning(-0.2)
                                        .foregroundStyle(picked ? .white : .primary.opacity(0.84))
                                        .multilineTextAlignment(.leading)

                                    if includeTranslation, let trans = item.translation, !trans.isEmpty {
                                        Text(trans)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(picked ? .white.opacity(0.78) : .secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 11)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background {
                                    if picked {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [
                                                        accentTint.opacity(0.95),
                                                        accentTint.opacity(0.78)
                                                    ],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(.black.opacity(0.14))
                                            }
                                    }
                                }
                            }
                            .buttonStyle(
                                PlayerGlassRoundedTileButtonStyle(
                                    cornerRadius: 12,
                                    tint: picked ? accentTint : nil,
                                    isSelected: picked
                                )
                            )
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    // MARK: - Right Preview Stage & @3x Retina Export

    private func previewStage(language: AppLanguage) -> some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let stageW = max(geo.size.width - 56, 220)
                let stageH = max(geo.size.height - 40, 220)
                let canvas = aspect.canvasSize
                let fitScale = min(1.0, min(stageW / canvas.width, stageH / canvas.height))

                ZStack {
                    Color(red: 0.072, green: 0.074, blue: 0.082)

                    if let bg = backdropAssets.backdropImage {
                        Image(nsImage: bg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .opacity(0.24)
                            .clipped()
                    }

                    makePosterCanvas(language: language)
                        .clipShape(.rect(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(.white.opacity(0.12), lineWidth: 0.6)
                        }
                        .scaleEffect(fitScale)
                        .shadow(color: .black.opacity(0.52), radius: 28, y: 14)
                }
            }

            Divider().opacity(0.25)

            HStack(spacing: 12) {
                Text("\(aspect.exportPixelLabel) PNG · @3x")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)

                Spacer()

                PlayerLiquidGlassGroup(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            copyPosterToClipboard()
                        } label: {
                            Label(tr("复制高清海报"), systemImage: "doc.on.doc")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                horizontalPadding: 14,
                                verticalPadding: 7
                            )
                        )
                        .keyboardShortcut("c", modifiers: [.command])

                        Button {
                            savePosterToDisk()
                        } label: {
                            Label(tr("保存 PNG 海报…"), systemImage: "arrow.down.to.line")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                tint: MusicTint.accent,
                                isProminent: true,
                                horizontalPadding: 15,
                                verticalPadding: 7
                            )
                        )
                        .keyboardShortcut("s", modifiers: [.command])
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func makePosterCanvas(language: AppLanguage) -> LyricPosterCanvasView {
        LyricPosterCanvasView(
            aspect: aspect,
            title: track.displayTitle,
            performer: track.displayPerformer,
            brandName: QipaoL10n.s("气泡音", language: language),
            lines: selectedExcerptLines,
            includeTranslation: includeTranslation && hasTranslations,
            coverImage: coverImage,
            backdropAssets: backdropAssets
        )
    }

    // MARK: - Asset Preparation & High-Resolution @3x Rendering

    private func prepareAssetsAndLyrics() async {
        // 1. Load high-res cover image & synthesize CoreImage blurred mesh backdrop
        let loadedCover: NSImage? = await {
            if let hiURL = track.highResCoverURL,
               let img = await artwork.load(url: hiURL, side: 512) {
                return img
            }
            return await artwork.load(track: track, side: 512)
        }()

        if let loadedCover {
            coverImage = loadedCover
            let rendered = await Task.detached(priority: .userInitiated) {
                PosterBackdropRenderer.render(from: loadedCover)
            }.value
            backdropAssets = rendered
        }

        // 2. Populate lyrics
        if player.current?.uniqueId == track.uniqueId, !lyrics.lines.isEmpty {
            applyRawLines(lyrics.lines)
            return
        }

        if !track.uniqueId.hasPrefix("local:") {
            isLoadingLyrics = true
            if let fetched = try? await QipaoAudioResolverService.shared.fetchLyrics(trackID: track.uniqueId),
               !fetched.lines.isEmpty {
                applyRawLines(fetched.lines)
            }
            isLoadingLyrics = false
        }
    }

    private func applyRawLines(_ raw: [LyricLine]) {
        let parsed: [LyricPosterExcerptLine] = raw.enumerated().compactMap { idx, line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let trans = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines)
            return LyricPosterExcerptLine(
                id: idx,
                timeSeconds: max(0, line.time),
                primary: text,
                translation: (trans?.isEmpty == false) ? trans : nil
            )
        }
        availableLines = parsed
        selectDefaultLines()
    }

    private func selectDefaultLines() {
        guard !availableLines.isEmpty else { return }
        let anchorTime: TimeInterval = {
            if player.current?.uniqueId == track.uniqueId && player.elapsed > 2 {
                return player.elapsed
            }
            if let chorus = track.chorusSegment {
                return chorus.start
            }
            return availableLines[min(availableLines.count - 1, availableLines.count / 3)].timeSeconds
        }()

        var startIdx = 0
        for (i, line) in availableLines.enumerated() {
            if line.timeSeconds <= anchorTime + 0.5 {
                startIdx = i
            } else {
                break
            }
        }
        let endIdx = min(availableLines.count, startIdx + min(5, availableLines.count - startIdx))
        selectedLineIDs = Set(availableLines[startIdx..<endIdx].map(\.id))
    }

    private func toggleLine(_ id: Int) {
        if selectedLineIDs.contains(id) {
            selectedLineIDs.remove(id)
        } else if selectedLineIDs.count < 5 {
            selectedLineIDs.insert(id)
        } else {
            catalog.showToast("每张海报最多精选 5 句歌词以保持最佳留白排版")
        }
    }

    private func renderHighResPNGData() -> (nsImage: NSImage, pngData: Data)? {
        let lang = AppLocalization.shared.language
        let renderer = ImageRenderer(content: makePosterCanvas(language: lang))
        renderer.scale = 3.0
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return nil
        }
        return (nsImage, png)
    }

    private func copyPosterToClipboard() {
        guard let rendered = renderHighResPNGData() else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(rendered.pngData, forType: .png)
        pb.writeObjects([rendered.nsImage])
        catalog.showToast("已复制 @3x 高清歌词海报到剪贴板")
    }

    private func savePosterToDisk() {
        guard let rendered = renderHighResPNGData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let safeTitle = track.displayTitle
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let appBrand = tr("气泡音")
        panel.nameFieldStringValue = "\(safeTitle) - \(appBrand).png"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            try? rendered.pngData.write(to: url, options: .atomic)
            catalog.showToast("已保存高清歌词海报")
        }
    }
}

// MARK: - 1:1 Apple Music Story Lyric Card Canvas (`@3x` Renderable)

private struct LyricPosterCanvasView: View {
    let aspect: LyricPosterAspect
    let title: String
    let performer: String
    let brandName: String
    let lines: [LyricPosterExcerptLine]
    let includeTranslation: Bool
    let coverImage: NSImage?
    let backdropAssets: PosterBackdropRenderer.Assets

    private var size: CGSize { aspect.canvasSize }

    private var cardWidth: CGFloat {
        switch aspect {
        case .story: return round(size.width * 0.80)      // 288pt on 360pt width
        case .editorial: return round(size.width * 0.80)  // 320pt on 400pt width
        case .square: return round(size.width * 0.81)     // 356pt on 440pt width
        }
    }

    private var lyricFontSize: CGFloat {
        let totalChars = lines.reduce(0) { $0 + $1.primary.count }
        switch aspect {
        case .story:
            if totalChars > 135 { return 16.5 }
            if totalChars > 95 { return 18.0 }
            return 19.5
        case .editorial:
            if totalChars > 135 { return 17.0 }
            if totalChars > 95 { return 18.8 }
            return 20.5
        case .square:
            if totalChars > 135 { return 16.0 }
            if totalChars > 95 { return 17.8 }
            return 19.5
        }
    }

    var body: some View {
        let cardTint = Color(
            red: backdropAssets.cardTintRGB.0,
            green: backdropAssets.cardTintRGB.1,
            blue: backdropAssets.cardTintRGB.2
        )

        ZStack {
            // 1. Full-bleed silky CoreImage blurred artwork color field
            if let backdrop = backdropAssets.backdropImage {
                Image(nsImage: backdrop)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.28, green: 0.14, blue: 0.26),
                        Color(red: 0.16, green: 0.17, blue: 0.15),
                        Color(red: 0.32, green: 0.16, blue: 0.28)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            // 2. Centered Translucent Smoked Lyric Card (1:1 faithful to Apple Music Story Sticker)
            VStack(alignment: .leading, spacing: 0) {
                // Top Section: Bold Left-Aligned Lyric Stack
                VStack(alignment: .leading, spacing: includeTranslation ? 7 : 4.5) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.primary)
                                .font(.system(size: lyricFontSize, weight: .bold))
                                .kerning(-0.32)
                                .lineSpacing(2.5)
                                .foregroundStyle(.white.opacity(0.96))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            if includeTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.system(size: max(12, lyricFontSize * 0.64), weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.64))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 23)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .leading)

                // Subtle hairline divider + slightly deeper smoked footer band
                Rectangle()
                    .fill(.white.opacity(0.065))
                    .frame(height: 0.6)

                // Bottom Section: Cover Thumbnail + Track Title + Artist + Brand Lockup (`Logo + Qipao / 气泡音`)
                HStack(alignment: .center, spacing: 12) {
                    coverThumbnail(side: 46)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .bold))
                            .kerning(-0.2)
                            .foregroundStyle(.white.opacity(0.96))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(performer)
                            .font(.system(size: 12.8, weight: .regular))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)

                        // Localized Brand Lockup (`[Logo] Qipao` / `[Logo] 气泡音` / `[Logo] 氣泡音`)
                        HStack(alignment: .center, spacing: 3.2) {
                            QipaoPosterBrandGlyph(side: 10.5)

                            Text(brandName)
                                .font(.system(size: 10.8, weight: .semibold))
                                .kerning(-0.15)
                                .foregroundStyle(.white.opacity(0.54))
                        }
                        .padding(.top, 1.5)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .padding(.bottom, 19)
                .background(.black.opacity(0.09))
            }
            .frame(width: cardWidth)
            .background {
                ZStack {
                    cardTint.opacity(0.52)
                    Color.black.opacity(0.38)
                }
            }
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.24), radius: 22, y: 10)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    @ViewBuilder
    private func coverThumbnail(side: CGFloat) -> some View {
        if let coverImage {
            Image(nsImage: coverImage)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: 5.5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.28), radius: 4, y: 2)
        } else {
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .fill(.white.opacity(0.14))
                .frame(width: side, height: side)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
        }
    }
}

/// Pure SwiftUI vector brand glyph matching the app's vinyl-note mark (renders crisply at any `@3x` `ImageRenderer` scale).
private struct QipaoPosterBrandGlyph: View {
    let side: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 760.0
            let ox = size.width * 0.5
            let oy = size.height * 0.5
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + (x - 492.0) * s, y: oy + (y - 518.0) * s)
            }

            let cx: CGFloat = 488.0
            let cy: CGFloat = 640.0
            let r: CGFloat = 216.0
            let rHole: CGFloat = 58.0

            var path = Path()
            path.move(to: pt(420.0, 180.0))
            path.addLine(to: pt(586.0, 180.0))
            path.addLine(to: pt(694.75, 615.0))
            path.addLine(to: pt(820.0, 615.0))
            path.addLine(to: pt(582.0, 680.0))
            path.addLine(to: pt(700.26, 680.0))

            let center = pt(cx, cy)
            let radius = r * s
            let aRightBot = Angle.radians(Double(atan2(680.0 - cy, 700.26 - cx)))
            let aLeftBot  = Angle.radians(Double(atan2(650.0 - cy, 272.23 - cx)))
            path.addArc(center: center, radius: radius, startAngle: aRightBot, endAngle: aLeftBot, clockwise: false)

            path.addLine(to: pt(164.0, 650.0))
            path.addLine(to: pt(408.0, 585.0))
            path.addLine(to: pt(279.12, 585.0))

            let aLeftTop = Angle.radians(Double(atan2(585.0 - cy, 279.12 - cx)))
            let aStemTop = Angle.radians(Double(atan2(424.13 - cy, 481.03 - cx)))
            path.addArc(center: center, radius: radius, startAngle: aLeftTop, endAngle: aStemTop, clockwise: false)
            path.closeSubpath()

            path.addEllipse(in: CGRect(
                x: center.x - rHole * s,
                y: center.y - rHole * s,
                width: rHole * 2 * s,
                height: rHole * 2 * s
            ))

            path.move(to: pt(614.0, 180.0))
            path.addLine(to: pt(750.0, 180.0))
            path.addLine(to: pt(790.0, 340.0))
            path.addLine(to: pt(654.0, 340.0))
            path.closeSubpath()

            ctx.fill(path, with: .color(.white.opacity(0.56)), style: FillStyle(eoFill: true))
        }
        .frame(width: side, height: side)
    }
}

import AppKit
import CoreImage
import DoniLyrics
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

// MARK: - Editorial Poster Editions & Aspect Ratios

enum LyricPosterEdition: String, CaseIterable, Identifiable {
    case swissEditorial
    case vinylSleeve
    case opticalGlass
    case darkroom35mm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .swissEditorial: tr("瑞士现代志")
        case .vinylSleeve: tr("黑胶封套")
        case .opticalGlass: tr("光学流光")
        case .darkroom35mm: tr("银盐暗房")
        }
    }

    var subtitle: String {
        switch self {
        case .swissEditorial: tr("暖白棉纸 · 极细网格 · 典藏排版")
        case .vinylSleeve: tr("45 RPM 微纹唱片 · 实体封套")
        case .opticalGlass: tr("封面原色萃取 · 磨砂光学玻璃")
        case .darkroom35mm: tr("35mm 黑白胶片 · 高反差接触印相")
        }
    }
}

enum LyricPosterAspect: String, CaseIterable, Identifiable {
    case square = "1:1"
    case editorial = "4:5"
    case story = "9:16"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .square: tr("1:1 方形")
        case .editorial: tr("4:5 画报")
        case .story: tr("9:16 竖版")
        }
    }

    var canvasSize: CGSize {
        switch self {
        case .square: CGSize(width: 420, height: 420)
        case .editorial: CGSize(width: 400, height: 500)
        case .story: CGSize(width: 342, height: 608)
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

/// Samples organic deep pigments from four quadrants of an `NSImage` cover so Optical Glass posters wear the song's real palette.
private enum PosterPigmentSampler {
    struct Palette: Equatable {
        var topLeading: Color
        var topTrailing: Color
        var bottomLeading: Color
        var bottomTrailing: Color
        var accent: Color

        static let fallback = Palette(
            topLeading: Color(red: 0.13, green: 0.15, blue: 0.21),
            topTrailing: Color(red: 0.24, green: 0.16, blue: 0.22),
            bottomLeading: Color(red: 0.08, green: 0.10, blue: 0.14),
            bottomTrailing: Color(red: 0.18, green: 0.13, blue: 0.16),
            accent: Color(red: 0.88, green: 0.84, blue: 0.78)
        )
    }

    static func sample(from image: NSImage?) -> Palette {
        guard let image,
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .fallback
        }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        func avgQuadrant(xRange: Range<Int>, yRange: Range<Int>, darken: Double = 0.62) -> (Double, Double, Double) {
            var rSum = 0.0, gSum = 0.0, bSum = 0.0, n = 0.0
            for y in yRange {
                for x in xRange {
                    let i = (y * side + x) * 4
                    rSum += Double(pixels[i]) / 255.0
                    gSum += Double(pixels[i + 1]) / 255.0
                    bSum += Double(pixels[i + 2]) / 255.0
                    n += 1.0
                }
            }
            guard n > 0 else { return (0.14, 0.15, 0.18) }
            let r = min(max((rSum / n) * darken + 0.04, 0.05), 0.72)
            let g = min(max((gSum / n) * darken + 0.04, 0.05), 0.72)
            let b = min(max((bSum / n) * darken + 0.05, 0.06), 0.74)
            return (r, g, b)
        }

        let tl = avgQuadrant(xRange: 0..<4, yRange: 0..<4, darken: 0.58)
        let tr = avgQuadrant(xRange: 4..<8, yRange: 0..<4, darken: 0.52)
        let bl = avgQuadrant(xRange: 0..<4, yRange: 4..<8, darken: 0.42)
        let br = avgQuadrant(xRange: 4..<8, yRange: 4..<8, darken: 0.48)
        let bright = avgQuadrant(xRange: 2..<6, yRange: 2..<6, darken: 1.05)

        return Palette(
            topLeading: Color(red: tl.0, green: tl.1, blue: tl.2),
            topTrailing: Color(red: tr.0, green: tr.1, blue: tr.2),
            bottomLeading: Color(red: bl.0, green: bl.1, blue: bl.2),
            bottomTrailing: Color(red: br.0, green: br.1, blue: br.2),
            accent: Color(
                red: min(0.95, bright.0 + 0.25),
                green: min(0.95, bright.1 + 0.25),
                blue: min(0.96, bright.2 + 0.25)
            )
        )
    }
}

// MARK: - Interactive Lyric Poster & Vinyl Studio Sheet

struct DesktopLyricPosterStudioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var artwork: CoverArtwork

    let track: any Playable

    @Namespace private var editionNamespace
    @State private var edition: LyricPosterEdition = .vinylSleeve
    @State private var aspect: LyricPosterAspect = .editorial
    @State private var availableLines: [LyricPosterExcerptLine] = []
    @State private var selectedLineIDs: Set<Int> = []
    @State private var customQuoteText = ""
    @State private var includeTranslation = true
    @State private var includeTimecode = true
    @State private var includeQRCode = true
    @State private var isLoadingLyrics = false

    @State private var coverImage: NSImage?
    @State private var palette: PosterPigmentSampler.Palette = .fallback
    @State private var qrDarkImage: NSImage?
    @State private var qrLightImage: NSImage?
    @State private var hoverTilt: CGSize = .zero
    @State private var isHoveringStage = false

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
                translation: track.albumSubtitle
            )
        ]
    }

    private var shareURLString: String {
        if track.uniqueId.hasPrefix("local:") {
            return "https://www.qishui.com/"
        }
        return "https://music.douyin.com/qishui/share/track?track_id=\(track.uniqueId)"
    }

    var body: some View {
        let _ = AppLocalization.shared.language

        HStack(spacing: 0) {
            inspectorColumn
                .frame(width: 356)
                .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            previewStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 968, height: 668)
        .task(id: track.uniqueId) {
            await prepareAssetsAndLyrics()
        }
    }

    // MARK: - Left Studio Inspector

    private var inspectorColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("歌词海报工坊"))
                        .font(.system(size: 17, weight: .semibold))
                        .kerning(-0.2)

                    Text("\(track.displayTitle) · \(track.displayPerformer)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06), in: .circle)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().opacity(0.55)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    editionPickerSection

                    aspectAndDetailSection

                    lyricSelectionSection
                }
                .padding(20)
            }
        }
    }

    private var editionPickerSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(tr("版式形制"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(LyricPosterEdition.allCases) { item in
                    let isSelected = edition == item
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.12)) {
                            edition = item
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                editionSwatchDot(item)

                                Text(item.title)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }

                            Text(item.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                                    .matchedGeometryEffect(id: "posterEditionActive", in: editionNamespace)
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.025))
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.primary.opacity(0.38) : Color.primary.opacity(0.08),
                                    lineWidth: isSelected ? 1.0 : 0.5
                                )
                        }
                        .contentShape(.rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func editionSwatchDot(_ item: LyricPosterEdition) -> some View {
        switch item {
        case .swissEditorial:
            Circle()
                .fill(Color(red: 0.95, green: 0.94, blue: 0.91))
                .overlay { Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1) }
                .frame(width: 10, height: 10)
        case .vinylSleeve:
            ZStack {
                Circle().fill(Color(white: 0.10))
                Circle().fill(MusicTint.accent).frame(width: 3.6, height: 3.6)
            }
            .frame(width: 10, height: 10)
        case .opticalGlass:
            Circle()
                .fill(
                    LinearGradient(
                        colors: [palette.topLeading, palette.accent],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 10, height: 10)
        case .darkroom35mm:
            Rectangle()
                .fill(Color(white: 0.08))
                .overlay { Rectangle().strokeBorder(Color.white.opacity(0.55), lineWidth: 0.8) }
                .frame(width: 10, height: 10)
        }
    }

    private var aspectAndDetailSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("画幅与细节印记"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            Picker("", selection: Binding(
                get: { aspect },
                set: { newVal in
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.08)) {
                        aspect = newVal
                    }
                }
            )) {
                ForEach(LyricPosterAspect.allCases) { ratio in
                    Text(ratio.label).tag(ratio)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 14) {
                if hasTranslations {
                    Toggle(tr("双语译文"), isOn: $includeTranslation)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                }

                Toggle(tr("时间轴印记"), isOn: $includeTimecode)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))

                if !track.uniqueId.hasPrefix("local:") {
                    Toggle(tr("分享二维码"), isOn: $includeQRCode)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                }
            }
        }
    }

    private var lyricSelectionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("摘录歌词（\(selectedLineIDs.count)/5）"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if !availableLines.isEmpty {
                    Button(tr("定位高潮句")) {
                        selectDefaultLines()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(MusicTint.accent)

                    if !selectedLineIDs.isEmpty {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Button(tr("清空")) {
                            selectedLineIDs.removeAll()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                }
            }

            if isLoadingLyrics {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else if availableLines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("该曲目暂无逐行歌词，可输入自定义寄语或摘句："))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    TextField(tr("输入你想印在海报上的文字（换行分隔）…"), text: $customQuoteText, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(availableLines) { item in
                        let picked = selectedLineIDs.contains(item.id)
                        Button {
                            toggleLine(item.id)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: picked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(picked ? MusicTint.accent : Color.secondary.opacity(0.45))

                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(item.primary)
                                        .font(.system(size: 12.5, weight: picked ? .semibold : .regular))
                                        .foregroundStyle(picked ? Color.primary : Color.primary.opacity(0.82))
                                        .multilineTextAlignment(.leading)

                                    if includeTranslation, let trans = item.translation, !trans.isEmpty {
                                        Text(trans)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.leading)
                                    }
                                }

                                Spacer(minLength: 4)

                                Text(Self.formatTimecodeShort(item.timeSeconds))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                picked ? MusicTint.accent.opacity(0.09) : Color.clear,
                                in: .rect(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(Color.primary.opacity(0.025), in: .rect(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                }
            }
        }
    }

    // MARK: - Right Interactive Preview Stage & @3x Export

    private var previewStage: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let stageW = max(geo.size.width - 64, 240)
                let stageH = max(geo.size.height - 44, 240)
                let canvas = aspect.canvasSize
                let fitScale = min(1.0, min(stageW / canvas.width, stageH / canvas.height))

                ZStack {
                    Color(red: 0.075, green: 0.078, blue: 0.086)

                    RadialGradient(
                        colors: [
                            palette.topLeading.opacity(0.26),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 20,
                        endRadius: 360
                    )

                    posterCanvas
                        .scaleEffect(fitScale)
                        .shadow(color: .black.opacity(0.46), radius: 28, y: 16)
                        .overlay {
                            if isHoveringStage && !reduceMotion {
                                LinearGradient(
                                    colors: [
                                        .white.opacity(0.0),
                                        .white.opacity(0.055),
                                        .white.opacity(0.0)
                                    ],
                                    startPoint: UnitPoint(
                                        x: 0.2 + hoverTilt.width * 0.35,
                                        y: 0.1 + hoverTilt.height * 0.35
                                    ),
                                    endPoint: UnitPoint(
                                        x: 0.8 + hoverTilt.width * 0.35,
                                        y: 0.9 + hoverTilt.height * 0.35
                                    )
                                )
                                .frame(width: canvas.width * fitScale, height: canvas.height * fitScale)
                                .allowsHitTesting(false)
                            }
                        }
                        .rotation3DEffect(
                            .degrees(reduceMotion ? 0 : Double(hoverTilt.height * -4.2)),
                            axis: (x: 1, y: 0, z: 0),
                            perspective: 0.45
                        )
                        .rotation3DEffect(
                            .degrees(reduceMotion ? 0 : Double(hoverTilt.width * 4.2)),
                            axis: (x: 0, y: 1, z: 0),
                            perspective: 0.45
                        )
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                isHoveringStage = true
                                let nx = min(max((loc.x / max(geo.size.width, 1)) - 0.5, -0.5), 0.5) * 2
                                let ny = min(max((loc.y / max(geo.size.height, 1)) - 0.5, -0.5), 0.5) * 2
                                withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.78)) {
                                    hoverTilt = CGSize(width: nx, height: ny)
                                }
                            case .ended:
                                isHoveringStage = false
                                withAnimation(.spring(duration: 0.42, bounce: 0.12)) {
                                    hoverTilt = .zero
                                }
                            }
                        }
                }
            }

            Divider().opacity(0.25)

            HStack(spacing: 12) {
                Text("\(aspect.exportPixelLabel) PNG · @3x")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    copyPosterToClipboard()
                } label: {
                    Label(tr("复制高清海报"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("c", modifiers: [.command])

                Button {
                    savePosterToDisk()
                } label: {
                    Label(tr("保存 PNG 海报…"), systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .keyboardShortcut("s", modifiers: [.command])
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var posterCanvas: LyricPosterCanvasView {
        LyricPosterCanvasView(
            edition: edition,
            aspect: aspect,
            title: track.displayTitle,
            performer: track.displayPerformer,
            albumTitle: track.albumSubtitle,
            serialCode: Self.makeSerialCode(for: track.uniqueId),
            lines: selectedExcerptLines,
            includeTranslation: includeTranslation && hasTranslations,
            includeTimecode: includeTimecode,
            qrImage: (includeQRCode && !track.uniqueId.hasPrefix("local:"))
                ? (edition == .swissEditorial ? qrDarkImage : qrLightImage)
                : nil,
            coverImage: coverImage,
            palette: palette
        )
    }

    // MARK: - Asset Preparation & High-Resolution @3x Rendering

    private func prepareAssetsAndLyrics() async {
        // 1. Generate dark & light vector QR codes
        if !track.uniqueId.hasPrefix("local:") {
            qrDarkImage = Self.makeMonochromeQR(payload: shareURLString, foreground: .black, background: .clear)
            qrLightImage = Self.makeMonochromeQR(payload: shareURLString, foreground: .white, background: .clear)
        }

        // 2. Load high-res cover image
        if let hiURL = track.highResCoverURL,
           let loaded = await artwork.load(url: hiURL, side: 384) {
            coverImage = loaded
            palette = PosterPigmentSampler.sample(from: loaded)
        } else if let fallback = await artwork.load(track: track, side: 384) {
            coverImage = fallback
            palette = PosterPigmentSampler.sample(from: fallback)
        }

        // 3. Populate lyrics
        if player.current?.uniqueId == track.uniqueId, !lyrics.lines.isEmpty {
            applyRawLines(lyrics.lines)
            return
        }

        if !track.uniqueId.hasPrefix("local:") {
            isLoadingLyrics = true
            if let fetched = try? await QishuiAudioResolverService.shared.fetchLyrics(trackID: track.uniqueId),
               !fetched.lines.isEmpty {
                applyRawLines(fetched.lines)
            }
            isLoadingLyrics = false
        }
    }

    private func applyRawLines(_ raw: [LyricLine]) {
        let parsed: [LyricPosterExcerptLine] = raw.enumerated().compactMap { idx, line in
            let text = line.content.trimmingCharacters(in: .whitespacesAndNewlines)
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
        let endIdx = min(availableLines.count, startIdx + 3)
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
        let renderer = ImageRenderer(content: posterCanvas)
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
        panel.nameFieldStringValue = "\(safeTitle) - 汽水歌词海报.png"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            try? rendered.pngData.write(to: url, options: .atomic)
            catalog.showToast("已保存高清歌词海报")
        }
    }

    private static func formatTimecodeShort(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private static func makeSerialCode(for id: String) -> String {
        let digits = id.filter(\.isNumber)
        if digits.count >= 6 {
            return "QS · \(digits.prefix(6))"
        }
        return "QS · ARCHIVE"
    }

    private static func makeMonochromeQR(payload: String, foreground: NSColor, background: NSColor) -> NSImage? {
        guard !payload.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage else { return nil }
        let extent = out.extent.integral
        guard extent.width > 0 else { return nil }

        let falseColor = CIFilter.falseColor()
        falseColor.inputImage = out
        falseColor.color0 = CIColor(color: foreground) ?? CIColor.black
        falseColor.color1 = CIColor(color: background) ?? CIColor.clear
        guard let colored = falseColor.outputImage else { return nil }

        let scale = 240.0 / extent.width
        let scaled = colored.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: 240, height: 240))
    }
}

// MARK: - Pure SwiftUI Gallery-Grade Poster Canvas (`@3x` Renderable)

private struct LyricPosterCanvasView: View {
    let edition: LyricPosterEdition
    let aspect: LyricPosterAspect
    let title: String
    let performer: String
    let albumTitle: String?
    let serialCode: String
    let lines: [LyricPosterExcerptLine]
    let includeTranslation: Bool
    let includeTimecode: Bool
    let qrImage: NSImage?
    let coverImage: NSImage?
    let palette: PosterPigmentSampler.Palette

    private var size: CGSize { aspect.canvasSize }

    private var primaryFontSize: CGFloat {
        let totalChars = lines.reduce(0) { $0 + $1.primary.count }
        let base: CGFloat
        switch aspect {
        case .square: base = lines.count >= 4 || totalChars > 56 ? 17.5 : 20.5
        case .editorial: base = lines.count >= 4 || totalChars > 60 ? 19.0 : 22.5
        case .story: base = lines.count >= 4 || totalChars > 60 ? 18.5 : 22.0
        }
        return edition == .vinylSleeve && aspect == .square ? (base - 2.5) : base
    }

    private var firstTimestampLabel: String {
        let secs = max(0, lines.first?.timeSeconds ?? 0)
        let m = Int(secs) / 60
        let s = Int(secs) % 60
        let cs = Int((secs - floor(secs)) * 100)
        return String(format: "%02d:%02d.%02d", m, s, cs)
    }

    var body: some View {
        Group {
            switch edition {
            case .swissEditorial:
                swissEditorialCanvas
            case .vinylSleeve:
                vinylSleeveCanvas
            case .opticalGlass:
                opticalGlassCanvas
            case .darkroom35mm:
                darkroom35mmCanvas
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    // MARK: 1. Swiss Editorial (`瑞士现代志` — Warm Museum Cotton Paper & Hairline Grid)

    private var swissEditorialCanvas: some View {
        let paper = Color(red: 0.957, green: 0.949, blue: 0.925)
        let ink = Color(red: 0.075, green: 0.078, blue: 0.088)
        let mutedInk = ink.opacity(0.54)
        let rule = ink.opacity(0.14)

        return ZStack {
            paper

            VStack(alignment: .leading, spacing: 0) {
                // Top Swiss registration header
                HStack(alignment: .center) {
                    Text("QISHUI MUSIC · LYRIC EDITION")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .kerning(1.1)
                        .foregroundStyle(mutedInk)

                    Spacer()

                    Text(includeTimecode ? "[\(firstTimestampLabel)]" : serialCode)
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(mutedInk)
                }
                .padding(.bottom, 10)

                Rectangle().fill(rule).frame(height: 0.65)

                // Cover & catalog metadata block
                HStack(alignment: .top, spacing: 14) {
                    coverSquare(side: aspect == .square ? 68 : 82, cornerRadius: 3, grayscale: false)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(ink)
                            .lineLimit(2)

                        Text(performer)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(mutedInk)
                            .lineLimit(1)

                        if let alb = albumTitle, !alb.isEmpty, alb != title {
                            Text(alb)
                                .font(.system(size: 10))
                                .foregroundStyle(ink.opacity(0.40))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)

                    Circle()
                        .fill(Color(red: 0.89, green: 0.19, blue: 0.24))
                        .frame(width: 8, height: 8)
                        .padding(.top, 3)
                }
                .padding(.vertical, aspect == .square ? 12 : 16)

                Rectangle().fill(rule).frame(height: 0.65)

                Spacer(minLength: 10)

                // Editorial lyric lines
                VStack(alignment: .leading, spacing: aspect == .square ? 8 : 11) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(line.primary)
                                .font(.system(size: primaryFontSize, weight: .semibold))
                                .kerning(-0.3)
                                .foregroundStyle(ink)
                                .fixedSize(horizontal: false, vertical: true)

                            if includeTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.system(size: max(11, primaryFontSize * 0.56), weight: .regular))
                                    .foregroundStyle(mutedInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                Spacer(minLength: 12)

                Rectangle().fill(rule).frame(height: 0.65)

                // Colophon & vector QR stamp
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(serialCode)
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ink.opacity(0.72))
                        Text("SODA AUDIO ARCHIVE · HIGH RESOLUTION")
                            .font(.system(size: 7.5, weight: .regular, design: .monospaced))
                            .kerning(0.6)
                            .foregroundStyle(ink.opacity(0.42))
                    }

                    Spacer()

                    if let qrImage {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 34, height: 34)
                            .opacity(0.88)
                    }
                }
                .padding(.top, 10)
            }
            .padding(aspect == .square ? 24 : 28)
        }
    }

    // MARK: 2. 45 RPM Vinyl Sleeve (`黑胶封套` — Tactile Micro-Groove Record Emerging from Sleeve)

    private var vinylSleeveCanvas: some View {
        let bgTop = Color(red: 0.085, green: 0.088, blue: 0.098)
        let bgBottom = Color(red: 0.048, green: 0.050, blue: 0.058)
        let sleeveSide: CGFloat = {
            switch aspect {
            case .square: return 132
            case .editorial: return 164
            case .story: return 168
            }
        }()
        let discSide = sleeveSide * 0.94

        return ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .topLeading, endPoint: .bottomTrailing)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("45 RPM · STEREO PRESSING")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .kerning(1.2)
                        .foregroundStyle(.white.opacity(0.44))

                    Spacer()

                    if includeTimecode {
                        Text("SIDE A · \(firstTimestampLabel)")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.44))
                    }
                }

                Spacer(minLength: aspect == .square ? 12 : 20)

                // Physical Album Sleeve + Half-Pulled Grooved Vinyl Disc
                HStack(spacing: 0) {
                    ZStack(alignment: .leading) {
                        // Grooved Vinyl Record shifted right out of the sleeve
                        vinylDiscGraphic(diameter: discSide)
                            .offset(x: sleeveSide * 0.52)

                        // Crisp Album Jacket Sleeve
                        coverSquare(side: sleeveSide, cornerRadius: 4, grayscale: false)
                            .overlay {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
                            }
                            .shadow(color: .black.opacity(0.58), radius: 14, x: 6, y: 6)
                    }
                    .frame(width: sleeveSide * 1.48, height: sleeveSide, alignment: .leading)

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .center)

                Spacer(minLength: aspect == .square ? 14 : 22)

                // Liner-Note Lyric Typography
                VStack(alignment: .leading, spacing: aspect == .square ? 6.5 : 9.5) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.primary)
                                .font(.system(size: primaryFontSize, weight: .semibold))
                                .kerning(-0.25)
                                .foregroundStyle(.white.opacity(0.95))
                                .fixedSize(horizontal: false, vertical: true)

                            if includeTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.system(size: max(10.5, primaryFontSize * 0.56)))
                                    .foregroundStyle(.white.opacity(0.50))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                Spacer(minLength: 12)

                Rectangle()
                    .fill(.white.opacity(0.11))
                    .frame(height: 0.6)
                    .padding(.bottom, 10)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)

                        Text("\(performer)  ·  \(serialCode)")
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(.white.opacity(0.48))
                            .lineLimit(1)
                    }

                    Spacer()

                    if let qrImage {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 32, height: 32)
                            .opacity(0.84)
                    }
                }
            }
            .padding(aspect == .square ? 22 : 28)
        }
    }

    private func vinylDiscGraphic(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.055, green: 0.056, blue: 0.062))
                .shadow(color: .black.opacity(0.55), radius: 10, x: 4, y: 5)

            // Realistic specular vinyl sheen
            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            .white.opacity(0.02),
                            .white.opacity(0.13),
                            .white.opacity(0.01),
                            .white.opacity(0.09),
                            .white.opacity(0.02),
                            .white.opacity(0.13),
                            .white.opacity(0.02)
                        ],
                        center: .center
                    )
                )

            // Concentric micro-grooves
            ForEach([0.88, 0.78, 0.68, 0.58, 0.48], id: \.self) { ratio in
                Circle()
                    .strokeBorder(.white.opacity(0.065), lineWidth: 0.5)
                    .frame(width: diameter * ratio, height: diameter * ratio)
            }

            // Center artwork spindle label
            coverSquare(side: diameter * 0.36, cornerRadius: diameter * 0.18, grayscale: false)
                .clipShape(.circle)
                .overlay {
                    Circle().strokeBorder(.black.opacity(0.45), lineWidth: 1.5)
                }

            // Center 45 RPM spindle hole
            Circle()
                .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
                .frame(width: diameter * 0.075, height: diameter * 0.075)
        }
        .frame(width: diameter, height: diameter)
    }

    // MARK: 3. Optical Chromatic Glass (`光学流光` — Extracted Pigment Mesh & Frosted Plaque)

    private var opticalGlassCanvas: some View {
        ZStack {
            LinearGradient(
                colors: [palette.topLeading, palette.bottomTrailing],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [palette.topTrailing.opacity(0.88), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: size.width * 0.92
            )

            RadialGradient(
                colors: [palette.bottomLeading.opacity(0.92), .clear],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: size.height * 0.85
            )

            // Subtle optical glass inner card
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.white.opacity(0.075))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), .white.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                }
                .padding(18)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    coverSquare(side: 50, cornerRadius: 8, grayscale: false)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.white.opacity(0.20), lineWidth: 0.5)
                        }

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(performer)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }

                    Spacer()

                    if includeTimecode {
                        Text(firstTimestampLabel)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.64))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.10), in: .capsule)
                    }
                }

                Spacer(minLength: 14)

                VStack(alignment: .leading, spacing: aspect == .square ? 8 : 11) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(line.primary)
                                .font(.system(size: primaryFontSize + 0.5, weight: .bold))
                                .kerning(-0.25)
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)

                            if includeTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.system(size: max(11, primaryFontSize * 0.56), weight: .medium))
                                    .foregroundStyle(.white.opacity(0.64))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                Spacer(minLength: 14)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("汽水音乐 · QISHUI")
                            .font(.system(size: 9.5, weight: .semibold))
                            .kerning(0.8)
                            .foregroundStyle(.white.opacity(0.72))

                        if let alb = albumTitle, !alb.isEmpty {
                            Text(alb)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.46))
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if let qrImage {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 34, height: 34)
                            .opacity(0.90)
                    }
                }
            }
            .padding(aspect == .square ? 34 : 38)
        }
    }

    // MARK: 4. Silver-Halide Darkroom 35mm (`银盐暗房` — Monochrome Contact Sheet)

    private var darkroom35mmCanvas: some View {
        let obsidian = Color(red: 0.042, green: 0.044, blue: 0.048)

        return ZStack {
            obsidian

            VStack(alignment: .leading, spacing: 0) {
                // 35mm Film Rebate Edge Marking
                HStack {
                    Text("35MM SILVER GELATIN  ·  FRAME 14A")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .kerning(1.2)
                        .foregroundStyle(.white.opacity(0.42))

                    Spacer()

                    Text(includeTimecode ? firstTimestampLabel : serialCode)
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.42))
                }
                .padding(.bottom, 10)

                // Monochrome Contact Print Frame
                GeometryReader { geo in
                    coverSquare(side: geo.size.width, cornerRadius: 0, grayscale: true)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .overlay {
                            Rectangle().strokeBorder(.white.opacity(0.22), lineWidth: 0.65)
                        }
                }
                .frame(height: aspect == .square ? 128 : (aspect == .editorial ? 174 : 210))

                Spacer(minLength: 14)

                VStack(alignment: .leading, spacing: aspect == .square ? 7 : 10) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.primary)
                                .font(.system(size: primaryFontSize, weight: .medium, design: .serif))
                                .foregroundStyle(.white.opacity(0.96))
                                .fixedSize(horizontal: false, vertical: true)

                            if includeTranslation, let trans = line.translation, !trans.isEmpty {
                                Text(trans)
                                    .font(.system(size: max(10.5, primaryFontSize * 0.54)))
                                    .foregroundStyle(.white.opacity(0.48))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                Spacer(minLength: 12)

                Rectangle()
                    .fill(.white.opacity(0.14))
                    .frame(height: 0.5)
                    .padding(.bottom, 10)

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(title) — \(performer)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(1)

                        Text("\(serialCode) · QISHUI MONOCHROME")
                            .font(.system(size: 8, design: .monospaced))
                            .kerning(0.8)
                            .foregroundStyle(.white.opacity(0.38))
                    }

                    Spacer()

                    if let qrImage {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 32, height: 32)
                            .opacity(0.85)
                    }
                }
            }
            .padding(aspect == .square ? 22 : 26)
        }
    }

    // MARK: - Shared Cover Helper

    @ViewBuilder
    private func coverSquare(side: CGFloat, cornerRadius: CGFloat, grayscale: Bool) -> some View {
        if let coverImage {
            Image(nsImage: coverImage)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .saturation(grayscale ? 0.0 : 1.0)
                .contrast(grayscale ? 1.18 : 1.02)
                .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.gray.opacity(0.22))
                .frame(width: side, height: side)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.30, weight: .light))
                        .foregroundStyle(.white.opacity(0.45))
                }
        }
    }
}

import AppKit
import CoreImage
import Support
import SwiftUI
import TelegramDesignSystem

/// 后台预烘焙播放页模糊封面与六色调色板缓存。
private final class DesktopNowPlayingBackdropCache: @unchecked Sendable {
    struct PrebakedAssets: Sendable {
        let blurredImage: CGImage
        let palette: ArtworkDetailPalette
    }

    static let shared = DesktopNowPlayingBackdropCache()

    private let lock = NSLock()
    private var entries: [String: PrebakedAssets] = [:]
    private var order: [String] = []
    private let capacity = 16

    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false,
        .priorityRequestLow: true,
    ])

    func cached(for key: String) -> PrebakedAssets? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]
    }

    private func store(_ assets: PrebakedAssets, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        if entries[key] == nil {
            order.append(key)
            if order.count > capacity, let oldest = order.first {
                order.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }
        entries[key] = assets
    }

    @MainActor
    func prebake(image: QipaoImage, key: String) async -> PrebakedAssets? {
        if let hit = cached(for: key) { return hit }
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cgSource = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let scale = CGFloat(MusicNowPlayingMetrics.backdropScale)
        let blur = CGFloat(MusicNowPlayingMetrics.backdropBlur)
        return await renderOffMain(cgSource: cgSource, key: key, scale: scale, blur: blur)
    }

    private func renderOffMain(
        cgSource: CGImage,
        key: String,
        scale: CGFloat,
        blur: CGFloat
    ) async -> PrebakedAssets? {
        await Task.detached(priority: .userInitiated) { [self] in
            if let hit = self.cached(for: key) { return hit }

            let palette = ArtworkFluidPaletteStore.shared.extractAndCache(from: cgSource, key: key)

            let targetSide: CGFloat = 256
            let srcW = CGFloat(cgSource.width)
            let srcH = CGFloat(cgSource.height)
            guard srcW > 1, srcH > 1 else { return nil }

            var ci = CIImage(cgImage: cgSource)
            let downscale = targetSide / max(srcW, srcH)
            if downscale < 1 {
                ci = ci.transformed(by: CGAffineTransform(scaleX: downscale, y: downscale))
            }
            let baseExtent = ci.extent.integral
            guard baseExtent.width > 2, baseExtent.height > 2 else { return nil }

            let cropFraction = max(min(1.0 / max(scale, 1.0), 1.0), 0.25)
            let cropW = baseExtent.width * cropFraction
            let cropH = baseExtent.height * cropFraction
            let cropRect = CGRect(
                x: baseExtent.midX - cropW * 0.5,
                y: baseExtent.midY - cropH * 0.5,
                width: cropW,
                height: cropH
            )

            let scaledBlur = max(blur * (max(cropW, cropH) / 960.0), 7.5)

            let processed = ci
                .cropped(to: cropRect)
                .clampedToExtent()
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 1.24,
                    kCIInputBrightnessKey: -0.04,
                    kCIInputContrastKey: 1.05,
                ])
                .applyingFilter("CIGaussianBlur", parameters: [
                    kCIInputRadiusKey: scaledBlur,
                ])
                .cropped(to: cropRect)

            guard let rendered = self.ciContext.createCGImage(processed, from: cropRect) else {
                return nil
            }
            let assets = PrebakedAssets(blurredImage: rendered, palette: palette)
            self.store(assets, for: key)
            return assets
        }.value
    }
}

/// 播放页流体网格渐变背景，采用低分辨率离屏合成以降低 M1 GPU 带宽占用。
struct DesktopNowPlayingBackdrop: View {
    @Environment(DesktopAppModel.self) private var model: DesktopAppModel?
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: (any Playable)?
    let isActive: Bool

    @State private var retainedBlurredImage: CGImage?
    @State private var activePalette: ArtworkDetailPalette = .nowPlayingDefault
    @State private var accumulatedPhase: Double = 0
    @State private var phaseAnchorDate: Date = .now

    /// 基础流体角速度（弧度/秒）。
    private static let phaseRadiansPerSecond: Double = 0.24
    /// 低频流体画布固定逻辑尺寸与等比模糊半径，节省 95% 以上像素填充率。
    private static let stageWidth: CGFloat = 256
    private static let stageHeight: CGFloat = 160
    private static let stageBlurRadius: CGFloat = 14.5

    private var cacheKey: String? {
        guard let track else { return nil }
        return "\(track.uniqueId)|\(track.coverUniqueId ?? "")"
    }

    private var liveSourceImage: QipaoImage? {
        guard let track else { return nil }
        return CoverArtwork.shared.cachedImage(for: track, side: 300)
            ?? CoverArtwork.shared.largest(for: track)
    }

    private var isWindowVisible: Bool {
        isActive && !(model?.ui.isMainWindowOccluded ?? false)
    }

    private var isFluidAnimating: Bool {
        isWindowVisible && player.isPlaying && !reduceMotion
    }

    var body: some View {
        let cachedEntry = cacheKey.flatMap { DesktopNowPlayingBackdropCache.shared.cached(for: $0) }
        let currentImage = cachedEntry?.blurredImage ?? retainedBlurredImage
        let palette = cachedEntry?.palette ?? activePalette
        let energy: Double = (isWindowVisible && player.isPlaying) ? 1.0 : 0.72

        GeometryReader { proxy in
            let w = max(proxy.size.width, 320)
            let h = max(proxy.size.height, 240)

            ZStack {
                // 30fps 节流低分辨率离屏流体层，暂停、减弱动态效果或窗口不可见时自动休眠
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isFluidAnimating)) { timeline in
                    let phase = resolvedPhase(at: timeline.date)
                    fluidStage(
                        phase: phase,
                        energy: energy,
                        palette: palette,
                        blurredCover: currentImage
                    )
                    .scaleEffect(
                        x: (w / Self.stageWidth) * 1.02,
                        y: (h / Self.stageHeight) * 1.02,
                        anchor: .center
                    )
                    .frame(width: w, height: h)
                }

                // 顶部与底部光学暗角遮罩，保证白色歌词与液态玻璃控件清晰可读
                Color.black.opacity(0.10)

                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.12), location: 0.00),
                        .init(color: .black.opacity(0.08), location: 0.36),
                        .init(color: .black.opacity(0.18), location: 0.72),
                        .init(color: .black.opacity(0.46), location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: w, height: h)
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.0), value: cacheKey)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.85), value: player.isPlaying)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onAppear {
            phaseAnchorDate = .now
            if let key = cacheKey, let hit = DesktopNowPlayingBackdropCache.shared.cached(for: key) {
                retainedBlurredImage = hit.blurredImage
                activePalette = hit.palette
            }
        }
        .onChange(of: isFluidAnimating) { wasAnimating, nowAnimating in
            let now = Date()
            if wasAnimating, !nowAnimating {
                accumulatedPhase += max(0, now.timeIntervalSince(phaseAnchorDate)) * Self.phaseRadiansPerSecond
            }
            phaseAnchorDate = now
        }
        .task(id: BackdropRequest(trackID: track?.uniqueId, coverID: track?.coverUniqueId)) {
            await refreshBackdropIfNeeded()
        }
    }

    @ViewBuilder
    private func fluidStage(
        phase: Double,
        energy: Double,
        palette: ArtworkDetailPalette,
        blurredCover: CGImage?
    ) -> some View {
        let width = Self.stageWidth
        let height = Self.stageHeight
        let motionAmplitude = reduceMotion ? 0.0 : (0.115 * energy)
        let points = Self.makeOrganicMeshPoints(phase: phase, amplitude: motionAmplitude)

        ZStack {
            // 深色封面底色，保证不透明 Metal 离屏纹理无透明通道开销
            palette.deepShadowColor

            // 4×4 感知色彩空间网格渐变主基底
            MeshGradient(
                width: 4,
                height: 4,
                points: points,
                colors: palette.fluidMeshColors,
                smoothsColors: true,
                colorSpace: .perceptual
            )
            .frame(width: width, height: height)

            // 预模糊专辑封面色彩呼吸晕染层
            if let blurredCover {
                let breathe = reduceMotion ? 1.08 : (1.12 + 0.04 * sin(phase * 0.61))
                Image(decorative: blurredCover, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .scaleEffect(breathe)
                    .opacity(0.36 * energy + 0.14)
                    .blendMode(.plusLighter)
            }

            // 三团缓慢漂移的等比模糊色彩云团
            ZStack {
                let lobeBase = max(width, height)

                // 主色云团（左上至中左漂移）
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                palette.dominantColor.opacity(0.56 * energy),
                                palette.dominantColor.opacity(0.18 * energy),
                                .clear,
                            ],
                            center: .center,
                            startRadius: lobeBase * 0.0085,
                            endRadius: lobeBase * 0.44
                        )
                    )
                    .frame(width: lobeBase * 0.82, height: lobeBase * 0.66)
                    .rotationEffect(.degrees(reduceMotion ? -14 : sin(phase * 0.47) * 24 - 12))
                    .offset(
                        x: reduceMotion ? -width * 0.18 : CGFloat(cos(phase * 0.67)) * width * 0.22 - width * 0.08,
                        y: reduceMotion ? -height * 0.14 : CGFloat(sin(phase * 0.53)) * height * 0.20 - height * 0.06
                    )

                // 辅色云团（歌词区反向漂移）
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                palette.secondaryColor.opacity(0.50 * energy),
                                palette.tertiaryColor.opacity(0.20 * energy),
                                .clear,
                            ],
                            center: .center,
                            startRadius: lobeBase * 0.011,
                            endRadius: lobeBase * 0.46
                        )
                    )
                    .frame(width: lobeBase * 0.86, height: lobeBase * 0.70)
                    .rotationEffect(.degrees(reduceMotion ? 18 : cos(phase * 0.39 + 1.1) * 28 + 14))
                    .offset(
                        x: reduceMotion ? width * 0.20 : CGFloat(sin(phase * 0.59 + 1.8)) * width * 0.24 + width * 0.10,
                        y: reduceMotion ? height * 0.08 : CGFloat(cos(phase * 0.73 + 0.7)) * height * 0.22 + height * 0.04
                    )

                // 高光点缀云团（对角柔和浮动）
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                palette.luminousHighlightColor.opacity(0.40 * energy),
                                palette.tertiaryColor.opacity(0.16 * energy),
                                .clear,
                            ],
                            center: .center,
                            startRadius: lobeBase * 0.007,
                            endRadius: lobeBase * 0.38
                        )
                    )
                    .frame(width: lobeBase * 0.68, height: lobeBase * 0.58)
                    .rotationEffect(.degrees(reduceMotion ? -8 : sin(phase * 0.31 + 2.4) * 22))
                    .offset(
                        x: reduceMotion ? -width * 0.04 : CGFloat(sin(phase * 0.83 + 2.6)) * width * 0.20,
                        y: reduceMotion ? -height * 0.20 : CGFloat(cos(phase * 0.43 + 1.9)) * height * 0.18 - height * 0.10
                    )
            }
            .blur(radius: Self.stageBlurRadius)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .clipped()
        .drawingGroup(opaque: true)
    }

    private func resolvedPhase(at date: Date) -> Double {
        guard isFluidAnimating else { return accumulatedPhase }
        let elapsed = max(0, date.timeIntervalSince(phaseAnchorDate))
        return accumulatedPhase + elapsed * Self.phaseRadiansPerSecond
    }

    /// 生成边缘锚定、内部四顶点沿非谐波正弦轨迹流动的 4×4 网格坐标。
    private static func makeOrganicMeshPoints(phase: Double, amplitude: Double) -> [SIMD2<Float>] {
        let third: Float = 1.0 / 3.0
        let twoThirds: Float = 2.0 / 3.0
        let amp = Float(amplitude)

        let p11x = third + amp * Float(sin(phase * 0.97 + 0.4) * 0.68 + cos(phase * 0.53) * 0.32)
        let p11y = third + amp * Float(cos(phase * 0.83 + 1.1) * 0.65 + sin(phase * 0.41) * 0.35)

        let p21x = twoThirds + amp * Float(cos(phase * 0.89 + 2.1) * 0.70 + sin(phase * 0.61) * 0.30)
        let p21y = third + amp * Float(sin(phase * 0.73 + 0.8) * 0.66 + cos(phase * 0.47) * 0.34)

        let p12x = third + amp * Float(sin(phase * 0.79 + 2.7) * 0.64 + cos(phase * 0.59) * 0.36)
        let p12y = twoThirds + amp * Float(cos(phase * 0.91 + 1.9) * 0.68 + sin(phase * 0.37) * 0.32)

        let p22x = twoThirds + amp * Float(cos(phase * 0.67 + 0.5) * 0.72 + sin(phase * 1.07) * 0.28)
        let p22y = twoThirds + amp * Float(sin(phase * 0.85 + 2.9) * 0.66 + cos(phase * 0.51) * 0.34)

        return [
            SIMD2<Float>(0.0, 0.0), SIMD2<Float>(third, 0.0), SIMD2<Float>(twoThirds, 0.0), SIMD2<Float>(1.0, 0.0),
            SIMD2<Float>(0.0, third), SIMD2<Float>(p11x, p11y), SIMD2<Float>(p21x, p21y), SIMD2<Float>(1.0, third),
            SIMD2<Float>(0.0, twoThirds), SIMD2<Float>(p12x, p12y), SIMD2<Float>(p22x, p22y), SIMD2<Float>(1.0, twoThirds),
            SIMD2<Float>(0.0, 1.0), SIMD2<Float>(third, 1.0), SIMD2<Float>(twoThirds, 1.0), SIMD2<Float>(1.0, 1.0),
        ]
    }

    @MainActor
    private func refreshBackdropIfNeeded() async {
        guard let track, let key = cacheKey else { return }
        if let hit = DesktopNowPlayingBackdropCache.shared.cached(for: key) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.0)) {
                retainedBlurredImage = hit.blurredImage
                activePalette = hit.palette
            }
            return
        }
        let source: QipaoImage?
        if let existing = liveSourceImage {
            source = existing
        } else {
            source = await CoverArtwork.shared.load(track: track, side: 300)
        }
        guard let source, !Task.isCancelled else { return }
        if let baked = await DesktopNowPlayingBackdropCache.shared.prebake(image: source, key: key),
           !Task.isCancelled {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.0)) {
                retainedBlurredImage = baked.blurredImage
                activePalette = baked.palette
            }
        }
    }
}

private struct BackdropRequest: Equatable {
    let trackID: String?
    let coverID: String?
}

/// 播放页标题栏左侧收起与迷你模式液态玻璃按钮组。
struct DesktopNowPlayingWindowControls: View {
    let close: () -> Void
    let openMiniPlayer: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            chromeButton("收起播放页", systemImage: "xmark", action: close)
            if let openMiniPlayer {
                chromeButton("迷你播放器", systemImage: "pip.exit", action: openMiniPlayer)
            }
        }
        .frame(width: openMiniPlayer == nil ? 26 : 58, height: 26)
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(.white)
        .modifier(DesktopNowPlayingGlassCapsule())
    }

    private func chromeButton(_ title: String, systemImage: String,
                              action: @escaping () -> Void) -> some View {
        let labelText = tr(title)
        return Button(action: action) {
            Label(labelText, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 22, height: 22)
                .contentShape(.circle)
        }
        .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 22, overDarkBackdrop: true))
        .accessibilityLabel(Text(labelText))
        .help(labelText)
    }
}

/// 播放页标题栏右侧音量滑块与静音液态玻璃胶囊。
struct DesktopNowPlayingVolumeControl: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var volumeBeforeMute: Float?

    var body: some View {
        let _ = AppLocalization.shared.language
        HStack(spacing: 4) {
            slider
            Button(action: toggleMute) {
                Label(tr(volumeLabel), systemImage: volumeSymbol)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 12.5, weight: .semibold))
                    .contentTransition(
                        reduceMotion ? .identity : .symbolEffect(.replace, options: .speed(1.6))
                    )
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 22, overDarkBackdrop: true))
            .accessibilityLabel(Text(tr(volumeLabel)))
            .help(tr(volumeLabel))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .frame(height: 26)
        .modifier(DesktopNowPlayingGlassCapsule())
    }

    @ViewBuilder private var slider: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            volumeSlider.sliderThumbVisibility(.visible)
        } else {
            volumeSlider
        }
        #else
        volumeSlider
        #endif
    }

    private var volumeSlider: some View {
        Slider(
            value: Binding(
                get: { Double(player.volume) },
                set: { player.volume = Float($0) }
            ),
            in: 0...1
        )
        .tint(.white)
        .controlSize(.mini)
        .frame(width: 130, height: 22)
        .contentShape(.rect)
        .accessibilityLabel(Text(tr("音量")))
    }

    private var volumeLabel: String {
        player.volume > 0.001 ? "静音" : "取消静音"
    }

    private var volumeSymbol: String {
        switch player.volume {
        case ...0.001: "speaker.slash.fill"
        case ..<0.35: "speaker.wave.1.fill"
        case ..<0.7: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    private func toggleMute() {
        if let before = volumeBeforeMute {
            player.volume = before
            volumeBeforeMute = nil
        } else {
            volumeBeforeMute = max(player.volume, 0.2)
            player.volume = 0
        }
    }
}

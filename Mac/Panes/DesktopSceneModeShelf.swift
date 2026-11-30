import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Authentic Qipao `SceneMode` (`听歌模式`) + `DiscoverMix` (`探索更多新模式`) shelves,
/// upgraded with Coda × Apple Music Liquid Glass pills, interactive glass cards, and spring choreography.
struct DesktopSceneModeSection: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpandedAllModes = false
    @State private var isLoadingMoreRadios = false

    private var displayedModes: [QipaoSceneModeItem] {
        if isExpandedAllModes {
            return catalog.sceneModes
        }
        return Array(catalog.sceneModes.prefix(10))
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 28) {
            // 1. Official Qipao Scene & Mood Modes (`常用模式` / `场景音乐`)
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .center, spacing: 10) {
                    Text(tr("听歌模式"))
                        .font(.system(size: 19, weight: .bold))

                    Text(tr("场景与心情电台"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if catalog.sceneModes.count > 10 {
                        Button {
                            withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                                isExpandedAllModes.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(isExpandedAllModes ? tr("收起") : tr("全部 \(catalog.sceneModes.count) 种模式"))
                                Image(systemName: isExpandedAllModes ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .catalogGlassActionButton()
                        .controlSize(.small)
                    }
                }

                CatalogCodaGlassGroup(spacing: 12) {
                    DesktopAdaptiveGridLayout(
                        minItemWidth: 148,
                        maxItemWidth: 215,
                        horizontalSpacing: 12,
                        verticalSpacing: 12
                    ) {
                        ForEach(displayedModes) { mode in
                            let isActive = catalog.activeSceneModeID == mode.id
                            QipaoFeedModePill(
                                mode: mode,
                                isActive: isActive
                            ) {
                                let player = model.player
                                Task {
                                    await catalog.playSceneMode(mode, player: player, library: library)
                                }
                            }
                        }
                    }
                }
                .clipped()
            }

            // 2. Official Qipao Discover Mix Radios (`探索更多新模式`)
            if !catalog.discoverRadios.isEmpty {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(tr("探索更多新模式"))
                            .font(.system(size: 19, weight: .bold))
                        Spacer()
                        Button {
                            isLoadingMoreRadios = true
                            Task {
                                await catalog.loadMoreDiscoverRadios()
                                isLoadingMoreRadios = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tr(isLoadingMoreRadios ? "加载中…" : "加载更多电台"))
                            }
                        }
                        .catalogGlassActionButton()
                        .controlSize(.small)
                        .disabled(isLoadingMoreRadios)
                    }

                    DesktopAdaptiveGridLayout(
                        minItemWidth: 176,
                        maxItemWidth: 252,
                        horizontalSpacing: 16,
                        verticalSpacing: 16
                    ) {
                        ForEach(catalog.discoverRadios.prefix(12)) { radio in
                            let isActive = catalog.activeRadioID == radio.id
                            QipaoDiscoverRadioCard(
                                radio: radio,
                                isActive: isActive
                            ) {
                                let player = model.player
                                Task {
                                    await catalog.playDiscoverRadio(radio, player: player, library: library)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Synchronous single-pass adaptive grid (`SwiftUI.Layout`) so expanding/collapsing `听歌模式` (`全部 / 收起`)
/// updates `ScrollView` content height instantaneously on every frame without `LazyVGrid`'s delayed blank gap.
private struct DesktopAdaptiveGridLayout: Layout {
    var minItemWidth: CGFloat
    var maxItemWidth: CGFloat
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let containerWidth = max(proposal.width ?? 640, minItemWidth)
        let cols = max(1, Int((containerWidth + horizontalSpacing) / (minItemWidth + horizontalSpacing)))
        let rawWidth = (containerWidth - CGFloat(cols - 1) * horizontalSpacing) / CGFloat(cols)
        let itemWidth = min(max(rawWidth, minItemWidth), maxItemWidth)
        let rows = (subviews.count + cols - 1) / cols
        var totalHeight: CGFloat = 0

        for r in 0..<rows {
            let start = r * cols
            let end = min(start + cols, subviews.count)
            var rowHeight: CGFloat = 0
            for idx in start..<end {
                let h = subviews[idx].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height
                if h > rowHeight { rowHeight = h }
            }
            totalHeight += rowHeight
            if r + 1 < rows { totalHeight += verticalSpacing }
        }
        return CGSize(width: containerWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let containerWidth = max(bounds.width, minItemWidth)
        let cols = max(1, Int((containerWidth + horizontalSpacing) / (minItemWidth + horizontalSpacing)))
        let rawWidth = (containerWidth - CGFloat(cols - 1) * horizontalSpacing) / CGFloat(cols)
        let itemWidth = min(max(rawWidth, minItemWidth), maxItemWidth)
        let rows = (subviews.count + cols - 1) / cols
        var y = bounds.minY

        for r in 0..<rows {
            let start = r * cols
            let end = min(start + cols, subviews.count)
            var rowHeight: CGFloat = 0
            for idx in start..<end {
                let h = subviews[idx].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height
                if h > rowHeight { rowHeight = h }
            }
            for idx in start..<end {
                let col = idx - start
                let x = bounds.minX + CGFloat(col) * (itemWidth + horizontalSpacing)
                subviews[idx].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: itemWidth, height: rowHeight)
                )
            }
            y += rowHeight + verticalSpacing
        }
    }
}

/// Faithful Liquid Glass translation of Qipao's `FeedModeItem` (`height: 48pt`, `borderRadius: 12pt`, `24×24` official PNG icon,
/// Coda high-contrast active/hover state, tactile spring press, and live animated 3-bar equalizer).
struct QipaoFeedModePill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let mode: QipaoSceneModeItem
    let isActive: Bool
    private let explicitIsPlaying: Bool?
    let action: () -> Void

    @State private var isHovered = false
    @State private var remoteIconImage: NSImage?

    init(
        mode: QipaoSceneModeItem,
        isActive: Bool,
        isPlaying: Bool? = nil,
        action: @escaping () -> Void
    ) {
        self.mode = mode
        self.isActive = isActive
        self.explicitIsPlaying = isPlaying
        self.action = action
    }

    private var isInverted: Bool {
        isActive || isHovered
    }

    var body: some View {
        Button(action: action) {
            let row = HStack(spacing: 10) {
                leadingIconView
                    .frame(width: 24, height: 24)

                Text(mode.localizedTitle)
                    .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            .frame(height: 48)

            pillSurface(row)
                .contentShape(.rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.96))
        .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
        .shadow(
            color: .black.opacity(isInverted ? 0.16 : 0.04),
            radius: isInverted ? 10 : 4,
            y: isInverted ? 4 : 1.5
        )
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : CatalogCodaMotion.cardHover) {
                isHovered = hovering
            }
        }
        .task(id: mode.iconURL?.absoluteString ?? mode.id) {
            if let url = mode.iconURL {
                remoteIconImage = await CoverArtwork.shared.load(url: url, side: 48)
            }
        }
    }

    @ViewBuilder
    private func pillSurface<V: View>(_ content: V) -> some View {
        if isInverted {
            let invertedFill = colorScheme == .dark
                ? Color(red: 0.95, green: 0.96, blue: 0.98)
                : Color(red: 0.07, green: 0.075, blue: 0.09)
            content
                .background(invertedFill, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.white.opacity(colorScheme == .dark ? 0.45 : 0.18), lineWidth: 0.7)
                }
        } else {
            content
                .background(Color.primary.opacity(0.03), in: .rect(cornerRadius: 12, style: .continuous))
                .catalogLiquidGlassRect(cornerRadius: 12, interactive: true)
        }
    }

    private var foregroundColor: Color {
        if isInverted {
            return colorScheme == .dark ? Color(red: 0.06, green: 0.065, blue: 0.08) : .white
        }
        return Color.primary.opacity(0.90)
    }

    @ViewBuilder private var leadingIconView: some View {
        if isActive {
            ActiveFeedModeLeadingIconLeaf(
                explicitIsPlaying: explicitIsPlaying,
                isHovered: isHovered,
                foregroundColor: foregroundColor
            )
        } else if isHovered {
            Image(systemName: (explicitIsPlaying == true) ? "pause.fill" : "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(foregroundColor)
                .contentTransition(.symbolEffect(.replace))
        } else if let iconImage = resolvedNativeIcon {
            Image(nsImage: iconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 24, height: 24)
                .colorInvertIfNeeded(shouldInvert: colorScheme == .light)
        } else {
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var resolvedNativeIcon: NSImage? {
        if let b64 = mode.embeddedIconBase64,
           let cached = QipaoEmbeddedModeIconCache.image(forKey: mode.id, base64: b64) {
            return cached
        }
        if let remoteIconImage {
            return remoteIconImage
        }
        if let url = mode.iconURL {
            return CoverArtwork.shared.cachedImage(forURL: url, side: 48)
        }
        return nil
    }
}

/// 激活态模式胶囊图标叶节点，仅当前激活项订阅播放器状态。
private struct ActiveFeedModeLeadingIconLeaf: View {
    @EnvironmentObject private var player: Player
    let explicitIsPlaying: Bool?
    let isHovered: Bool
    let foregroundColor: Color

    var body: some View {
        let playing = explicitIsPlaying ?? player.isPlaying
        if isHovered {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(foregroundColor)
                .contentTransition(.symbolEffect(.replace))
        } else {
            QipaoSoundWaveBars(isPlaying: playing, color: foregroundColor)
        }
    }
}

private extension View {
    @ViewBuilder
    func colorInvertIfNeeded(shouldInvert: Bool) -> some View {
        if shouldInvert {
            self.colorInvert()
        } else {
            self
        }
    }
}

@MainActor
private enum QipaoEmbeddedModeIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let store = NSCache<NSString, NSImage>()
        store.countLimit = 48
        return store
    }()

    static func image(forKey key: String, base64: String) -> NSImage? {
        let nsKey = key as NSString
        if let hit = cache.object(forKey: nsKey) { return hit }
        guard let data = Data(base64Encoded: base64),
              let img = NSImage(data: data) else {
            return nil
        }
        cache.setObject(img, forKey: nsKey)
        return img
    }
}

/// Faithful Apple Music × Liquid Glass translation of Qipao's `DiscoverMixItem` (`3:2` card with server `dominantHexRGB` backdrop & masked cover).
struct QipaoDiscoverRadioCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let radio: QipaoDiscoverRadio
    let isActive: Bool
    private let explicitIsPlaying: Bool?
    private let baseTint: Color
    let action: () -> Void

    @State private var isHovered = false

    init(
        radio: QipaoDiscoverRadio,
        isActive: Bool,
        isPlaying: Bool? = nil,
        action: @escaping () -> Void
    ) {
        self.radio = radio
        self.isActive = isActive
        self.explicitIsPlaying = isPlaying
        self.baseTint = Self.parseTint(hex: radio.dominantHexRGB)
        self.action = action
    }

    private static func parseTint(hex: String?) -> Color {
        guard var raw = hex, !raw.isEmpty else {
            return Color(rgb: 0x2C3440)
        }
        if raw.hasPrefix("#") {
            raw.removeFirst()
        }
        if let parsed = UInt32(raw, radix: 16) {
            return Color(rgb: parsed)
        }
        return Color(rgb: 0x2C3440)
    }

    private static let artworkFadeMask = LinearGradient(
        colors: [
            Color.clear,
            Color.black.opacity(0.16),
            Color.black.opacity(0.56),
            Color.black.opacity(0.90),
            Color.black,
            Color.black
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    private static let bottomScrim = LinearGradient(
        colors: [.clear, .black.opacity(0.56)],
        startPoint: .top,
        endPoint: .bottom
    )

    var body: some View {
        Button(action: action) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    radioBackdrop(size: geo.size)

                    if isActive {
                        ActiveDiscoverRadioWaveLeaf(explicitIsPlaying: explicitIsPlaying)
                            .padding(12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(radio.localizedTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        if let sub = radio.localizedSubtitle, !sub.isEmpty {
                            Text(sub)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                        }
                    }
                    .padding(14)

                    if isHovered {
                        hoverPlayOverlay
                    }
                }
            }
            .aspectRatio(3 / 2, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isActive ? 0.55 : (isHovered ? 0.32 : 0.16)),
                                .white.opacity(0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isActive ? 1.2 : 0.7
                    )
            }
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
        .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
        .shadow(
            color: .black.opacity(isHovered ? 0.22 : 0.09),
            radius: isHovered ? 16 : 6,
            y: isHovered ? 7 : 3
        )
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : CatalogCodaMotion.cardHover) {
                isHovered = hovering
            }
        }
    }

    private func radioBackdrop(size: CGSize) -> some View {
        let artSide = max(size.width * 0.84, 180)
        let leftTintScrim = LinearGradient(
            colors: [
                baseTint.opacity(0.64),
                baseTint.opacity(0.26),
                Color.clear,
                Color.clear
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        return ZStack {
            baseTint

            DesktopArtworkView(url: radio.coverURL, side: artSide, cornerRadius: 0, showsSpecularRim: false)
                .frame(width: size.width, height: size.height)
                .scaleEffect(1.18)
                .blur(radius: 26)
                .opacity(0.42)

            HStack(spacing: 0) {
                Spacer(minLength: 0)
                DesktopArtworkView(url: radio.coverURL, side: artSide, cornerRadius: 0, showsSpecularRim: false)
                    .frame(width: size.width * 0.84, height: size.height)
                    .scaleEffect(isHovered && !reduceMotion ? 1.04 : 1.0)
                    .mask(Self.artworkFadeMask)
            }

            leftTintScrim

            Self.bottomScrim
        }
    }

    private var hoverPlayOverlay: some View {
        ZStack {
            Color.black.opacity(0.24)
            Group {
                if isActive {
                    ActiveDiscoverRadioHoverIconLeaf(explicitIsPlaying: explicitIsPlaying)
                } else {
                    Image(systemName: (explicitIsPlaying == true) ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .modifier(
                CatalogCodaCircleGlassModifier(
                    diameter: 42,
                    isHighlighted: false,
                    isHovered: true
                )
            )
            .environment(\.colorScheme, .dark)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.scale(scale: 0.88).combined(with: .opacity))
    }
}

/// 激活态探索电台声波叶节点，避免未激活卡片订阅播放器状态。
private struct ActiveDiscoverRadioWaveLeaf: View {
    @EnvironmentObject private var player: Player
    let explicitIsPlaying: Bool?

    var body: some View {
        QipaoSoundWaveBars(isPlaying: explicitIsPlaying ?? player.isPlaying, color: .white)
    }
}

/// 激活态探索电台悬停播放图标叶节点。
private struct ActiveDiscoverRadioHoverIconLeaf: View {
    @EnvironmentObject private var player: Player
    let explicitIsPlaying: Bool?

    var body: some View {
        Image(systemName: (explicitIsPlaying ?? player.isPlaying) ? "pause.fill" : "play.fill")
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
    }
}

/// Crisp 3-bar equalizer matching Qipao's `SoundWave` indicator.
/// Rendered inside a fixed `14×14` `Canvas` so phase updates trigger zero AutoLayout / `ForEach` layout passes.
struct QipaoSoundWaveBars: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isPlaying: Bool
    let color: Color

    @State private var isOnScreen = true
    @State private var isInViewport = true

    private var isAnimating: Bool {
        isPlaying && isOnScreen && isInViewport && !model.ui.isMainWindowOccluded && !reduceMotion
    }

    var body: some View {
        Group {
            if isAnimating {
                TimelineView(.animation(minimumInterval: 0.14, paused: false)) { context in
                    barsCanvas(active: true, time: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                barsCanvas(active: false, time: 0)
            }
        }
        .frame(width: 14, height: 14)
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .onScrollVisibilityChange(threshold: 0.01) { visible in
            if isInViewport != visible {
                isInViewport = visible
            }
        }
    }

    private func barsCanvas(active: Bool, time: TimeInterval) -> some View {
        Canvas { ctx, size in
            let barWidth: CGFloat = 2.4
            let spacing: CGFloat = 2.2
            let totalWidth = barWidth * 3 + spacing * 2
            let originX = (size.width - totalWidth) * 0.5
            for idx in 0..<3 {
                let fraction: CGFloat
                if active {
                    let phase = sin(time * 7.2 + Double(idx) * 1.9)
                    fraction = CGFloat(0.35 + 0.65 * abs(phase))
                } else {
                    fraction = idx == 1 ? 0.75 : 0.42
                }
                let barHeight = max(3, 13 * fraction)
                let x = originX + CGFloat(idx) * (barWidth + spacing)
                let rect = CGRect(x: x, y: size.height - barHeight, width: barWidth, height: barHeight)
                ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth * 0.5), with: .color(color))
            }
        }
        .frame(width: 14, height: 14)
    }
}

/// Unified 3-Tab Qipao Audio Studio (`预设音效` | `10段均衡` | `K歌伴奏`) popover.
struct QipaoAudioEffectPopover: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        DesktopAudioStudioView(initialTab: .presets)
            .environmentObject(player)
    }
}

/// Official Qipao `SoundQualityPanel` + `倍速播放` + `音频输出设备` live telemetry & Liquid Glass control popover.
struct QipaoSoundQualityPopover: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var speedPillNamespace
    @State private var outputDevices: [AudioOutputDeviceItem] = []

    private var streamSpecSummary: String {
        var parts: [String] = []
        if !player.activeCodecName.isEmpty {
            parts.append(player.activeCodecName)
        } else if let q = player.activeQuality {
            parts.append(q == .lossless || q == .hiRes ? "FLAC" : "AAC")
        }
        if player.activeSourceSampleRateHz >= 8_000 {
            parts.append(BitPerfectSampleRateMatcher.formatKHz(player.activeSourceSampleRateHz))
        }
        if player.activeSourceBitDepth > 0 {
            parts.append("\(player.activeSourceBitDepth)-bit")
        }
        if player.activeBitrateKbps > 0 {
            parts.append("\(player.activeBitrateKbps) kbps")
        }
        if player.activeStreamBytes > 0 {
            let mb = Double(player.activeStreamBytes) / (1024.0 * 1024.0)
            parts.append(String(format: "%.1f MB", mb))
        }
        return parts.isEmpty ? tr("实时 CENC 原生无损音频管线") : parts.joined(separator: "  ·  ")
    }

    private var hardwareClockLine: String? {
        let dacHz = player.activeHardwareSampleRateHz
        guard dacHz >= 8_000 else { return nil }
        let dacText = "DAC \(BitPerfectSampleRateMatcher.formatKHz(dacHz))"
        if player.isCurrentOutputBluetooth {
            return "\(dacText)  ·  \(tr("蓝牙固定时钟"))"
        }
        if player.activeSourceSampleRateHz >= 8_000 {
            let srcText = BitPerfectSampleRateMatcher.formatKHz(player.activeSourceSampleRateHz)
            let isExact = abs(player.activeSourceSampleRateHz - dacHz) < 1.0
            let tag = player.isBitPerfectSampleRateEnabled && isExact ? "Bit-Perfect" : tr("输出时钟")
            return "\(srcText) → \(dacText)  ·  \(tag)"
        }
        return "\(tr("输出时钟")) \(dacText)"
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.badge.magnifyingglass")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(QipaoBrandTokens.sodaMint)

                    Text(
                        player.current?.isVideoMedia == true
                            ? tr("高清视频原声")
                            : (player.activeQuality?.displayTitle ?? tr("本地原盘音频"))
                    )
                    .font(.system(size: 13, weight: .bold))

                    Spacer()

                    if player.audioEffect != .off {
                        Text(player.audioEffect.displayTitle)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(MusicTint.accent.opacity(0.12), in: .capsule)
                    }
                }

                Text(streamSpecSummary)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)

                if let clockLine = hardwareClockLine {
                    Text(clockLine)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(
                            player.isBitPerfectSampleRateEnabled && !player.isCurrentOutputBluetooth
                                ? QipaoBrandTokens.sodaMint
                                : Color.secondary.opacity(0.85)
                        )
                }
            }
            .padding(11)
            .catalogLiquidGlassRect(cornerRadius: 11)

            VStack(alignment: .leading, spacing: 5) {
                Text(tr("音质选择"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(QipaoAudioQuality.allCases) { tier in
                    let isSelected = player.preferredQuality == tier
                    Button {
                        withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                            player.preferredQuality = tier
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(tier.displayTitle)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(.primary)

                            if tier.requiredVIPTier != .none {
                                QipaoCommentVIPBadge(tier: tier.requiredVIPTier)
                                    .scaleEffect(0.86)
                            }

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(MusicTint.accent)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(
                            isSelected ? MusicTint.accent.opacity(0.11) : Color.primary.opacity(0.02),
                            in: .rect(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr("倍速播放（保持原调）"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if player.playbackRate != 1.0 {
                        Button(tr("重置 1.0x")) {
                            withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                                player.playbackRate = 1.0
                            }
                        }
                        .catalogGlassActionButton()
                        .controlSize(.mini)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(QipaoPlaybackSpeed.allCases) { speed in
                        let selected = abs(player.playbackRate - speed.rawValue) < 0.02
                        Button {
                            withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                                player.playbackRate = speed.rawValue
                            }
                        } label: {
                            Text(speed.label)
                                .font(.system(size: 11.5, weight: selected ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(selected ? MusicTint.onAccent : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5.5)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(MusicTint.accent)
                                            .matchedGeometryEffect(id: "qualitySpeedPill", in: speedPillNamespace)
                                    }
                                }
                                .contentShape(.capsule)
                        }
                        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.95))
                    }
                }
                .padding(3)
                .catalogLiquidGlassCapsule(interactive: false)
            }

            if !outputDevices.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(tr("音频输出设备"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Spacer()

                        HStack(spacing: 5) {
                            Text(tr("原生采样率直通"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)

                            Toggle("", isOn: $player.isBitPerfectSampleRateEnabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                        }
                    }

                    ForEach(outputDevices) { dev in
                        Button {
                            player.selectAudioOutputDevice(dev.id)
                            outputDevices = OutputDeviceMonitor.availableOutputDevices()
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: dev.name.localizedCaseInsensitiveContains("AirPods") ? "airpodspro" : "hifispeaker")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(dev.isCurrentDefault ? MusicTint.accent : .secondary)
                                    .frame(width: 16)

                                Text(dev.name)
                                    .font(.system(size: 12, weight: dev.isCurrentDefault ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer()

                                if dev.isCurrentDefault {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(MusicTint.accent)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                dev.isCurrentDefault ? MusicTint.accent.opacity(0.10) : Color.clear,
                                in: .rect(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
                    }
                }
            }

            Divider()

            Button {
                model.floatingLyrics.toggle()
            } label: {
                HStack {
                    Label(
                        tr(lyricsPrefs.desktopLyricsEnabled ? "关闭桌面歌词" : "开启桌面歌词"),
                        systemImage: "captions.bubble"
                    )
                    .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Text("⌘⇧D")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .catalogLiquidGlassRect(cornerRadius: 9, interactive: true)
                .contentShape(.rect(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
        }
        .padding(14)
        .frame(width: 312)
        .onAppear {
            player.refreshAudioOutputDeviceState()
            outputDevices = OutputDeviceMonitor.availableOutputDevices()
        }
    }
}

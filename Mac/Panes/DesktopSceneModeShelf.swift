import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Authentic Qipao `SceneMode` (`听歌模式`) + `DiscoverMix` (`探索更多新模式`) shelves,
/// using official Qipao transparent Retina PNG icons (`FamiliarModePng`, `FreshModePng`, and `url_info` `-resize` PNGs).
struct DesktopSceneModeSection: View {
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpandedAllModes = false

    private var displayedModes: [QipaoSceneModeItem] {
        if isExpandedAllModes {
            return catalog.sceneModes
        }
        return Array(catalog.sceneModes.prefix(10))
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 26) {
            // 1. Official Qipao Scene & Mood Modes (`常用模式` / `场景音乐`)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("听歌模式"))
                        .font(.system(size: 17, weight: .bold))

                    Text(tr("场景与心情电台"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if catalog.sceneModes.count > 10 {
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.02)) {
                                isExpandedAllModes.toggle()
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(isExpandedAllModes ? tr("收起") : tr("全部 \(catalog.sceneModes.count) 种模式"))
                                Image(systemName: isExpandedAllModes ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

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
                            isActive: isActive,
                            isPlaying: isActive && player.isPlaying
                        ) {
                            Task {
                                await catalog.playSceneMode(mode, player: player, library: library)
                            }
                        }
                    }
                }
                .clipped()
            }

            // 2. Official Qipao Discover Mix Radios (`探索更多新模式`)
            if !catalog.discoverRadios.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(tr("探索更多新模式"))
                            .font(.system(size: 17, weight: .bold))
                        Spacer()
                        Button(tr("加载更多电台")) {
                            Task { await catalog.loadMoreDiscoverRadios() }
                        }
                        .buttonStyle(.link)
                        .controlSize(.small)
                    }

                    DesktopAdaptiveGridLayout(
                        minItemWidth: 175,
                        maxItemWidth: 250,
                        horizontalSpacing: 16,
                        verticalSpacing: 16
                    ) {
                        ForEach(catalog.discoverRadios.prefix(12)) { radio in
                            let isActive = catalog.activeRadioID == radio.id
                            QipaoDiscoverRadioCard(
                                radio: radio,
                                isActive: isActive,
                                isPlaying: isActive && player.isPlaying
                            ) {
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

/// Faithful native translation of Qipao's `FeedModeItem` (`height: 48pt`, `borderRadius: 12pt`, `24x24` official PNG icon,
/// inverted contrast state on active/hover, and live animated 3-bar equalizer).
struct QipaoFeedModePill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let mode: QipaoSceneModeItem
    let isActive: Bool
    let isPlaying: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var remoteIconImage: NSImage?

    private var isInverted: Bool {
        isActive || isHovered
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                leadingIconView
                    .frame(width: 24, height: 24)

                Text(mode.localizedTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 48)
            .background(backgroundColor, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                if !isInverted {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
            }
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered && !reduceMotion ? 1.014 : 1)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .task(id: mode.iconURL?.absoluteString ?? mode.id) {
            if let url = mode.iconURL {
                remoteIconImage = await CoverArtwork.shared.load(url: url, side: 48)
            }
        }
    }

    private var backgroundColor: Color {
        if isInverted {
            return colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.88)
        }
        return Color.primary.opacity(0.065)
    }

    private var foregroundColor: Color {
        if isInverted {
            return colorScheme == .dark ? .black : .white
        }
        return Color.primary.opacity(0.88)
    }

    @ViewBuilder private var leadingIconView: some View {
        if isHovered {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(foregroundColor)
        } else if isActive {
            QipaoSoundWaveBars(isPlaying: isPlaying, color: foregroundColor)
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
    private static var cache: [String: NSImage] = [:]

    static func image(forKey key: String, base64: String) -> NSImage? {
        if let hit = cache[key] { return hit }
        guard let data = Data(base64Encoded: base64),
              let img = NSImage(data: data) else {
            return nil
        }
        cache[key] = img
        return img
    }
}

/// Faithful native translation of Qipao's `DiscoverMixItem` (`3:2` card with server `dominantHexRGB` backdrop & masked cover).
struct QipaoDiscoverRadioCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let radio: QipaoDiscoverRadio
    let isActive: Bool
    let isPlaying: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var baseTint: Color {
        if let hex = radio.dominantHexRGB, let parsed = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) {
            return Color(rgb: parsed)
        }
        return Color(rgb: 0x2C3440)
    }

    var body: some View {
        Button(action: action) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    baseTint

                    HStack(spacing: 0) {
                        Spacer(minLength: geo.size.width * 0.24)
                        DesktopArtworkView(url: radio.coverURL, side: max(geo.size.height, 130), cornerRadius: 0)
                            .frame(width: geo.size.width * 0.76, height: geo.size.height)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: .black.opacity(0.65), location: 0.36),
                                        .init(color: .black, location: 1.0)
                                    ],
                                    startPoint: .bottomLeading,
                                    endPoint: .topTrailing
                                )
                            )
                    }

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    if isActive {
                        QipaoSoundWaveBars(isPlaying: isPlaying, color: .white)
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
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        }
                    }
                    .padding(13)

                    if isHovered {
                        Color.black.opacity(0.32)
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.opacity)
                    }
                }
            }
            .aspectRatio(3 / 2, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(isActive ? 0.45 : 0.08), lineWidth: isActive ? 1.2 : 0.5)
            }
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

/// Crisp 3-bar equalizer matching Qipao's `SoundWave` indicator.
/// Rendered inside a fixed `14×14` `Canvas` so phase updates trigger zero AutoLayout / `ForEach` layout passes.
struct QipaoSoundWaveBars: View {
    @Environment(DesktopAppModel.self) private var model
    let isPlaying: Bool
    let color: Color

    var body: some View {
        let active = isPlaying && !model.ui.isMainWindowOccluded
        TimelineView(.animation(minimumInterval: 0.14, paused: !active)) { context in
            let t = active ? context.date.timeIntervalSinceReferenceDate : 0.4
            Canvas { ctx, size in
                let barWidth: CGFloat = 2.4
                let spacing: CGFloat = 2.2
                let totalWidth = barWidth * 3 + spacing * 2
                let originX = (size.width - totalWidth) * 0.5
                for idx in 0..<3 {
                    let phase = sin(t * 7.2 + Double(idx) * 1.9)
                    let fraction = active ? CGFloat(0.35 + 0.65 * abs(phase)) : (idx == 1 ? 0.75 : 0.42)
                    let barHeight = max(3, 13 * fraction)
                    let x = originX + CGFloat(idx) * (barWidth + spacing)
                    let rect = CGRect(x: x, y: size.height - barHeight, width: barWidth, height: barHeight)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth * 0.5), with: .color(color))
                }
            }
            .frame(width: 14, height: 14)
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

/// Official Qipao `SoundQualityPanel` + `倍速播放` + `音频输出设备` live telemetry & control popover.
struct QipaoSoundQualityPopover: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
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
                            .padding(.horizontal, 6)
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
            .padding(10)
            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("音质选择"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(QipaoAudioQuality.allCases) { tier in
                    let isSelected = player.preferredQuality == tier
                    Button {
                        player.preferredQuality = tier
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
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? MusicTint.accent.opacity(0.10) : Color.clear,
                            in: .rect(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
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
                            player.playbackRate = 1.0
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MusicTint.accent)
                    }
                }

                HStack(spacing: 5) {
                    ForEach(QipaoPlaybackSpeed.allCases) { speed in
                        let selected = abs(player.playbackRate - speed.rawValue) < 0.02
                        Button {
                            player.playbackRate = speed.rawValue
                        } label: {
                            Text(speed.label)
                                .font(.system(size: 11.5, weight: selected ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(selected ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? AnyShapeStyle(MusicTint.accent) : AnyShapeStyle(Color.primary.opacity(0.06)),
                                    in: .rect(cornerRadius: 6, style: .continuous)
                                )
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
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
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background(
                                dev.isCurrentDefault ? MusicTint.accent.opacity(0.09) : Color.clear,
                                in: .rect(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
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
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 308)
        .onAppear {
            player.refreshAudioOutputDeviceState()
            outputDevices = OutputDeviceMonitor.availableOutputDevices()
        }
    }
}

import AppKit
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Authentic Qishui Music `SceneMode` (`听歌模式`) + `DiscoverMix` (`探索更多新模式`) shelves,
/// using official Qishui transparent Retina PNG icons (`FamiliarModePng`, `FreshModePng`, and `url_info` `-resize` PNGs).
struct DesktopSceneModeSection: View {
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpandedAllModes = false

    private var displayedModes: [QishuiSceneModeItem] {
        if isExpandedAllModes {
            return catalog.sceneModes
        }
        return Array(catalog.sceneModes.prefix(10))
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 26) {
            // 1. Official Qishui Scene & Mood Modes (`常用模式` / `场景音乐`)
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
                        QishuiFeedModePill(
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

            // 2. Official Qishui Discover Mix Radios (`探索更多新模式`)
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
                            QishuiDiscoverRadioCard(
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

/// Faithful native translation of Qishui's `FeedModeItem` (`height: 48pt`, `borderRadius: 12pt`, `24x24` official PNG icon,
/// inverted contrast state on active/hover, and live animated 3-bar equalizer).
struct QishuiFeedModePill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let mode: QishuiSceneModeItem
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
            QishuiSoundWaveBars(isPlaying: isPlaying, color: foregroundColor)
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
           let cached = QishuiEmbeddedModeIconCache.image(forKey: mode.id, base64: b64) {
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
private enum QishuiEmbeddedModeIconCache {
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

/// Faithful native translation of Qishui's `DiscoverMixItem` (`3:2` card with server `dominantHexRGB` backdrop & masked cover).
struct QishuiDiscoverRadioCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let radio: QishuiDiscoverRadio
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
                        QishuiSoundWaveBars(isPlaying: isPlaying, color: .white)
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

/// Crisp 3-bar equalizer matching Qishui's `SoundWave` indicator.
struct QishuiSoundWaveBars: View {
    let isPlaying: Bool
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !isPlaying)) { context in
            let t = isPlaying ? context.date.timeIntervalSinceReferenceDate : 0.4
            HStack(alignment: .bottom, spacing: 2.2) {
                ForEach(0..<3, id: \.self) { idx in
                    let phase = sin(t * 7.2 + Double(idx) * 1.9)
                    let fraction = isPlaying ? CGFloat(0.35 + 0.65 * abs(phase)) : (idx == 1 ? 0.75 : 0.42)
                    Capsule()
                        .fill(color)
                        .frame(width: 2.4, height: max(3, 13 * fraction))
                }
            }
            .frame(width: 14, height: 14, alignment: .bottom)
        }
    }
}

/// Native 2-column Qishui `AudioEffectSelectMenu` (`汽水音效`) popover without promotional banners.
struct QishuiAudioEffectPopover: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("汽水音效"))
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if player.audioEffect != .off {
                    Text(tr("实时生效中"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(QishuiBrandTokens.sodaMint)
                }
            }
            .padding(.horizontal, 4)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(QishuiAudioEffect.allCases) { preset in
                    let isSelected = player.audioEffect == preset
                    Button {
                        player.audioEffect = preset
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(preset.displayTitle)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Text(preset.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14))
                                .foregroundStyle(isSelected ? MusicTint.accent : Color.secondary.opacity(0.4))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(
                            isSelected ? MusicTint.accent.opacity(0.11) : Color.primary.opacity(0.045),
                            in: .rect(cornerRadius: 8, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    isSelected ? MusicTint.accent.opacity(0.45) : Color.primary.opacity(0.06),
                                    lineWidth: 0.75
                                )
                        }
                        .contentShape(.rect(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $player.isChorusPreviewMode) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(tr("副歌巡航模式（抢先听高潮）"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(tr("自动从每首歌的副歌起点播放，副歌结束后平滑切至下一首"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if let chorus = player.effectiveChorus {
                    let s = Int(chorus.start)
                    let e = Int(chorus.start + chorus.duration)
                    let windowStr = String(format: "%d:%02d – %d:%02d", s / 60, s % 60, e / 60, e % 60)
                    HStack {
                        Text(tr("当前高潮段落 \(windowStr)"))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            player.seekToChorus()
                        } label: {
                            Text(tr("立即跳至副歌"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(MusicTint.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()
                    .padding(.vertical, 2)

                Toggle(isOn: $player.isLoudnessNormalizationEnabled) {
                    HStack {
                        Text(tr("智能音量均衡"))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 8) {
                    Text(tr("无缝淡入淡出"))
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { Int(player.crossfadeSeconds.rounded()) },
                        set: { player.crossfadeSeconds = Double($0) }
                    )) {
                        Text(tr("关")).tag(0)
                        Text("2s").tag(2)
                        Text("4s").tag(4)
                        Text("6s").tag(6)
                        Text("8s").tag(8)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 175)
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(14)
        .frame(width: 384)
    }
}

/// Official Qishui `SoundQualityPanel` + `倍速播放` + `音频输出设备` live telemetry & control popover.
struct QishuiSoundQualityPopover: View {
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
        if player.activeBitrateKbps > 0 {
            parts.append("\(player.activeBitrateKbps) kbps")
        }
        if player.activeStreamBytes > 0 {
            let mb = Double(player.activeStreamBytes) / (1024.0 * 1024.0)
            parts.append(String(format: "%.1f MB", mb))
        }
        return parts.isEmpty ? tr("实时 CENC 原生无损音频管线") : parts.joined(separator: "  ·  ")
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.badge.magnifyingglass")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(QishuiBrandTokens.sodaMint)

                    Text(player.activeQuality?.displayTitle ?? tr("本地原盘音频"))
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
            }
            .padding(10)
            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("音质选择"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(QishuiAudioQuality.allCases) { tier in
                    let isSelected = player.preferredQuality == tier
                    Button {
                        player.preferredQuality = tier
                    } label: {
                        HStack(spacing: 8) {
                            Text(tier.displayTitle)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(.primary)

                            if tier.requiredVIPTier != .none {
                                QishuiCommentVIPBadge(tier: tier.requiredVIPTier)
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
                    ForEach(QishuiPlaybackSpeed.allCases) { speed in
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
                    Text(tr("音频输出设备"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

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

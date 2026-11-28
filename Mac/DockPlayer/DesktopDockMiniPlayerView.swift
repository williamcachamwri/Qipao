import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Embedded macOS Dock Mini-Player with three cohesive, progressive-disclosure layouts:
/// - **Compact (`2` tiles = `76 × 38 pt`)**: Full-bleed blurred album aura, seamless feathered left cover,
///   and crisp `2 × 2` white matrix (`⏸/▶`, `⏭`, `♥`, circular cutout `气泡音` badge).
/// - **Standard (`3` tiles = `118 × 38 pt`)**: Seamless feathered left cover + single-line track title on top +
///   tightly balanced `⏮  ⏸  ⏭  ♥` white transport row on bottom (zero stretched `2 × 2` gap).
/// - **Wide (`4` tiles = `160 × 38 pt`)**: Seamless feathered left cover + track title & live `mm:ss` clock on top +
///   `⏮  ⏸  ⏭` on bottom-left + crisp white `♥` · `词` (Desktop Lyrics) · `气泡音` cutout badge on bottom-right,
///   paired with a subtle luminous bottom progress hairline.
struct DesktopDockMiniPlayerView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let pillSize: CGSize
    let onOpenMainWindow: () -> Void
    let onDisableDockMode: () -> Void

    @State private var isHoveringCard = false

    private var cardRadius: CGFloat {
        max(7.5, pillSize.height * 0.225)
    }

    private var isFavorite: Bool {
        player.current.map { library.isFavorite($0.uniqueId) } == true
    }

    private var displayTitle: String {
        guard let current = player.current else { return tr("气泡音") }
        let raw = current.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return tr("气泡音") }
        if raw.contains("#") {
            let stripped = raw.components(separatedBy: "#").first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !stripped.isEmpty { return stripped }
        }
        return raw
    }

    var body: some View {
        let prefs = model.dockPlayerPrefs

        ZStack {
            // 1. Full-Bleed Blurred & Saturated Album Artwork Backdrop
            DockBlurredArtworkBackdrop(
                track: player.current,
                size: pillSize
            )

            switch prefs.widthPreset {
            case .compact:
                compactArtworkGridLayout(prefs: prefs)
            case .standard:
                standardTitleTransportLayout(prefs: prefs)
            case .wide:
                wideFullSuiteLayout(prefs: prefs)
            }
        }
        .frame(width: pillSize.width, height: pillSize.height)
        .clipShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isHoveringCard ? 0.42 : 0.28),
                            Color.white.opacity(0.11)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
        }
        .shadow(color: .black.opacity(0.24), radius: 3, x: 0, y: 1.5)
        .onHover { isHoveringCard = $0 }
        .contextMenu {
            dockContextMenu(prefs: prefs)
        }
    }

    // MARK: - 1. Compact (`2` Tiles = `76 × 38 pt`): 1:1 Reference `2 × 2` Matrix

    @ViewBuilder
    private func compactArtworkGridLayout(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let artWidth = min(pillSize.width * 0.56, pillSize.height * 1.12)
        let iconSize = max(8.5, min(pillSize.height * 0.235, 11.5))
        let badgeSide = max(9.0, min(pillSize.height * 0.245, 12.0))
        let cellWidth = max(13.0, (pillSize.width - artWidth * 0.84) * 0.44)
        let cellHeight = max(12.0, pillSize.height * 0.38)

        ZStack(alignment: .leading) {
            featheredLeadingCover(prefs: prefs, artWidth: artWidth)

            rightReadabilityVeil(clearUntil: 0.36)

            HStack(spacing: 0) {
                Spacer(minLength: artWidth * 0.82)

                VStack(spacing: max(1.5, pillSize.height * 0.05)) {
                    HStack(spacing: max(3.0, pillSize.width * 0.04)) {
                        DockGridIconButton(
                            symbol: player.isPlaying ? "pause.fill" : "play.fill",
                            pointSize: iconSize,
                            opacity: 0.98,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            enabled: player.current != nil || !player.queue.isEmpty,
                            helpText: tr(player.isPlaying ? "暂停" : "播放")
                        ) {
                            player.toggle()
                        }

                        DockGridIconButton(
                            symbol: "forward.end.fill",
                            pointSize: iconSize * 0.95,
                            opacity: 0.98,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            enabled: player.hasNext || player.current != nil,
                            helpText: tr("下一首")
                        ) {
                            player.next()
                        }
                    }

                    HStack(spacing: max(3.0, pillSize.width * 0.04)) {
                        DockGridIconButton(
                            symbol: isFavorite ? "heart.fill" : "heart",
                            pointSize: iconSize * 0.96,
                            opacity: isFavorite ? 1.0 : 0.86,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            enabled: player.current != nil,
                            helpText: tr(isFavorite ? "取消喜欢" : "喜欢")
                        ) {
                            if let track = player.current {
                                library.toggleFavorite(track)
                            }
                        }

                        DockQipaoCutoutBadgeButton(
                            badgeSide: badgeSide,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            helpText: tr("打开气泡音主窗口"),
                            action: onOpenMainWindow
                        )
                    }
                }
                .padding(.trailing, max(4.5, pillSize.width * 0.065))
            }
        }
    }

    // MARK: - 2. Standard (`3` Tiles = `118 × 38 pt`): Seamless Cover + Song Title + `⏮ ⏸ ⏭ ♥`

    @ViewBuilder
    private func standardTitleTransportLayout(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let artWidth = pillSize.height * 1.05
        let iconSize = max(9.0, min(pillSize.height * 0.24, 11.0))
        let cell = CGSize(width: 15.5, height: max(12.5, pillSize.height * 0.36))

        ZStack(alignment: .leading) {
            featheredLeadingCover(prefs: prefs, artWidth: artWidth)

            rightReadabilityVeil(clearUntil: 0.25)

            HStack(spacing: 0) {
                Spacer(minLength: artWidth * 0.86)

                VStack(alignment: .leading, spacing: max(1.5, pillSize.height * 0.045)) {
                    Text(displayTitle)
                        .font(.system(size: max(10.5, min(pillSize.height * 0.285, 12.0)), weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.97))
                        .shadow(color: .black.opacity(0.32), radius: 1.2, x: 0, y: 0.5)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        .onTapGesture(perform: onOpenMainWindow)

                    HStack(spacing: 3.5) {
                        DockGridIconButton(
                            symbol: "backward.end.fill",
                            pointSize: iconSize * 0.94,
                            opacity: 0.95,
                            cellSize: cell,
                            enabled: player.hasPrevious || player.current != nil,
                            helpText: tr("上一首")
                        ) { player.previous() }

                        DockGridIconButton(
                            symbol: player.isPlaying ? "pause.fill" : "play.fill",
                            pointSize: iconSize * 1.05,
                            opacity: 0.99,
                            cellSize: cell,
                            enabled: player.current != nil || !player.queue.isEmpty,
                            helpText: tr(player.isPlaying ? "暂停" : "播放")
                        ) { player.toggle() }

                        DockGridIconButton(
                            symbol: "forward.end.fill",
                            pointSize: iconSize * 0.94,
                            opacity: 0.95,
                            cellSize: cell,
                            enabled: player.hasNext || player.current != nil,
                            helpText: tr("下一首")
                        ) { player.next() }

                        Spacer(minLength: 2)

                        DockGridIconButton(
                            symbol: isFavorite ? "heart.fill" : "heart",
                            pointSize: iconSize * 0.95,
                            opacity: isFavorite ? 1.0 : 0.82,
                            cellSize: cell,
                            enabled: player.current != nil,
                            helpText: tr(isFavorite ? "取消喜欢" : "喜欢")
                        ) {
                            if let track = player.current {
                                library.toggleFavorite(track)
                            }
                        }
                    }
                }
                .padding(.trailing, 7.5)
            }

            // Subtle bottom luminous progress hairline
            VStack {
                Spacer(minLength: 0)
                DockMiniProgressHairline(clock: player.clock, duration: player.duration)
                    .padding(.horizontal, cardRadius * 0.75)
                    .padding(.bottom, 1.2)
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - 3. Wide (`4` Tiles = `160 × 38 pt`): Title + Live Clock + `⏮ ⏸ ⏭` + `♥ · 词 · 气泡音`

    @ViewBuilder
    private func wideFullSuiteLayout(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let artWidth = pillSize.height * 1.08
        let iconSize = max(9.2, min(pillSize.height * 0.245, 11.2))
        let badgeSide = max(9.2, min(pillSize.height * 0.245, 11.5))
        let cell = CGSize(width: 15.5, height: max(12.5, pillSize.height * 0.36))

        ZStack(alignment: .leading) {
            featheredLeadingCover(prefs: prefs, artWidth: artWidth)

            rightReadabilityVeil(clearUntil: 0.20)

            HStack(spacing: 0) {
                Spacer(minLength: artWidth * 0.86)

                VStack(alignment: .leading, spacing: max(1.5, pillSize.height * 0.045)) {
                    // Top Row: Song Title on left + Crisp Monospaced Elapsed Timestamp on right
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(displayTitle)
                            .font(.system(size: max(10.8, min(pillSize.height * 0.29, 12.2)), weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.97))
                            .shadow(color: .black.opacity(0.32), radius: 1.2, x: 0, y: 0.5)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                            .onTapGesture(perform: onOpenMainWindow)

                        if player.current != nil {
                            DockElapsedTimestampLabel(
                                clock: player.clock,
                                fontSize: max(9.0, min(pillSize.height * 0.23, 10.2))
                            )
                        }
                    }

                    // Bottom Row: Sleek `⏮ ⏸ ⏭` on left + Crisp White `♥ · 词 · 气泡音` Action Suite on right
                    HStack(spacing: 0) {
                        HStack(spacing: 4.5) {
                            DockGridIconButton(
                                symbol: "backward.end.fill",
                                pointSize: iconSize * 0.94,
                                opacity: 0.95,
                                cellSize: cell,
                                enabled: player.hasPrevious || player.current != nil,
                                helpText: tr("上一首")
                            ) { player.previous() }

                            DockGridIconButton(
                                symbol: player.isPlaying ? "pause.fill" : "play.fill",
                                pointSize: iconSize * 1.06,
                                opacity: 0.99,
                                cellSize: cell,
                                enabled: player.current != nil || !player.queue.isEmpty,
                                helpText: tr(player.isPlaying ? "暂停" : "播放")
                            ) { player.toggle() }

                            DockGridIconButton(
                                symbol: "forward.end.fill",
                                pointSize: iconSize * 0.94,
                                opacity: 0.95,
                                cellSize: cell,
                                enabled: player.hasNext || player.current != nil,
                                helpText: tr("下一首")
                            ) { player.next() }
                        }

                        Spacer(minLength: 6)

                        HStack(spacing: 3.5) {
                            DockGridIconButton(
                                symbol: isFavorite ? "heart.fill" : "heart",
                                pointSize: iconSize * 0.94,
                                opacity: isFavorite ? 1.0 : 0.80,
                                cellSize: CGSize(width: 14.5, height: cell.height),
                                enabled: player.current != nil,
                                helpText: tr(isFavorite ? "取消喜欢" : "喜欢")
                            ) {
                                if let track = player.current {
                                    library.toggleFavorite(track)
                                }
                            }

                            DockGridIconButton(
                                symbol: lyricsPrefs.desktopLyricsEnabled ? "captions.bubble.fill" : "captions.bubble",
                                pointSize: iconSize * 0.93,
                                opacity: lyricsPrefs.desktopLyricsEnabled ? 1.0 : 0.78,
                                cellSize: CGSize(width: 14.5, height: cell.height),
                                enabled: true,
                                helpText: tr("开启 / 关闭桌面歌词")
                            ) {
                                model.floatingLyrics.toggle()
                            }

                            DockQipaoCutoutBadgeButton(
                                badgeSide: badgeSide,
                                cellSize: CGSize(width: 14.5, height: cell.height),
                                helpText: tr("打开气泡音主窗口"),
                                action: onOpenMainWindow
                            )
                        }
                    }
                }
                .padding(.trailing, 8.5)
            }

            // Subtle bottom luminous progress hairline
            VStack {
                Spacer(minLength: 0)
                DockMiniProgressHairline(clock: player.clock, duration: player.duration)
                    .padding(.horizontal, cardRadius * 0.75)
                    .padding(.bottom, 1.2)
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Shared Leading Cover & Readability Veil

    @ViewBuilder
    private func featheredLeadingCover(prefs: DesktopDockMiniPlayerPreferences, artWidth: CGFloat) -> some View {
        Button(action: onOpenMainWindow) {
            Group {
                if prefs.iconStyle == .albumArtwork, let track = player.current {
                    DockRawTrackCoverImage(track: track, side: max(artWidth, pillSize.height))
                } else {
                    Image("QipaoMark")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
            }
            .frame(width: artWidth, height: pillSize.height)
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.75),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
        .buttonStyle(.plain)
        .help(displayTitle + " — " + tr("打开气泡音主窗口"))
    }

    private func rightReadabilityVeil(clearUntil: CGFloat) -> some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .clear, location: clearUntil),
                .init(color: Color.black.opacity(0.32), location: min(1.0, clearUntil + 0.28)),
                .init(color: Color.black.opacity(0.40), location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func dockContextMenu(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        Button(tr("显示主窗口")) {
            onOpenMainWindow()
        }

        if let track = player.current {
            Divider()
            Button(tr(player.isPlaying ? "暂停" : "播放")) {
                player.toggle()
            }
            Button(tr("上一首")) {
                player.previous()
            }
            Button(tr("下一首")) {
                player.next()
            }
            Button(tr(isFavorite ? "取消喜欢" : "喜欢")) {
                library.toggleFavorite(track)
            }
        }

        Divider()

        Button(tr("开启 / 关闭桌面歌词")) {
            model.floatingLyrics.toggle()
        }

        Menu(tr("胶囊宽度槽位")) {
            Button {
                prefs.widthPreset = .compact
            } label: {
                Text((prefs.widthPreset == .compact ? "✓ " : "") + tr("紧凑槽位"))
            }
            Button {
                prefs.widthPreset = .standard
            } label: {
                Text((prefs.widthPreset == .standard ? "✓ " : "") + tr("标准槽位"))
            }
            Button {
                prefs.widthPreset = .wide
            } label: {
                Text((prefs.widthPreset == .wide ? "✓ " : "") + tr("宽敞槽位"))
            }
        }

        Menu(tr("左侧图标样式")) {
            Button {
                prefs.iconStyle = .albumArtwork
            } label: {
                Text((prefs.iconStyle == .albumArtwork ? "✓ " : "") + tr("歌曲封面"))
            }
            Button {
                prefs.iconStyle = .appIcon
            } label: {
                Text((prefs.iconStyle == .appIcon ? "✓ " : "") + tr("气泡音图标"))
            }
        }

        Divider()

        Button(tr("退出程序坞内嵌模式")) {
            onDisableDockMode()
        }
    }
}

// MARK: - Isolated Low-Overhead Elapsed Clock & Luminous Progress Hairline

private struct DockElapsedTimestampLabel: View {
    let clock: PlayerProgressClock
    let fontSize: CGFloat

    var body: some View {
        let totalSeconds = max(0, Int(clock.elapsed.rounded(.down)))
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        Text(String(format: "%d:%02d", mins, secs))
            .font(.system(size: fontSize, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.72))
            .shadow(color: .black.opacity(0.28), radius: 1, x: 0, y: 0.5)
            .fixedSize()
    }
}

private struct DockMiniProgressHairline: View {
    let clock: PlayerProgressClock
    let duration: TimeInterval

    var body: some View {
        GeometryReader { geo in
            let progress: CGFloat = duration > 0.5
                ? CGFloat(min(max(clock.elapsed / duration, 0.0), 1.0))
                : 0.0
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1.4)

                if progress > 0.005 {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.78))
                        .frame(width: max(2.0, geo.size.width * progress), height: 1.4)
                }
            }
        }
        .frame(height: 1.4)
    }
}

// MARK: - Full-Card Blurred Album Aura & Sharp Track Cover Loader

private struct DockBlurredArtworkBackdrop: View {
    let track: (any Playable)?
    let size: CGSize

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.22, green: 0.18, blue: 0.42),
                    Color(red: 0.13, green: 0.11, blue: 0.26)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let track {
                DockRawTrackCoverImage(track: track, side: max(size.width, size.height))
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(1.35)
                    .saturation(1.25)
                    .blur(radius: 13)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

private struct DockRawTrackCoverImage: View {
    let track: any Playable
    let side: CGFloat

    @State private var loadedImage: QipaoImage?
    @State private var loadedKey: String = ""

    private var identityKey: String {
        "\(track.uniqueId):\(track.coverUniqueId ?? "")"
    }

    var body: some View {
        let cached = CoverArtwork.shared.cachedImage(for: track, side: side)
        let activeImage = cached ?? (loadedKey == identityKey ? loadedImage : nil)

        ZStack {
            if let activeImage {
                Image(qipao: activeImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.28, green: 0.22, blue: 0.52),
                        Color(red: 0.16, green: 0.13, blue: 0.32)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: max(12, side * 0.32), weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
            }
        }
        .task(id: identityKey) {
            if let hit = CoverArtwork.shared.cachedImage(for: track, side: side) {
                loadedImage = hit
                loadedKey = identityKey
                return
            }
            if let fetched = await CoverArtwork.shared.load(track: track, side: max(side, 64)) {
                guard !Task.isCancelled else { return }
                loadedImage = fetched
                loadedKey = identityKey
            }
        }
    }
}

// MARK: - Crisp Matrix Buttons & Authentic Cutout Qipao Circle Glyph

private struct DockGridIconButton: View {
    let symbol: String
    let pointSize: CGFloat
    var opacity: Double = 0.96
    var tint: Color = .white
    let cellSize: CGSize
    let enabled: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: pointSize, weight: .bold))
                .foregroundStyle(tint.opacity(enabled ? (isHovered ? 1.0 : opacity) : 0.36))
                .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
                .frame(width: cellSize.width, height: cellSize.height)
                .contentShape(.rect)
                .scaleEffect(isHovered && enabled ? 1.10 : 1.0)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.75), value: isHovered)
        }
        .buttonStyle(DockPressScaleButtonStyle(reduceMotion: reduceMotion))
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

private struct DockQipaoCutoutBadgeButton: View {
    let badgeSide: CGFloat
    let cellSize: CGSize
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Color.white
                .opacity(isHovered ? 1.0 : 0.95)
                .frame(width: badgeSide, height: badgeSide)
                .mask {
                    Image("QipaoMark")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .scaleEffect(1.16)
                        .frame(width: badgeSide, height: badgeSide)
                        .clipShape(Circle())
                        .luminanceToAlpha()
                }
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
                .frame(width: cellSize.width, height: cellSize.height)
                .contentShape(.rect)
                .scaleEffect(isHovered ? 1.10 : 1.0)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.75), value: isHovered)
        }
        .buttonStyle(DockPressScaleButtonStyle(reduceMotion: reduceMotion))
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

private struct DockPressScaleButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.85 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.15, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

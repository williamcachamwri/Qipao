import SwiftUI
import TelegramDesignSystem

enum DesktopBottomProgressMetrics {
    static let collapsedProgressHorizontalScale: CGFloat = 0.985
    static let expandedTrackHeight: CGFloat = 7
    static let idleTrackHeight: CGFloat = 4
    static let interactionStripHeight: CGFloat = 16
}

/// Isolated 5Hz Coda × Apple Music timeline scrubber track so `player.clock.elapsed`
/// updates only this lightweight leaf without invalidating popovers or buttons on the bar.
struct DesktopBottomSeekBar: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isExpanded: Bool
    let isPressed: Bool
    let isVisible: Bool
    var scrubbedSeconds: Binding<TimeInterval?>? = nil

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            progressTrack(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let fraction = min(max(value.location.x / width, 0), 1)
                            let target = Double(fraction) * max(player.duration, 0)
                            scrubbedSeconds?.wrappedValue = target
                            player.seek(to: target)
                        }
                        .onEnded { value in
                            let fraction = min(max(value.location.x / width, 0), 1)
                            let target = Double(fraction) * max(player.duration, 0)
                            player.seek(to: target)
                            scrubbedSeconds?.wrappedValue = nil
                        }
                )
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(Text(tr("播放进度")))
    }

    private func progressTrack(width: CGFloat) -> some View {
        let frac = progressFraction
        let fillWidth = max(trackHeight, width * frac)
        let thumbCenterX = min(max(width * frac, 5), max(width - 5, 5))

        return ZStack(alignment: .leading) {
            // Base groove
            Capsule()
                .fill(.primary.opacity(isExpanded ? 0.20 : 0.14))
                .frame(width: width, height: trackHeight)

            // Chorus highlight window
            if let chorus = player.activeChorus, player.duration > 0 {
                let startFrac = CGFloat(min(max(chorus.start / player.duration, 0), 1))
                let lenFrac = CGFloat(min(max(chorus.duration / player.duration, 0.015), 1 - Double(startFrac)))
                Capsule()
                    .fill(MusicTint.accent.opacity(isExpanded ? 0.56 : 0.36))
                    .frame(width: max(4, width * lenFrac), height: trackHeight)
                    .offset(x: width * startFrac)
            }

            // Active progress fill
            Capsule()
                .fill(isExpanded ? MusicTint.accent : Color.primary.opacity(0.82))
                .frame(width: frac > 0.002 ? fillWidth : 0, height: trackHeight)

            // Coda signature sleek playhead pill indicator
            Capsule()
                .fill(isExpanded ? Color.white : Color.primary.opacity(0.92))
                .frame(
                    width: isPressed ? 13 : (isExpanded ? 11 : 9),
                    height: isPressed ? 9 : (isExpanded ? 7.5 : 5.5)
                )
                .shadow(color: .black.opacity(isExpanded ? 0.28 : 0.14), radius: isExpanded ? 3 : 1.5, y: 1)
                .overlay {
                    Capsule()
                        .strokeBorder(
                            (isExpanded ? MusicTint.accent : Color.black).opacity(0.24),
                            lineWidth: 0.5
                        )
                }
                .position(x: thumbCenterX, y: DesktopBottomProgressMetrics.interactionStripHeight * 0.5)
        }
        .frame(width: width, height: DesktopBottomProgressMetrics.interactionStripHeight)
        .animation(
            reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78),
            value: isExpanded
        )
        .animation(
            reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.74),
            value: isPressed
        )
    }

    private var progressFraction: CGFloat {
        guard isVisible else { return 0 }
        let duration = max(player.duration, 0)
        guard duration > 0 else { return 0 }
        let current = scrubbedSeconds?.wrappedValue ?? player.clock.elapsed
        return CGFloat(min(max(current / duration, 0), 1))
    }

    private var trackHeight: CGFloat {
        isExpanded
            ? DesktopBottomProgressMetrics.expandedTrackHeight
            : DesktopBottomProgressMetrics.idleTrackHeight
    }
}

/// Isolated 1Hz timestamp row (`0:15` —— `−5:21`) with `.contentTransition(.numericText())`
/// and inline Lossless / Chorus micro-badge.
struct DesktopBottomTimelineScrubber: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isVisible: Bool
    @State private var isHovered = false
    @State private var scrubbedSeconds: TimeInterval?
    @State private var showsQualityPopover = false
    @GestureState private var isPressed = false

    var body: some View {
        VStack(spacing: 2) {
            DesktopBottomSeekBar(
                isExpanded: isHovered || scrubbedSeconds != nil,
                isPressed: isPressed,
                isVisible: isVisible,
                scrubbedSeconds: $scrubbedSeconds
            )
            .frame(height: DesktopBottomProgressMetrics.interactionStripHeight)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressed) { _, pressed, _ in
                        pressed = true
                    }
            )

            BottomTimestampsLeaf(
                clock: player.clock,
                duration: player.duration,
                scrubbedSeconds: scrubbedSeconds,
                isHovered: isHovered,
                hasChorus: player.activeChorus != nil,
                qualityBadge: activeQualityBadge,
                onJumpChorus: { player.seekToChorus() },
                onTapQuality: { showsQualityPopover.toggle() }
            )
            .popover(isPresented: $showsQualityPopover, arrowEdge: .top) {
                QipaoSoundQualityPopover()
                    .environment(model)
                    .environmentObject(player)
                    .environmentObject(lyricsPrefs)
            }
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80)) {
                isHovered = hovering
            }
        }
    }

    private var activeQualityBadge: (label: String, isHighSpec: Bool)? {
        guard player.current != nil else { return nil }
        let tier = player.activeQuality ?? player.preferredQuality
        let text = player.playbackRate != 1.0
            ? "\(tier.badgeLabel)·\(player.playbackSpeedLabel)"
            : tier.badgeLabel
        let high = tier == .lossless || tier == .hiRes || tier == .spatial
        return (text, high)
    }
}

private struct BottomTimestampsLeaf: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let scrubbedSeconds: TimeInterval?
    let isHovered: Bool
    let hasChorus: Bool
    let qualityBadge: (label: String, isHighSpec: Bool)?
    let onJumpChorus: () -> Void
    let onTapQuality: () -> Void

    var body: some View {
        let elapsedSec = max(Int(scrubbedSeconds ?? Double(clock.elapsedSecond)), 0)
        let remBase = scrubbedSeconds ?? Double(clock.elapsedSecond)
        let remainingSec = max(Int(max(duration - remBase, 0)), 0)

        HStack(spacing: 6) {
            Text(Self.formatClock(elapsedSec))
                .contentTransition(reduceMotion ? .identity : .numericText())

            Spacer(minLength: 4)

            if isHovered, hasChorus {
                Button(action: onJumpChorus) {
                    HStack(spacing: 2.5) {
                        Circle()
                            .fill(MusicTint.accent)
                            .frame(width: 4, height: 4)
                        Text(tr("跳至副歌"))
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(MusicTint.accent)
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        tint: MusicTint.accent,
                        horizontalPadding: 6,
                        verticalPadding: 1
                    )
                )
                .transition(.opacity)
            } else if let badge = qualityBadge {
                Button(action: onTapQuality) {
                    Text(badge.label)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(
                            badge.isHighSpec ? QipaoBrandTokens.sodaMint : Color.secondary.opacity(0.86)
                        )
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        tint: badge.isHighSpec ? QipaoBrandTokens.sodaMint : nil,
                        horizontalPadding: 6,
                        verticalPadding: 1
                    )
                )
                .help(tr("音质详情、倍速与音频输出设备"))
            }

            Spacer(minLength: 4)

            Text("−" + Self.formatClock(remainingSec))
                .contentTransition(reduceMotion ? .identity : .numericText())
        }
        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
        .foregroundStyle(isHovered ? Color.primary.opacity(0.86) : Color.secondary)
        .frame(height: 14)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: elapsedSec)
    }

    private static func formatClock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Left metadata slot of the Coda × Apple Music floating bottom player:
/// `42×42pt` rounded-square cover thumbnail (`cornerRadius: 8pt`) with hover expand icon + clean title & artist.
struct DesktopBottomMetadataSlot: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: any Playable

    @State private var isArtworkHovered = false

    var body: some View {
        Button {
            openNowPlaying()
        } label: {
            HStack(spacing: 10) {
                artwork

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(track.displayTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if track.isVIPTrack {
                            QipaoTrackVIPBadge()
                        }

                        if track.isAITrack {
                            QipaoTrackAIBadge()
                        }

                        if player.isFetchingFile {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }

                    Text(track.displayPerformer)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.98, hoverScale: 1.01))
        .frame(height: DesktopBottomPlayerMetrics.outerHeight)
        .help(tr("展开全屏歌词与播放页"))
        .contextMenu {
            trackContextMenu
        }
        .task(id: track.uniqueId) {
            await model.artwork.load(track: track, side: 42)
        }
    }

    private func openNowPlaying() {
        model.ui.inspector = nil
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
            model.ui.isNowPlayingPresented = true
        }
    }

    private var artwork: some View {
        ZStack {
            DesktopArtworkView(track: track, side: 42, cornerRadius: 8)

            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(isArtworkHovered ? 0.36 : 0))

            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.42), radius: 2, y: 1)
                .opacity(isArtworkHovered ? 1 : 0)
                .scaleEffect(isArtworkHovered ? 1 : 0.65)
        }
        .frame(width: 42, height: 42)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        }
        .scaleEffect(isArtworkHovered && !reduceMotion ? 1.07 : 1.0)
        .shadow(
            color: .black.opacity(isArtworkHovered ? 0.24 : 0.10),
            radius: isArtworkHovered ? 8 : 3,
            y: isArtworkHovered ? 3 : 1
        )
        .onHover(perform: setArtworkHovered)
    }

    @ViewBuilder
    private var trackContextMenu: some View {
        let isKept = library.isFavorite(track.uniqueId)
        Button(isKept ? tr("取消喜欢") : tr("喜欢"),
               systemImage: isKept ? "heart.slash" : "heart") {
            library.toggleFavorite(track)
        }
        if player.activeChorus != nil {
            Button(tr("跳至副歌高潮"), systemImage: "bolt.horizontal") {
                player.seekToChorus()
            }
        }
        if !track.uniqueId.hasPrefix("local:") {
            Button(tr("开启相似歌曲漫游"), systemImage: "sparkles") {
                let held = track
                Task {
                    await model.catalog.startRelatedRadio(seedTrack: held, player: player, library: library)
                }
            }
        }
        if let coverURL = track.highResCoverURL {
            Divider()
            Button(tr("查看高清封面"), systemImage: "magnifyingglass") {
                DesktopCommentImagePreviewController.shared.presentCover(
                    url: coverURL,
                    title: track.displayTitle
                )
            }
            Button(tr("复制封面图片"), systemImage: "doc.on.doc") {
                Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: coverURL) }
            }
            Button(tr("保存封面图片…"), systemImage: "arrow.down.to.line") {
                Task { await DesktopCommentImagePreviewController.saveRemoteImage(from: coverURL, suggestedName: track.displayTitle) }
            }
        }
        Divider()
        Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
            model.ui.openLyricPoster(for: track)
        }
        if !track.isDownloaded && !track.uniqueId.hasPrefix("local:") {
            Button(tr("下载到本地"), systemImage: "arrow.down.circle") {
                let sound = player, held = track
                Task { await sound.download(held) }
            }
        }
        Divider()
        DesktopPlaylistMenuItems(track: track)
    }

    private func setArtworkHovered(_ hovered: Bool) {
        guard isArtworkHovered != hovered else { return }
        withAnimation(reduceMotion ? nil
            : hovered ? DesktopPlayerMotion.artworkHover : DesktopPlayerMotion.artworkRest) {
            isArtworkHovered = hovered
        }
    }
}

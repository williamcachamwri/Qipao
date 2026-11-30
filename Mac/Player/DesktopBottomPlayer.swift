import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

enum DesktopBottomPlayerMetrics {
    static let outerWidth: CGFloat = 860
    static let minimumWidth: CGFloat = 680
    static let maximumWidth: CGFloat = 940
    static let outerHeight: CGFloat = 62
    static let horizontalInset: CGFloat = 12
    static let transportWidth: CGFloat = 110
    static let clusterSpacing: CGFloat = 12
    static let trailingControlSpacing: CGFloat = 5
    static let regularGlobalInsetHeight: CGFloat = 78
    static let issueGlobalInsetHeight: CGFloat = 108
    static let cornerRadius: CGFloat = 24
}

enum DesktopPlayerMotion {
    static let nowPlayingContentDelay: Duration = .milliseconds(300)
    static let playbackSymbolSpeed = 2.0
    static let artworkHover = Animation.spring(response: 0.26, dampingFraction: 0.76)
    static let artworkRest = Animation.spring(response: 0.22, dampingFraction: 0.84)
    static let progressExpand = Animation.spring(response: 0.26, dampingFraction: 0.78)
    static let progressCollapse = Animation.spring(response: 0.28, dampingFraction: 0.84)
    static let progressPress = Animation.spring(response: 0.20, dampingFraction: 0.74)
    static let volumeExpand = Animation.spring(response: 0.30, dampingFraction: 0.80)
    static let volumeCollapse = Animation.spring(response: 0.28, dampingFraction: 0.84)
    static let nowPlayingPresentation = Animation.spring(duration: 0.40, bounce: 0.0)

    static func progress(expanded: Bool) -> Animation {
        expanded ? progressExpand : progressCollapse
    }

    static func volume(expanded: Bool) -> Animation {
        expanded ? volumeExpand : volumeCollapse
    }
}

struct DesktopTabBottomPlayer: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isHiddenByNowPlaying = model.ui.isNowPlayingPresented

        if player.current != nil, !isHiddenByNowPlaying {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                DesktopBottomPlayer()
                    .frame(
                        minWidth: DesktopBottomPlayerMetrics.minimumWidth,
                        maxWidth: DesktopBottomPlayerMetrics.maximumWidth
                    )
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.leading, 16 + model.ui.tabLeadingInset)
            .padding(.trailing, 16 + reservedTrailingWidth)
            .padding(.bottom, 10)
            .transition(
                reduceMotion
                    ? .opacity
                    : .opacity.combined(with: .offset(y: 20)).combined(with: .scale(scale: 0.97, anchor: .bottom))
            )
            .animation(reduceMotion ? nil : DesktopMainWindowMetrics.presentationAnimation,
                       value: model.ui.inspector != nil)
        }
    }

    private var reservedTrailingWidth: CGFloat {
        model.ui.inspector == nil ? 0 : DesktopMainWindowMetrics.playerSidePanelWidth
    }
}

struct DesktopTabBottomPlayerInset: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        if player.current != nil {
            Color.clear
                .frame(height: player.playbackProblem == nil
                    ? DesktopBottomPlayerMetrics.regularGlobalInsetHeight
                    : DesktopBottomPlayerMetrics.issueGlobalInsetHeight)
                .accessibilityHidden(true)
        }
    }
}

/// Floating Liquid Glass Bottom Mini-Player Bar fusing Coda v0.1.4's horizontal dock layout
/// (`Artwork + Title/Artist` → `Wide Scrubber 0:15 —— −5:21` → `Heart + Transport + Circular Studio/Inspector`)
/// with Apple Music macOS 26 Tahoe Liquid Glass and subtle cover-artwork ambient tinting.
struct DesktopBottomPlayer: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var isVolumeExpanded = false
    @State private var showsAudioStudioPopover = false
    @State private var showsListenTogetherPopover = false
    @State private var showsMenuListenTogetherPopover = false
    @State private var favoriteBounceTrigger = 0
    @State private var ambientPalette: ArtworkDetailPalette?

    private var paletteKey: String? {
        guard let track = player.current else { return nil }
        return "\(track.uniqueId)|\(track.coverUniqueId ?? "")"
    }

    private var resolvedAmbientTint: Color? {
        let pal = paletteKey.flatMap { ArtworkFluidPaletteStore.shared.cached(for: $0) } ?? ambientPalette
        return pal?.ambientGlowColor
    }

    var body: some View {
        let glowTint = resolvedAmbientTint
        surfacedPlayer(ambientTint: glowTint)
            .shadow(
                color: (glowTint ?? .black).opacity(colorScheme == .dark ? 0.18 : 0.10),
                radius: 18,
                y: 8
            )
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.75), value: paletteKey)
            .task(id: paletteKey) {
                await refreshAmbientTint()
            }
    }

    @ViewBuilder
    private func surfacedPlayer(ambientTint: Color?) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = .regular
            let tinted = ambientTint.map { base.tint($0.opacity(0.11)) } ?? base
            GlassEffectContainer(spacing: 5) {
                playerContent
                    .background {
                        if let ambientTint {
                            LinearGradient(
                                colors: [
                                    ambientTint.opacity(colorScheme == .dark ? 0.12 : 0.07),
                                    .clear,
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .clipShape(.rect(cornerRadius: DesktopBottomPlayerMetrics.cornerRadius, style: .continuous))
                        }
                    }
                    .glassEffect(
                        tinted,
                        in: .rect(cornerRadius: DesktopBottomPlayerMetrics.cornerRadius)
                    )
            }
        } else {
            fallbackPlayerSurface(ambientTint: ambientTint)
        }
        #else
        fallbackPlayerSurface(ambientTint: ambientTint)
        #endif
    }

    private func fallbackPlayerSurface(ambientTint: Color?) -> some View {
        let radius = DesktopBottomPlayerMetrics.cornerRadius
        let isDark = colorScheme == .dark
        return playerContent
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.regularMaterial)

                    if let ambientTint {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        ambientTint.opacity(isDark ? 0.16 : 0.09),
                                        ambientTint.opacity(0.02),
                                        .clear,
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }

                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isDark ? 0.11 : 0.48),
                                    .white.opacity(0.01),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDark ? 0.30 : 0.65),
                                (ambientTint ?? .white).opacity(isDark ? 0.12 : 0.24),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
    }

    private var playerContent: some View {
        VStack(spacing: 0) {
            if let problem = player.playbackProblem {
                HStack(spacing: 8) {
                    Label(problem.message, systemImage: problem.symbol)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button(tr("重试")) { player.retry() }
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                tint: MusicTint.accent,
                                horizontalPadding: 10,
                                verticalPadding: 3
                            )
                        )
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }

            HStack(spacing: 10) {
                // 1. Left: Cover Thumbnail (with hover expand) + Title / Artist
                if let track = player.current {
                    DesktopBottomMetadataSlot(track: track)
                        .frame(minWidth: 152, idealWidth: 186, maxWidth: 214, alignment: .leading)
                }

                // 2. Center: Coda × Apple Music Wide Smooth Timeline Scrubber (`0:15` —— `−5:21`)
                DesktopBottomTimelineScrubber(isVisible: !model.ui.isNowPlayingPresented)
                    .frame(minWidth: 136, maxWidth: .infinity)

                // 3. Right: Favorite Heart + Liquid Glass Transport + Circular Studio/Inspector Buttons
                PlayerLiquidGlassGroup(spacing: DesktopBottomPlayerMetrics.trailingControlSpacing) {
                    HStack(spacing: DesktopBottomPlayerMetrics.trailingControlSpacing) {
                        favoriteHeartButton

                        DesktopPlaybackControls()

                        if !isVolumeExpanded {
                            audioStudioButton

                            if model.listenTogether.isActive {
                                listenTogetherButton
                            }
                        }

                        DesktopVolumeControl(isExpanded: $isVolumeExpanded)

                        if !isVolumeExpanded {
                            inspectorButton(
                                .lyrics,
                                systemImage: "quote.bubble",
                                activeSystemImage: "quote.bubble.fill",
                                title: "歌词"
                            )
                            .contextMenu {
                                Button(tr("切换悬浮桌面歌词"), systemImage: "captions.bubble") {
                                    model.floatingLyrics.toggle()
                                }
                            }

                            inspectorButton(
                                .comments,
                                systemImage: "bubble.left",
                                activeSystemImage: "bubble.left.fill",
                                title: "评论"
                            )

                            inspectorButton(
                                .queue,
                                systemImage: "list.bullet",
                                activeSystemImage: "list.bullet",
                                title: "播放队列"
                            )

                            fullscreenNowPlayingButton
                        }
                    }
                }
            }
            .padding(.horizontal, DesktopBottomPlayerMetrics.horizontalInset)
            .frame(height: DesktopBottomPlayerMetrics.outerHeight)
        }
    }

    private var favoriteHeartButton: some View {
        let isLiked = player.current.map { library.isFavorite($0.uniqueId) } == true
        return Button {
            guard let track = player.current else { return }
            if !reduceMotion {
                favoriteBounceTrigger += 1
            }
            library.toggleFavorite(track)
        } label: {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isLiked ? MusicTint.accent : Color.primary)
                .symbolEffect(.bounce, options: .speed(1.3), value: favoriteBounceTrigger)
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 32,
                tint: isLiked ? MusicTint.accent : nil,
                isSelected: isLiked
            )
        )
        .help(tr(isLiked ? "取消喜欢" : "喜欢"))
        .accessibilityLabel(Text(tr(isLiked ? "取消喜欢" : "喜欢")))
    }

    private var audioStudioButton: some View {
        let isActive = player.audioEffect != .off
            || player.customEQProfile.isEnabled
            || player.isVocalSingActive
            || player.isChorusPreviewMode
        let symbol = player.isVocalSingActive ? "music.mic" : "slider.vertical.3"

        return Button {
            showsAudioStudioPopover.toggle()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isActive ? MusicTint.accent : Color.primary)
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 32,
                tint: isActive ? MusicTint.accent : nil,
                isSelected: isActive
            )
        )
        .help(tr("音效工坊 · 10段均衡与伴奏K歌"))
        .accessibilityLabel(Text(tr("音效工坊")))
        .popover(isPresented: $showsAudioStudioPopover, arrowEdge: .top) {
            DesktopAudioStudioView()
                .environmentObject(player)
        }
        .contextMenu {
            Toggle(tr("副歌巡航模式"), isOn: $player.isChorusPreviewMode)
            Divider()
            ForEach(QipaoAudioEffect.allCases) { preset in
                Button {
                    player.audioEffect = preset
                } label: {
                    HStack {
                        Text(preset.displayTitle)
                        if player.audioEffect == preset {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }
    }

    private var listenTogetherButton: some View {
        let isRoomActive = model.listenTogether.isActive
        return Button {
            showsListenTogetherPopover.toggle()
        } label: {
            Image(systemName: isRoomActive ? "person.2.wave.2.fill" : "person.2.wave.2")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isRoomActive ? MusicTint.accent : Color.primary)
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 32,
                tint: isRoomActive ? MusicTint.accent : nil,
                isSelected: isRoomActive
            )
        )
        .help(tr("一起听"))
        .accessibilityLabel(Text(tr("一起听")))
        .popover(isPresented: $showsListenTogetherPopover, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(model.library)
        }
    }

    private func inspectorButton(
        _ destination: DesktopInspector,
        systemImage: String,
        activeSystemImage: String,
        title: String
    ) -> some View {
        let isSelected = model.ui.inspector == destination
        let localizedTitle = tr(title)

        return Button {
            model.ui.toggleInspector(destination)
        } label: {
            Image(systemName: isSelected ? activeSystemImage : systemImage)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isSelected ? MusicTint.accent : Color.primary)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 32,
                tint: isSelected ? MusicTint.accent : nil,
                isSelected: isSelected
            )
        )
        .help(localizedTitle)
        .accessibilityLabel(Text(localizedTitle))
    }

    private var fullscreenNowPlayingButton: some View {
        Button {
            model.ui.inspector = nil
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = true
            }
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.primary)
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 32))
        .help(tr("展开全屏播放页（右键更多功能）"))
        .accessibilityLabel(Text(tr("展开全屏播放页")))
        .popover(isPresented: $showsMenuListenTogetherPopover, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(model.library)
        }
        .contextMenu {
            Button(tr("发起好友一起听…"), systemImage: "person.2.wave.2") {
                showsMenuListenTogetherPopover = true
            }
            Button(tr("切换悬浮桌面歌词"), systemImage: "captions.bubble") {
                model.floatingLyrics.toggle()
            }
            if let track = player.current {
                Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
                    model.ui.openLyricPoster(for: track)
                }
            }
        }
    }

    @MainActor
    private func refreshAmbientTint() async {
        guard let track = player.current, let key = paletteKey else {
            ambientPalette = nil
            return
        }
        if let hit = ArtworkFluidPaletteStore.shared.cached(for: key) {
            ambientPalette = hit
            return
        }
        let img: QipaoImage?
        if let cached = CoverArtwork.shared.cachedImage(for: track, side: 120) {
            img = cached
        } else {
            img = await CoverArtwork.shared.load(track: track, side: 120)
        }
        guard let img, !Task.isCancelled else { return }
        var rect = CGRect(origin: .zero, size: img.size)
        guard let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
        let extracted = await Task.detached(priority: .utility) {
            ArtworkFluidPaletteStore.shared.extractAndCache(from: cg, key: key)
        }.value
        guard !Task.isCancelled else { return }
        ambientPalette = extracted
    }
}

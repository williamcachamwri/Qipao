import AppKit
import AVFoundation
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Layer-backed `AVPlayerLayer` surface for rendering decrypted Qipao MV / Douyin `ugc_video` streams inside Now Playing and Stream Feed.
struct DesktopInlineVideoSurface: NSViewRepresentable {
    let avPlayer: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    func makeNSView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.videoGravity = videoGravity
        view.playerLayer.player = avPlayer
        return view
    }

    func updateNSView(_ nsView: PlayerLayerView, context: Context) {
        if nsView.playerLayer.videoGravity != videoGravity {
            nsView.playerLayer.videoGravity = videoGravity
        }
        if nsView.playerLayer.player !== avPlayer {
            nsView.playerLayer.player = avPlayer
        }
    }

    static func dismantleNSView(_ nsView: PlayerLayerView, coordinator: ()) {
        nsView.playerLayer.player = nil
    }

    final class PlayerLayerView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspect
            playerLayer.backgroundColor = NSColor.black.cgColor
            layer = playerLayer
        }

        override var acceptsFirstResponder: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError()
        }
    }
}

struct DesktopNowPlayingArtwork: View {
    private static let pausedArtworkScale: CGFloat = 0.87
    private static let artworkPhysicsSpring = Animation.spring(response: 0.52, dampingFraction: 0.76)

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: (any Playable)?
    let pausedSize: CGFloat
    let isPlaying: Bool

    @State private var ambientPalette: ArtworkDetailPalette = .nowPlayingDefault

    private var showsVideo: Bool {
        model.ui.isNowPlayingPresented
            && !model.ui.isMainWindowOccluded
            && player.activeVideoPlayer != nil
    }

    private var videoAspect: CGFloat {
        player.activeVideoAspectRatio ?? (16.0 / 9.0)
    }

    private var paletteCacheKey: String? {
        guard let track else { return nil }
        return "\(track.uniqueId)|\(track.coverUniqueId ?? "")"
    }

    var body: some View {
        let resolvedPalette = paletteCacheKey.flatMap { ArtworkFluidPaletteStore.shared.cached(for: $0) }
            ?? ambientPalette
        let glowColor = resolvedPalette.ambientGlowColor

        Group {
            if showsVideo, let avPlayer = player.activeVideoPlayer {
                let targetWidth = pausedSize
                let fittedHeight = min(targetWidth, targetWidth / max(videoAspect, 0.56))
                let fittedWidth = fittedHeight * videoAspect
                DesktopInlineVideoSurface(avPlayer: avPlayer, videoGravity: .resizeAspect)
                    .frame(width: min(fittedWidth, targetWidth), height: fittedHeight)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(.white.opacity(0.16), lineWidth: 0.6)
                    }
                    .shadow(color: glowColor.opacity(isPlaying ? 0.44 : 0.16), radius: isPlaying ? 30 : 14, y: 14)
                    .shadow(color: .black.opacity(0.38), radius: 22, y: 12)
                    .onTapGesture {
                        player.toggle()
                    }
            } else if player.isVinylTurntableMode {
                let stageSide = pausedSize * 1.02
                DesktopVinylTurntableView(
                    track: track,
                    stageSide: stageSide,
                    isPlaying: isPlaying
                )
                .frame(width: pausedSize, height: pausedSize)
            } else {
                ZStack {
                    // Deep Apple Music colorful ambient shadow bloom
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(glowColor)
                        .frame(width: pausedSize * 0.90, height: pausedSize * 0.90)
                        .scaleEffect(isPlaying ? 1.02 : 0.80)
                        .opacity(isPlaying ? 0.64 : 0.16)
                        .blur(radius: isPlaying ? 36 : 16)
                        .offset(y: isPlaying ? 18 : 8)
                        .allowsHitTesting(false)

                    Group {
                        if let track {
                            DesktopArtworkView(track: track, side: pausedSize, cornerRadius: 14)
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.secondary.opacity(MusicArtworkMetrics.placeholderFill))
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(width: pausedSize, height: pausedSize)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(isPlaying ? 0.24 : 0.14),
                                        .white.opacity(0.05),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.75
                            )
                            .allowsHitTesting(false)
                    }
                    .scaleEffect(artworkScale)
                    .shadow(
                        color: .black.opacity(isPlaying ? 0.42 : 0.22),
                        radius: isPlaying ? 28 : 12,
                        y: isPlaying ? 16 : 7
                    )
                    .contentShape(.rect(cornerRadius: 14, style: .continuous))
                    .onTapGesture {
                        player.toggle()
                    }
                }
                .frame(width: pausedSize, height: pausedSize)
            }
        }
        .animation(reduceMotion ? nil : Self.artworkPhysicsSpring, value: isPlaying)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.85), value: paletteCacheKey)
        .task(id: paletteCacheKey) {
            await refreshAmbientPalette()
        }
        .contextMenu {
            if let coverURL = track?.highResCoverURL {
                Button(tr("查看高清封面"), systemImage: "magnifyingglass") {
                    DesktopCommentImagePreviewController.shared.presentCover(
                        url: coverURL,
                        title: track?.displayTitle ?? tr("歌曲封面")
                    )
                }
                Button(tr("复制封面图片"), systemImage: "doc.on.doc") {
                    Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: coverURL) }
                }
                Button(tr("保存封面图片…"), systemImage: "arrow.down.to.line") {
                    Task {
                        await DesktopCommentImagePreviewController.saveRemoteImage(
                            from: coverURL,
                            suggestedName: track?.displayTitle
                        )
                    }
                }
            }
        }
    }

    private var artworkScale: CGFloat {
        isPlaying ? 1.0 : Self.pausedArtworkScale
    }

    @MainActor
    private func refreshAmbientPalette() async {
        guard let track, let key = paletteCacheKey else { return }
        if let hit = ArtworkFluidPaletteStore.shared.cached(for: key) {
            ambientPalette = hit
            return
        }
        let image: QipaoImage?
        if let cached = CoverArtwork.shared.cachedImage(for: track, side: 300) {
            image = cached
        } else {
            image = await CoverArtwork.shared.load(track: track, side: 300)
        }
        guard let image, !Task.isCancelled else { return }
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
        let computed = await Task.detached(priority: .utility) {
            ArtworkFluidPaletteStore.shared.extractAndCache(from: cg, key: key)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.85)) {
            ambientPalette = computed
        }
    }
}

struct DesktopNowPlayingProgress: View {
    private static let idleTrackHeight: CGFloat = 5.5
    private static let expandedTrackHeight: CGFloat = 13
    private static let scrubSpring = Animation.spring(response: 0.30, dampingFraction: 0.78)

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var isDragging = false
    @State private var hoverFraction: CGFloat?
    @State private var scrubbedProgress: TimeInterval?
    @State private var inactiveProgress: TimeInterval = 0
    @State private var showsQualityPopover = false

    let tint: Color
    let isActive: Bool
    var scale: CGFloat = 1

    private var contentScale: CGFloat { max(scale, 1) }

    private var isTrackExpanded: Bool {
        isHovered || isDragging || scrubbedProgress != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            progressSlider

            ZStack {
                NowPlayingTimestampsRowLeaf(
                    clock: player.clock,
                    duration: player.duration,
                    scrubbedProgress: scrubbedProgress,
                    inactiveProgress: inactiveProgress,
                    isActive: isActive,
                    isHighlighted: isTrackExpanded,
                    contentScale: contentScale,
                    tint: tint
                )

                qualityMicroBadge
            }
            .padding(.top, 4 * contentScale)
        }
        .onChange(of: isActive, initial: true) { _, active in
            guard !active else { return }
            inactiveProgress = player.elapsed
        }
    }

    @ViewBuilder
    private var qualityMicroBadge: some View {
        if let activeQ = player.activeQuality {
            let isVideo = (player.current?.isVideoMedia == true)
            let baseLabel = isVideo ? tr("高清视频") : activeQ.badgeLabel
            let fullLabel = player.playbackRate != 1.0
                ? "\(baseLabel)·\(player.playbackSpeedLabel)"
                : baseLabel
            let isLossless = !isVideo && (activeQ == .lossless || activeQ == .hiRes)
            let isSpatial = !isVideo && (activeQ == .spatial)
            let badgeTint: Color? = isSpatial
                ? QipaoBrandTokens.vipGold
                : (isLossless ? QipaoBrandTokens.sodaMint : nil)

            Button {
                showsQualityPopover.toggle()
            } label: {
                HStack(spacing: 3.5) {
                    if isLossless || isSpatial {
                        Image(systemName: isSpatial ? "sparkles" : "waveform")
                            .font(.system(size: 8.5 * contentScale, weight: .bold))
                            .foregroundStyle(badgeTint ?? .white.opacity(0.90))
                    }
                    Text(fullLabel)
                        .font(.system(size: 9.5 * contentScale, weight: .bold, design: .rounded))
                        .foregroundStyle(badgeTint ?? .white.opacity(0.88))
                }
            }
            .buttonStyle(
                PlayerGlassCapsuleButtonStyle(
                    tint: badgeTint,
                    overDarkBackdrop: true,
                    horizontalPadding: 8,
                    verticalPadding: 2.5
                )
            )
            .help(tr("查看音质详情、倍速与输出设备"))
            .popover(isPresented: $showsQualityPopover, arrowEdge: .top) {
                QipaoSoundQualityPopover()
                    .environment(model)
                    .environmentObject(player)
                    .environmentObject(lyricsPrefs)
            }
        } else if player.current != nil {
            Button {
                showsQualityPopover.toggle()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "waveform")
                        .font(.system(size: 8.5 * contentScale, weight: .bold))
                        .foregroundStyle(QipaoBrandTokens.sodaMint)
                    Text(player.playbackRate != 1.0 ? tr("本地·\(player.playbackSpeedLabel)") : tr("本地原盘"))
                        .font(.system(size: 9.5 * contentScale, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88))
                }
            }
            .buttonStyle(
                PlayerGlassCapsuleButtonStyle(
                    tint: QipaoBrandTokens.sodaMint,
                    overDarkBackdrop: true,
                    horizontalPadding: 8,
                    verticalPadding: 2.5
                )
            )
            .popover(isPresented: $showsQualityPopover, arrowEdge: .top) {
                QipaoSoundQualityPopover()
                    .environment(model)
                    .environmentObject(player)
                    .environmentObject(lyricsPrefs)
            }
        }
    }

    private var progressSlider: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            NowPlayingSeekTrackLeaf(
                clock: player.clock,
                width: width,
                trackHeight: trackHeight,
                isExpanded: isTrackExpanded,
                hoverFraction: hoverFraction,
                maximumProgress: maximumProgress,
                scrubbedProgress: scrubbedProgress,
                inactiveProgress: inactiveProgress,
                isActive: isActive,
                effectiveChorus: player.effectiveChorus,
                tint: tint
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(.rect)
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    hoverFraction = min(max(pt.x / width, 0), 1)
                    if !isHovered {
                        withAnimation(reduceMotion ? nil : Self.scrubSpring) {
                            isHovered = true
                        }
                    }
                case .ended:
                    hoverFraction = nil
                    if isHovered {
                        withAnimation(reduceMotion ? nil : Self.scrubSpring) {
                            isHovered = false
                        }
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            withAnimation(reduceMotion ? nil : Self.scrubSpring) {
                                isDragging = true
                            }
                        }
                        let fraction = min(max(value.location.x / width, 0), 1)
                        let target = Double(fraction) * maximumProgress
                        scrubbedProgress = target
                        player.seek(to: target)
                    }
                    .onEnded { value in
                        let fraction = min(max(value.location.x / width, 0), 1)
                        let target = Double(fraction) * maximumProgress
                        player.seek(to: target)
                        scrubbedProgress = nil
                        withAnimation(reduceMotion ? nil : Self.scrubSpring) {
                            isDragging = false
                        }
                    }
            )
        }
        .frame(height: 18 * contentScale)
        .contentShape(.rect)
    }

    private var maximumProgress: TimeInterval { max(player.duration, 1) }

    private var trackHeight: CGFloat {
        (isTrackExpanded ? Self.expandedTrackHeight : Self.idleTrackHeight) * contentScale
    }
}

/// Isolated 5Hz seek-bar fill leaf so `player.clock.elapsed` never invalidates `DesktopNowPlayingProgress` or `.popover` anchors.
private struct NowPlayingSeekTrackLeaf: View {
    let clock: PlayerProgressClock
    let width: CGFloat
    let trackHeight: CGFloat
    let isExpanded: Bool
    let hoverFraction: CGFloat?
    let maximumProgress: TimeInterval
    let scrubbedProgress: TimeInterval?
    let inactiveProgress: TimeInterval
    let isActive: Bool
    let effectiveChorus: (start: TimeInterval, duration: TimeInterval)?
    let tint: Color

    var body: some View {
        let displayed = min(
            max(scrubbedProgress ?? (isActive ? clock.elapsed : inactiveProgress), 0),
            maximumProgress
        )
        let fraction = maximumProgress > 0 ? CGFloat(min(max(displayed / maximumProgress, 0), 1)) : 0

        ZStack(alignment: .leading) {
            Capsule()
                .fill(tint.opacity(isExpanded ? 0.28 : 0.20))

            if let hoverFraction, isExpanded {
                Rectangle()
                    .fill(tint.opacity(0.14))
                    .frame(width: width * hoverFraction)
            }

            if let chorus = effectiveChorus, maximumProgress > 0 {
                let startFrac = CGFloat(min(max(chorus.start / maximumProgress, 0), 1))
                let lenFrac = CGFloat(min(max(chorus.duration / maximumProgress, 0.015), 1 - Double(startFrac)))
                Capsule()
                    .fill(MusicTint.accent.opacity(isExpanded ? 0.68 : 0.52))
                    .frame(width: max(5, width * lenFrac), height: trackHeight)
                    .offset(x: width * startFrac)
            }

            Rectangle()
                .fill(tint.opacity(isExpanded ? 0.98 : 0.84))
                .frame(width: width * fraction)
        }
        .clipShape(.capsule)
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(isExpanded ? 0.24 : 0.08), lineWidth: 0.5)
        }
        .shadow(
            color: .white.opacity(isExpanded ? 0.16 : 0.0),
            radius: isExpanded ? 8 : 0
        )
        .frame(width: width, height: trackHeight)
    }
}

/// Isolated 1Hz timestamp leaf with crisp tabular `.contentTransition(.numericText())`.
private struct NowPlayingTimestampsRowLeaf: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let scrubbedProgress: TimeInterval?
    let inactiveProgress: TimeInterval
    let isActive: Bool
    let isHighlighted: Bool
    let contentScale: CGFloat
    let tint: Color

    var body: some View {
        let curSec: Int = {
            if let scrubbedProgress {
                return max(Int(scrubbedProgress), 0)
            }
            return isActive ? clock.elapsedSecond : max(Int(inactiveProgress), 0)
        }()
        let remBase = scrubbedProgress ?? (isActive ? Double(clock.elapsedSecond) : inactiveProgress)
        let remSec = max(Int(max(duration - remBase, 0)), 0)

        HStack {
            Text(Self.formatClock(curSec))
                .contentTransition(reduceMotion ? .identity : .numericText())
            Spacer()
            Text("−" + Self.formatClock(remSec))
                .contentTransition(reduceMotion ? .identity : .numericText())
        }
        .font(.system(size: 10.5 * contentScale, weight: .medium).monospacedDigit())
        .foregroundStyle(tint.opacity(isHighlighted ? 0.96 : 0.72))
        .animation(reduceMotion ? nil : .smooth(duration: 0.20), value: curSec)
    }

    private static func formatClock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct DesktopNowPlayingColumn: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let layout: DesktopNowPlayingLayout
    let tint: Color
    let isActive: Bool
    @Binding var activePage: DesktopInspector

    @State private var showsListenTogether = false
    @State private var presentedMixInfo: QipaoDouyinMixInfo?
    @State private var favoriteBounceTrigger = 0

    private var activeCommentCount: Int {
        guard let id = player.current?.uniqueId else { return 0 }
        return catalog.commentCountCache[id] ?? 0
    }

    var body: some View {
        let elementScale = layout.elementScale

        VStack(alignment: .leading, spacing: 0) {
            DesktopNowPlayingArtwork(
                track: player.current,
                pausedSize: layout.artworkSize,
                isPlaying: isActive && player.isPlaying
            )
            .frame(maxWidth: .infinity)
            .padding(.top, layout.artworkTopInset)

            HStack(alignment: .bottom, spacing: 8 * elementScale) {
                metadata(elementScale: elementScale)

                Spacer(minLength: 6 * elementScale)

                PlayerLiquidGlassGroup(spacing: 6 * elementScale) {
                    HStack(spacing: 6 * elementScale) {
                        favouriteButton(elementScale: elementScale)
                        commentButton(elementScale: elementScale)
                        posterButton(elementScale: elementScale)
                        rowMenu(elementScale: elementScale)
                    }
                }
            }
            .padding(.top, layout.metadataTopInset)

            DesktopNowPlayingProgress(tint: tint, isActive: isActive, scale: elementScale)
                .padding(.top, 20 * elementScale)

            DesktopNowPlayingControls(
                prominentWidth: layout.playerWidth,
                prominentScale: elementScale
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 18 * elementScale)

            Spacer()
        }
        .task(id: player.current?.uniqueId ?? "") {
            if let qTrack = player.current as? QipaoTrack, qTrack.isVideoEntity {
                _ = await catalog.resolveVideoMixIfNeeded(for: qTrack)
            }
        }
        .sheet(item: $presentedMixInfo) { mix in
            DesktopVideoEpisodesSheet(mixInfo: mix, currentTrack: player.current as? QipaoTrack)
                .environment(model)
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(catalog)
        }
    }

    private func metadata(elementScale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5 * elementScale) {
            HStack(spacing: 6 * elementScale) {
                Text(player.current?.displayTitle ?? tr("暂未播放"))
                    .font(.system(size: 18 * elementScale, weight: .bold))
                    .kerning(-0.2)
                    .lineLimit(1)

                if player.current?.isVIPTrack == true {
                    QipaoTrackVIPBadge()
                }

                if player.current?.isAITrack == true {
                    QipaoTrackAIBadge(darkBackground: true)
                }
            }
            if let qTrack = player.current as? QipaoTrack,
               let firstArtist = qTrack.artists?.first,
               (!firstArtist.id.isEmpty || firstArtist.isPureUserCreator) {
                Button {
                    catalog.navigateToArtistOrCreator(firstArtist, ui: model.ui)
                } label: {
                    Text(player.current?.displayPerformer ?? "")
                        .font(.system(size: 14 * elementScale, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
                .buttonStyle(PlayerSpringInteractiveButtonStyle())
                .help(tr(firstArtist.isPureUserCreator ? "查看创作者主页" : "查看歌手详情"))
            } else {
                Text(player.current?.displayPerformer ?? "")
                    .font(.system(size: 14 * elementScale, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }

            if let qTrack = player.current as? QipaoTrack {
                if let mix = catalog.videoMixByID[qTrack.id] {
                    Button {
                        presentedMixInfo = mix
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 10.5 * elementScale, weight: .semibold))
                                .foregroundStyle(MusicTint.accent)
                            Text("\(mix.localizedMixName) · \(tr("第 \(mix.currentEpisode) 集")) / \(tr("\(mix.totalEpisodes)集"))")
                                .font(.system(size: 11 * elementScale, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9 * elementScale, weight: .bold))
                                .foregroundStyle(.white.opacity(0.62))
                        }
                    }
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            overDarkBackdrop: true,
                            horizontalPadding: 9,
                            verticalPadding: 3.5
                        )
                    )
                    .padding(.top, 2)
                }

                let tags = Array(qTrack.extractedHashtags.prefix(3))
                if !tags.isEmpty {
                    PlayerLiquidGlassGroup(spacing: 5) {
                        HStack(spacing: 5) {
                            ForEach(tags, id: \.self) { tag in
                                Button {
                                    catalog.openHashtagTopic(tag, ui: model.ui)
                                } label: {
                                    Text("#\(tag)")
                                        .font(.system(size: 11 * elementScale, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.78))
                                }
                                .buttonStyle(
                                    PlayerGlassCapsuleButtonStyle(
                                        overDarkBackdrop: true,
                                        horizontalPadding: 7,
                                        verticalPadding: 2.5
                                    )
                                )
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder
    private func commentButton(elementScale: CGFloat) -> some View {
        let isShowingComments = activePage == .comments
        let count = activeCommentCount

        if count > 0 {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                    activePage = isShowingComments ? .lyrics : .comments
                }
            } label: {
                HStack(spacing: 4.5 * elementScale) {
                    Image(systemName: isShowingComments ? "bubble.left.fill" : "bubble.left")
                        .font(.system(size: 12.5 * elementScale, weight: .semibold))
                        .foregroundStyle(isShowingComments ? MusicTint.accent : .white)

                    Text(Self.abbreviateCount(count))
                        .font(.system(size: 11.5 * elementScale, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isShowingComments ? MusicTint.accent : .white.opacity(0.92))
                }
            }
            .buttonStyle(
                PlayerGlassCapsuleButtonStyle(
                    tint: isShowingComments ? MusicTint.accent : nil,
                    isSelected: isShowingComments,
                    overDarkBackdrop: true,
                    horizontalPadding: 9.5 * elementScale,
                    verticalPadding: 5.5 * elementScale
                )
            )
            .help(tr("查看评论"))
        } else {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                    activePage = isShowingComments ? .lyrics : .comments
                }
            } label: {
                Image(systemName: isShowingComments ? "bubble.left.fill" : "bubble.left")
                    .font(.system(size: 13 * elementScale, weight: .semibold))
                    .foregroundStyle(isShowingComments ? MusicTint.accent : .white)
            }
            .buttonStyle(
                PlayerGlassCircleButtonStyle(
                    size: 28 * elementScale,
                    isSelected: isShowingComments,
                    overDarkBackdrop: true
                )
            )
            .help(tr("查看评论"))
        }
    }

    private static func abbreviateCount(_ count: Int) -> String {
        switch QipaoL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 {
                return String(format: "%.1fM", Double(count) / 1_000_000.0)
            }
            if count >= 1_000 {
                return String(format: "%.1fK", Double(count) / 1_000.0)
            }
            return "\(count)"
        case .zhHant:
            if count >= 100_000_000 {
                return String(format: "%.1f億", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1f萬", Double(count) / 10_000.0)
            }
            return "\(count)"
        case .zhHans:
            if count >= 100_000_000 {
                return String(format: "%.1f亿", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1fw", Double(count) / 10_000.0)
            }
            return "\(count)"
        }
    }

    private func favouriteButton(elementScale: CGFloat) -> some View {
        let kept = player.current.map { library.isFavorite($0.uniqueId) } == true

        return Button {
            guard let track = player.current else { return }
            if !reduceMotion {
                favoriteBounceTrigger += 1
            }
            library.toggleFavorite(track)
        } label: {
            Image(systemName: kept ? "heart.fill" : "heart")
                .font(.system(size: 13 * elementScale, weight: .semibold))
                .foregroundStyle(kept ? MusicTint.accent : .white)
                .symbolEffect(.bounce, options: .speed(1.3), value: favoriteBounceTrigger)
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 28 * elementScale,
                tint: kept ? MusicTint.accent : nil,
                isSelected: kept,
                overDarkBackdrop: true
            )
        )
        .help(tr(kept ? "取消喜欢" : "喜欢"))
    }

    fileprivate func videoDisplayToggleButton(elementScale: CGFloat) -> some View {
        let showingVideo = player.prefersVideoDisplay
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.08)) {
                player.prefersVideoDisplay.toggle()
            }
        } label: {
            Image(systemName: showingVideo ? "photo" : "play.rectangle.fill")
                .font(.system(size: 12.5 * elementScale, weight: .semibold))
                .foregroundStyle(.white)
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 28 * elementScale, overDarkBackdrop: true))
        .help(tr(showingVideo ? "切换为封面模式" : "切换为视频画面"))
    }

    fileprivate func posterButton(elementScale: CGFloat) -> some View {
        Button {
            if let track = player.current {
                model.ui.openLyricPoster(for: track)
            }
        } label: {
            Image(systemName: "photo.artframe")
                .font(.system(size: 12.5 * elementScale, weight: .semibold))
                .foregroundStyle(.white)
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 28 * elementScale, overDarkBackdrop: true))
        .help(tr("歌词海报工坊"))
    }

    private func listenTogetherButton(elementScale: CGFloat) -> some View {
        let active = model.listenTogether.isActive
        return Button {
            showsListenTogether.toggle()
        } label: {
            Image(systemName: active ? "person.2.wave.2.fill" : "person.2.wave.2")
                .font(.system(size: 12 * elementScale, weight: .semibold))
                .foregroundStyle(active ? MusicTint.accent : .white)
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 28 * elementScale,
                isSelected: active,
                overDarkBackdrop: true
            )
        )
        .help(tr("一起听"))
        .popover(isPresented: $showsListenTogether, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(catalog)
                .environmentObject(library)
        }
    }

    private func rowMenu(elementScale: CGFloat) -> some View {
        DesktopNowPlayingOverflowMenu(elementScale: elementScale)
    }
}

struct DesktopNowPlayingOverflowMenu: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    let elementScale: CGFloat
    @State private var showsMenuListenTogether = false

    var body: some View {
        Menu {
            if let track = player.current {
                Section(tr("汽水音效")) {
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
                Section(tr("音质选择")) {
                    ForEach(QipaoAudioQuality.allCases) { q in
                        Button {
                            player.preferredQuality = q
                        } label: {
                            HStack {
                                Text(q.displayTitle)
                                if player.preferredQuality == q {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Section(tr("倍速播放")) {
                    ForEach(QipaoPlaybackSpeed.allCases) { speed in
                        Button {
                            player.playbackRate = speed.rawValue
                        } label: {
                            HStack {
                                Text(speed.menuTitle)
                                if abs(player.playbackRate - speed.rawValue) < 0.02 {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                let outputDevs = OutputDeviceMonitor.availableOutputDevices()
                if !outputDevs.isEmpty {
                    Menu(tr("音频输出设备")) {
                        ForEach(outputDevs) { dev in
                            Button {
                                player.selectAudioOutputDevice(dev.id)
                            } label: {
                                HStack {
                                    Text(dev.name)
                                    if dev.isCurrentDefault {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
                Divider()
                Toggle(tr("黑胶唱机模式"), isOn: Binding(
                    get: { player.isVinylTurntableMode },
                    set: { player.isVinylTurntableMode = $0 }
                ))
                Toggle(tr("气氛弹幕"), isOn: Binding(
                    get: { player.isDanmakuEnabled },
                    set: { player.isDanmakuEnabled = $0 }
                ))
                Toggle(tr("副歌巡航模式"), isOn: Binding(
                    get: { player.isChorusPreviewMode },
                    set: { player.isChorusPreviewMode = $0 }
                ))
                Toggle(tr("无限漫游续播"), isOn: Binding(
                    get: { player.isAutoplayEnabled },
                    set: { player.isAutoplayEnabled = $0 }
                ))
                Menu {
                    ForEach(QipaoSleepTimerOption.allCases) { opt in
                        Button {
                            player.setSleepTimer(opt)
                        } label: {
                            HStack {
                                Text(opt.displayTitle)
                                if player.sleepTimerOption == opt {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    if let badge = player.sleepTimerStatusLabel {
                        Label(tr("睡眠定时（\(badge)）"), systemImage: "moon.zzz.fill")
                    } else {
                        Label(tr("睡眠定时"), systemImage: "moon.zzz")
                    }
                }
                Button(tr("开启相似歌曲漫游"), systemImage: "sparkles") {
                    Task { await model.catalog.startRelatedRadio(seedTrack: track, player: player, library: library) }
                }
                Button(tr("不喜欢此内容"), systemImage: "hand.thumbsdown") {
                    Task { await model.catalog.dislike(track, player: player) }
                }
                if let qTrack = track as? QipaoTrack, let firstArt = qTrack.artists?.first {
                    let targetID = firstArt.isPureUserCreator ? (firstArt.userInfo?.id ?? firstArt.id) : firstArt.id
                    let targetType = firstArt.isPureUserCreator ? "user" : "artist"
                    if !targetID.isEmpty {
                        let alreadyBlocked = model.catalog.isEntityBlocked(targetID)
                        Button(
                            tr(alreadyBlocked ? "移出黑名单" : (firstArt.isPureUserCreator ? "拉黑该视频创作者" : "拉黑该歌手")),
                            systemImage: alreadyBlocked ? "hand.raised.slash" : "hand.raised"
                        ) {
                            let name = firstArt.displayName.isEmpty ? track.displayPerformer : firstArt.displayName
                            Task {
                                await model.catalog.setAccountBlocked(
                                    id: targetID,
                                    itemType: targetType,
                                    name: name,
                                    blocked: !alreadyBlocked
                                )
                            }
                        }
                    }
                }
                Divider()
                Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
                    model.ui.openLyricPoster(for: track)
                }
                Button(tr("发起一起听…"), systemImage: "person.2.wave.2") {
                    showsMenuListenTogether = true
                }
                if !track.uniqueId.hasPrefix("local:") {
                    Button(tr("复制分享口令"), systemImage: "square.and.arrow.up") {
                        let held = track
                        Task {
                            await model.catalog.copyShareLink(
                                itemType: "track",
                                itemID: held.uniqueId,
                                title: held.displayTitle,
                                subtitle: held.displayPerformer
                            )
                        }
                    }
                }
                if !track.isDownloaded && !track.uniqueId.hasPrefix("local:") {
                    Button(tr("下载到本地"), systemImage: "arrow.down.circle") {
                        let sound = player, held = track
                        Task { await sound.download(held) }
                    }
                }
                Button(tr("桌面歌词"), systemImage: "captions.bubble") {
                    model.floatingLyrics.toggle()
                }
                Divider()
                DesktopPlaylistMenuItems(track: track)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13 * elementScale, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28 * elementScale, height: 28 * elementScale)
                .contentShape(.circle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28 * elementScale, height: 28 * elementScale)
        .tint(.white)
        .foregroundStyle(.white)
        .modifier(DesktopNowPlayingCircularGlass())
        .popover(isPresented: $showsMenuListenTogether, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(library)
        }
    }
}

struct DesktopNowPlayingControls: View {
    @EnvironmentObject private var player: Player
    var prominentWidth: CGFloat
    var prominentScale: CGFloat = 1

    private var scale: CGFloat { max(prominentScale, 1) }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                player.setShuffled(!player.isShuffled)
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(player.isShuffled ? MusicTint.accent : .white.opacity(0.68))
            }
            .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 34 * scale, overDarkBackdrop: true))
            .help(tr(player.isShuffled ? "关闭随机播放" : "开启随机播放"))

            Spacer()

            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 22 * scale, weight: .semibold))
            }
            .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 42 * scale, overDarkBackdrop: true))
            .disabled(!player.hasPrevious)
            .help(tr("上一首"))

            Spacer()

            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 32 * scale, weight: .bold))
                    .contentTransition(
                        .symbolEffect(.replace, options: .speed(DesktopPlayerMotion.playbackSymbolSpeed))
                    )
            }
            .buttonStyle(
                PlayerSpringTransportButtonStyle(
                    haloSize: 54 * scale,
                    overDarkBackdrop: true,
                    isPrimaryPlay: true
                )
            )
            .help(tr(player.isPlaying ? "暂停（空格键）" : "播放（空格键）"))

            Spacer()

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 22 * scale, weight: .semibold))
            }
            .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 42 * scale, overDarkBackdrop: true))
            .disabled(!player.hasNext)
            .help(tr("下一首"))

            Spacer()

            Button {
                player.cycleRepeatMode()
            } label: {
                Image(systemName: player.repeatSystemImage)
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.68) : MusicTint.accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 34 * scale, overDarkBackdrop: true))
            .help(tr("循环模式"))
        }
        .frame(width: prominentWidth)
        .foregroundStyle(.white)
    }
}

/// Centered, true-aspect-ratio Cinema Stage for Qipao MVs & Douyin Music Videos (`16:9`, `21:9`, `4:3`, or `9:16` vertical).
/// Replaces the 2-column lyrics split when playing a video so there is no empty "No Lyrics Available" pane on the right.
struct DesktopNowPlayingVideoCinemaView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewport: CGSize
    let layout: DesktopNowPlayingLayout
    let tint: Color
    let isActive: Bool
    @Binding var activePage: DesktopInspector

    @State private var showsListenTogether = false
    @State private var presentedMixInfo: QipaoDouyinMixInfo?

    private var videoAspect: CGFloat {
        min(max(player.activeVideoAspectRatio ?? (16.0 / 9.0), 0.45), 2.6)
    }

    private var activeMixInfo: QipaoDouyinMixInfo? {
        guard let id = player.current?.uniqueId else { return nil }
        return catalog.videoMixByID[id]
    }

    private var activeChapters: [QipaoVideoChapter] {
        guard let qTrack = player.current as? QipaoTrack else { return [] }
        return qTrack.extractVideoChapters(fallbackDurationSeconds: max(player.duration, Double(qTrack.durationSeconds ?? 0)))
    }

    private var fittedVideoSize: CGSize {
        let scale = layout.elementScale
        let extraChapterReserve: CGFloat = (activeChapters.isEmpty && activeMixInfo == nil) ? 0 : (34 * scale)
        let maxW = max(viewport.width - 112, 320)
        let maxH = max(viewport.height - layout.chromeHeight - (188 * scale) - extraChapterReserve, 180)
        if maxW / maxH > videoAspect {
            let h = maxH
            return CGSize(width: h * videoAspect, height: h)
        } else {
            let w = maxW
            return CGSize(width: w, height: w / videoAspect)
        }
    }

    private var activeCommentCount: Int {
        guard let id = player.current?.uniqueId else { return 0 }
        return catalog.commentCountCache[id] ?? 0
    }

    var body: some View {
        let scale = layout.elementScale
        let vSize = fittedVideoSize
        let deckWidth = min(max(vSize.width, 440 * scale), 680 * scale)
        let chapters = activeChapters

        VStack(spacing: 0) {
            Spacer(minLength: 10 * scale)

            // True-Aspect-Ratio Video Surface (Zero Cropping)
            ZStack {
                Color.black

                if model.ui.isNowPlayingPresented,
                   !model.ui.isMainWindowOccluded,
                   let avPlayer = player.activeVideoPlayer {
                    DesktopInlineVideoSurface(avPlayer: avPlayer, videoGravity: .resizeAspect)
                } else if let track = player.current {
                    DesktopArtworkView(track: track, side: max(vSize.width, vSize.height), cornerRadius: 0)
                        .opacity(0.75)

                    if player.isFetchingFile {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(.white)
                    }
                }
            }
            .frame(width: vSize.width, height: vSize.height)
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
            }
            .shadow(color: .black.opacity(0.48), radius: 30, y: 16)
            .contentShape(.rect(cornerRadius: 14))
            .onTapGesture {
                player.toggle()
            }

            Spacer(minLength: 14 * scale)

            // Centered Cinema Control Deck
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 10 * scale) {
                    VStack(alignment: .leading, spacing: 4 * scale) {
                        HStack(spacing: 6 * scale) {
                            Text(player.current?.displayTitle ?? tr("暂未播放"))
                                .font(.system(size: 17.5 * scale, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if let mt = player.current?.qipaoMediaType, (mt == "mv" || mt == "ugc_video") {
                                Text(mt == "mv" ? "MV" : tr("视频"))
                                    .font(.system(size: 9.5 * scale, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.86))
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(.white.opacity(0.14), in: .rect(cornerRadius: 4, style: .continuous))
                            }

                            if player.current?.isVIPTrack == true {
                                QipaoTrackVIPBadge()
                            }
                        }

                        HStack(spacing: 8) {
                            if let qTrack = player.current as? QipaoTrack,
                               let firstArtist = qTrack.artists?.first,
                               (!firstArtist.id.isEmpty || firstArtist.isPureUserCreator) {
                                Button {
                                    catalog.navigateToArtistOrCreator(firstArtist, ui: model.ui)
                                } label: {
                                    Text(player.current?.displayPerformer ?? "")
                                        .font(.system(size: 13.5 * scale, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.66))
                                        .lineLimit(1)
                                }
                                .buttonStyle(PlayerSpringInteractiveButtonStyle())
                                .help(tr(firstArtist.isPureUserCreator ? "查看创作者主页" : "查看歌手详情"))
                            } else {
                                Text(player.current?.displayPerformer ?? "")
                                    .font(.system(size: 13.5 * scale, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.62))
                                    .lineLimit(1)
                            }

                            if let qTrack = player.current as? QipaoTrack {
                                PlayerLiquidGlassGroup(spacing: 6) {
                                    HStack(spacing: 6) {
                                        ForEach(Array(qTrack.extractedHashtags.prefix(2)), id: \.self) { tag in
                                            Button {
                                                catalog.openHashtagTopic(tag, ui: model.ui)
                                            } label: {
                                                Text("#\(tag)")
                                                    .font(.system(size: 11 * scale, weight: .medium))
                                                    .foregroundStyle(.white.opacity(0.80))
                                            }
                                            .buttonStyle(
                                                PlayerGlassCapsuleButtonStyle(
                                                    overDarkBackdrop: true,
                                                    horizontalPadding: 7,
                                                    verticalPadding: 2
                                                )
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Spacer(minLength: 12 * scale)

                    PlayerLiquidGlassGroup(spacing: 6 * scale) {
                        HStack(spacing: 6 * scale) {
                            if let mix = activeMixInfo {
                                cinemaEpisodesButton(mix: mix, scale: scale)
                            }
                            cinemaFavouriteButton(scale: scale)
                            cinemaCommentButton(scale: scale)
                            cinemaListenTogetherButton(scale: scale)
                            DesktopNowPlayingOverflowMenu(elementScale: scale)
                        }
                    }
                }

                if let mix = activeMixInfo {
                    Button {
                        presentedMixInfo = mix
                    } label: {
                        HStack(spacing: 6.5) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 11 * scale, weight: .semibold))
                                .foregroundStyle(MusicTint.accent)

                            Text("\(mix.localizedMixName) · \(tr("第 \(mix.currentEpisode) 集")) / \(tr("共 \(mix.totalEpisodes) 集"))")
                                .font(.system(size: 12 * scale, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.95))
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Text(tr("选集"))
                                .font(.system(size: 11 * scale, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))

                            Image(systemName: "chevron.right")
                                .font(.system(size: 10 * scale, weight: .bold))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            overDarkBackdrop: true,
                            horizontalPadding: 12,
                            verticalPadding: 6.5
                        )
                    )
                    .padding(.top, 10 * scale)
                }

                if !chapters.isEmpty {
                    DesktopNowPlayingVideoChapterStrip(
                        chapters: chapters,
                        clock: player.clock,
                        scale: scale,
                        onSelect: { chapter in
                            player.seek(to: chapter.startSeconds)
                            if !player.isPlaying {
                                player.resume()
                            }
                        }
                    )
                    .padding(.top, 10 * scale)
                }

                DesktopNowPlayingProgress(tint: tint, isActive: isActive, scale: scale)
                    .padding(.top, (chapters.isEmpty ? 14 : 10) * scale)

                DesktopNowPlayingControls(
                    prominentWidth: min(deckWidth, 360 * scale),
                    prominentScale: scale
                )
                .frame(maxWidth: .infinity)
                .padding(.top, 14 * scale)
            }
            .frame(width: deckWidth)

            Spacer(minLength: 20 * scale)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.06), value: videoAspect)
        .task(id: player.current?.uniqueId ?? "") {
            if let qTrack = player.current as? QipaoTrack, qTrack.isVideoEntity {
                _ = await catalog.resolveVideoMixIfNeeded(for: qTrack)
            }
        }
        .sheet(item: $presentedMixInfo) { mix in
            DesktopVideoEpisodesSheet(mixInfo: mix, currentTrack: player.current as? QipaoTrack)
                .environment(model)
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(catalog)
        }
    }

    private func cinemaEpisodesButton(mix: QipaoDouyinMixInfo, scale: CGFloat) -> some View {
        Button {
            presentedMixInfo = mix
        } label: {
            HStack(spacing: 4.5 * scale) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 11.5 * scale, weight: .semibold))
                    .foregroundStyle(.white)
                Text(tr("\(mix.totalEpisodes)集"))
                    .font(.system(size: 11.5 * scale, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.94))
            }
            .padding(.horizontal, 9.5 * scale)
            .frame(height: 28 * scale)
            .contentShape(.capsule)
            .modifier(DesktopNowPlayingGlassCapsule())
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
        .help("\(mix.localizedMixName) · \(tr("选集"))")
    }

    private func cinemaFavouriteButton(scale: CGFloat) -> some View {
        let kept = player.current.map { library.isFavorite($0.uniqueId) } == true
        return Button {
            guard let track = player.current else { return }
            library.toggleFavorite(track)
        } label: {
            Image(systemName: kept ? "heart.fill" : "heart")
                .font(.system(size: 13 * scale, weight: .semibold))
                .foregroundStyle(kept ? MusicTint.accent : .white)
                .frame(width: 28 * scale, height: 28 * scale)
                .contentShape(.circle)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
        .modifier(DesktopNowPlayingCircularGlass())
    }

    private func cinemaCommentButton(scale: CGFloat) -> some View {
        let count = activeCommentCount
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                activePage = .comments
            }
        } label: {
            if count > 0 {
                HStack(spacing: 4.5 * scale) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 12.5 * scale, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("\(count)")
                        .font(.system(size: 11.5 * scale, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 9.5 * scale)
                .frame(height: 28 * scale)
                .contentShape(.capsule)
                .modifier(DesktopNowPlayingGlassCapsule())
            } else {
                Image(systemName: "bubble.left")
                    .font(.system(size: 13 * scale, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28 * scale, height: 28 * scale)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
        .help(tr("查看评论"))
    }

    private func cinemaListenTogetherButton(scale: CGFloat) -> some View {
        let active = model.listenTogether.isActive
        return Button {
            showsListenTogether.toggle()
        } label: {
            Image(systemName: active ? "person.2.wave.2.fill" : "person.2.wave.2")
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundStyle(active ? MusicTint.accent : .white)
                .frame(width: 28 * scale, height: 28 * scale)
                .contentShape(.circle)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
        .modifier(DesktopNowPlayingCircularGlass())
        .help(tr("一起听"))
        .popover(isPresented: $showsListenTogether, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(catalog)
                .environmentObject(library)
        }
    }
}

/// Interactive horizontal chapter strip for long `听视频` compilations and multi-segment MVs.
private struct DesktopNowPlayingVideoChapterStrip: View {
    let chapters: [QipaoVideoChapter]
    let clock: PlayerProgressClock
    let scale: CGFloat
    let onSelect: (QipaoVideoChapter) -> Void

    private var activeIndex: Int {
        let now = Double(clock.elapsedSecond)
        var best = 0
        for (idx, chapter) in chapters.enumerated() where now + 0.5 >= chapter.startSeconds {
            best = idx
        }
        return best
    }

    var body: some View {
        let currentIdx = activeIndex
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(chapters.enumerated()), id: \.element.id) { idx, chapter in
                        let selected = (idx == currentIdx)
                        Button {
                            onSelect(chapter)
                        } label: {
                            HStack(spacing: 5) {
                                Text(chapter.formattedTimestamp)
                                    .font(.system(size: 10.5 * scale, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(selected ? .black : .white.opacity(0.62))

                                Text(chapter.title)
                                    .font(.system(size: 11 * scale, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .black : .white.opacity(0.90))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(
                                selected ? Color.white.opacity(0.92) : Color.white.opacity(0.10),
                                in: .capsule
                            )
                            .overlay {
                                Capsule()
                                    .strokeBorder(.white.opacity(selected ? 0 : 0.14), lineWidth: 0.5)
                            }
                            .contentShape(.capsule)
                        }
                        .buttonStyle(PlayerSpringInteractiveButtonStyle())
                        .id(chapter.id)
                    }
                }
                .padding(.vertical, 1)
            }
            .onChange(of: currentIdx) { _, newIdx in
                guard chapters.indices.contains(newIdx) else { return }
                withAnimation(.smooth(duration: 0.22)) {
                    reader.scrollTo(chapters[newIdx].id, anchor: .center)
                }
            }
        }
    }
}

/// Official Qishui Mobile `合集 · 选集` Compilation Episodes Sheet (`土耳其合集 · 232集`)
/// with quick action controls (`倍速播放`, `关闭画面`, `少推荐`, `查看作者`, `定时`), range jump tabs (`1–50`, `51–100`, ...),
/// `顺序播放 / 倒序排列`, and 1-click episode queue playback.
struct DesktopVideoEpisodesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController

    let mixInfo: QipaoDouyinMixInfo
    let currentTrack: QipaoTrack?

    private static let rangeChunkSize = 50

    @State private var episodes: [QipaoDouyinMixEpisode] = []
    @State private var isLoading = true
    @State private var selectedRangeIndex = 0
    @State private var isReversedOrder = false
    @State private var filterText = ""

    private var episodeRanges: [(index: Int, startEp: Int, endEp: Int, label: String)] {
        let total = max(1, mixInfo.totalEpisodes)
        var out: [(Int, Int, Int, String)] = []
        var idx = 0
        var start = 1
        while start <= total {
            let end = min(start + Self.rangeChunkSize - 1, total)
            out.append((idx, start, end, "\(start)–\(end)"))
            idx += 1
            start = end + 1
        }
        return out
    }

    private var displayedEpisodes: [QipaoDouyinMixEpisode] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [QipaoDouyinMixEpisode]
        if q.isEmpty {
            filtered = episodes
        } else {
            filtered = episodes.filter {
                $0.track.name.localizedCaseInsensitiveContains(q)
                    || "\($0.episodeNumber)".contains(q)
            }
        }
        return isReversedOrder ? Array(filtered.reversed()) : filtered
    }

    var body: some View {
        let _ = AppLocalization.shared.language

        VStack(spacing: 0) {
            // 1. Mobile-Faithful Compilation Header (`土耳其合集 · 232集` / `锁屏也能继续听`)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)

                        Text("\(mixInfo.localizedMixName) · \(tr("\(mixInfo.totalEpisodes)集"))")
                            .font(.system(size: 16.5, weight: .bold).monospacedDigit())
                            .lineLimit(1)
                    }

                    Text(mixInfo.desc?.isEmpty == false ? mixInfo.desc! : tr("锁屏与后台也能继续听"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(tr("搜索集数或标题…"), text: $filterText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 140)
                    if !filterText.isEmpty {
                        Button {
                            filterText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(PlayerSpringInteractiveButtonStyle())
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: .capsule)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(PlayerGlassCircleButtonStyle(size: 28))
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // 2. Quick Action Strip (`倍速播放`, `关闭画面`, `少推荐`, `查看作者`, `定时`)
            quickActionBar
                .padding(.horizontal, 18)
                .padding(.bottom, 14)

            Divider()

            // 3. Playlist Header + Range Jump Pills + Order Toggle (`播放列表` + `顺序播放`)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("播放列表"))
                            .font(.system(size: 15, weight: .bold))
                        HStack(spacing: 4) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 10))
                            Text("\(mixInfo.localizedMixName) · \(tr("\(mixInfo.totalEpisodes)集"))")
                                .font(.system(size: 11.5).monospacedDigit())
                        }
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        isReversedOrder.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 11, weight: .semibold))
                            Text(tr(isReversedOrder ? "倒序排列" : "顺序播放"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            isSelected: isReversedOrder,
                            horizontalPadding: 11,
                            verticalPadding: 5.5
                        )
                    )
                }

                if episodeRanges.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        PlayerLiquidGlassGroup(spacing: 6) {
                            HStack(spacing: 6) {
                                ForEach(episodeRanges, id: \.index) { rng in
                                    let selected = (rng.index == selectedRangeIndex)
                                    Button {
                                        guard selectedRangeIndex != rng.index else { return }
                                        selectedRangeIndex = rng.index
                                        Task { await loadRange(rng.index) }
                                    } label: {
                                        Text(tr("第 \(rng.label) 集"))
                                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium).monospacedDigit())
                                    }
                                    .buttonStyle(
                                        PlayerGlassCapsuleButtonStyle(
                                            tint: selected ? MusicTint.accent : nil,
                                            isProminent: selected,
                                            isSelected: selected,
                                            horizontalPadding: 10,
                                            verticalPadding: 4.5
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            // 4. Scrollable Episode Rows (`第 187 集 | ... 21:00 ♡ 7609`)
            if isLoading && episodes.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(tr("正在加载合集剧集…"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayedEpisodes.isEmpty {
                ContentUnavailableView(
                    filterText.isEmpty ? tr("暂无剧集") : tr("未找到匹配剧集"),
                    systemImage: "film.stack"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(displayedEpisodes) { ep in
                                episodeRow(ep)
                                    .id(ep.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                    .onAppear {
                        if let activeID = player.current?.uniqueId,
                           displayedEpisodes.contains(where: { $0.id == activeID }) {
                            proxy.scrollTo(activeID, anchor: .center)
                        }
                    }
                    .onChange(of: episodes.count) { _, _ in
                        if let activeID = player.current?.uniqueId,
                           displayedEpisodes.contains(where: { $0.id == activeID }) {
                            DispatchQueue.main.async {
                                proxy.scrollTo(activeID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: 520, height: 620)
        .task(id: mixInfo.mixID) {
            let initialIdx = max(0, (mixInfo.currentEpisode - 1) / Self.rangeChunkSize)
            selectedRangeIndex = initialIdx
            await loadRange(initialIdx)
        }
    }

    private var quickActionBar: some View {
        let isAudioOnly = player.isPureAudioVideoMode || !player.prefersVideoDisplay
        return HStack(spacing: 14) {
            // 1. 倍速播放
            Menu {
                ForEach(QipaoPlaybackSpeed.allCases) { speed in
                    Button {
                        player.playbackRate = speed.rawValue
                    } label: {
                        HStack {
                            Text(speed.label)
                            if abs(player.playbackRate - speed.rawValue) < 0.01 {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                quickActionTile(
                    topText: player.playbackSpeedLabel,
                    symbol: nil,
                    label: tr("倍速播放"),
                    highlighted: abs(player.playbackRate - 1.0) >= 0.02
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)

            // 2. 关闭画面 / 开启画面
            Button {
                let nextPure = !isAudioOnly
                player.isPureAudioVideoMode = nextPure
                player.prefersVideoDisplay = !nextPure
            } label: {
                quickActionTile(
                    topText: nil,
                    symbol: isAudioOnly ? "play.rectangle.fill" : "rectangle.slash",
                    label: tr(isAudioOnly ? "开启画面" : "关闭画面"),
                    highlighted: isAudioOnly
                )
            }
            .buttonStyle(PlayerSpringInteractiveButtonStyle())

            // 3. 少推荐
            Button {
                if let target = currentTrack ?? (player.current as? QipaoTrack) {
                    Task { await catalog.dislike(target, player: player) }
                    dismiss()
                }
            } label: {
                quickActionTile(
                    topText: nil,
                    symbol: "hand.thumbsdown",
                    label: tr("少推荐"),
                    highlighted: false
                )
            }
            .buttonStyle(PlayerSpringInteractiveButtonStyle())

            // 4. 查看作者
            Button {
                let author = currentTrack?.artists?.first
                    ?? episodes.first?.track.artists?.first
                    ?? (player.current as? QipaoTrack)?.artists?.first
                if let author {
                    dismiss()
                    catalog.navigateToArtistOrCreator(author, ui: model.ui)
                }
            } label: {
                quickActionTile(
                    topText: nil,
                    symbol: "person.crop.circle",
                    label: tr("查看作者"),
                    highlighted: false
                )
            }
            .buttonStyle(PlayerSpringInteractiveButtonStyle())

            // 5. 定时关闭
            Menu {
                ForEach(QipaoSleepTimerOption.allCases) { opt in
                    Button {
                        player.setSleepTimer(opt)
                    } label: {
                        HStack {
                            Text(opt.displayTitle)
                            if player.sleepTimerOption == opt {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                quickActionTile(
                    topText: player.sleepTimerStatusLabel,
                    symbol: player.sleepTimerStatusLabel == nil ? "timer" : nil,
                    label: tr("定时"),
                    highlighted: player.sleepTimerOption != .off
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .frame(maxWidth: .infinity)
    }

    private func quickActionTile(
        topText: String?,
        symbol: String?,
        label: String,
        highlighted: Bool
    ) -> some View {
        VStack(spacing: 6) {
            ZStack {
                quickActionGlassCircle(highlighted: highlighted)
                    .frame(width: 44, height: 44)

                if let topText, !topText.isEmpty {
                    Text(topText)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(highlighted ? MusicTint.accent : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 4)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(highlighted ? MusicTint.accent : .primary)
                }
            }

            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func quickActionGlassCircle(highlighted: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass: Glass = highlighted
                ? .regular.tint(MusicTint.accent.opacity(0.28)).interactive()
                : .regular.interactive()
            Circle()
                .fill(highlighted ? MusicTint.accent.opacity(0.12) : .clear)
                .glassEffect(glass, in: .circle)
        } else {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay {
                    Circle().fill(highlighted ? MusicTint.accent.opacity(0.16) : Color.primary.opacity(0.05))
                }
                .overlay {
                    Circle().strokeBorder(
                        highlighted ? MusicTint.accent.opacity(0.42) : Color.white.opacity(0.26),
                        lineWidth: 0.75
                    )
                }
        }
        #else
        Circle()
            .fill(.ultraThinMaterial)
            .overlay {
                Circle().fill(highlighted ? MusicTint.accent.opacity(0.16) : Color.primary.opacity(0.05))
            }
            .overlay {
                Circle().strokeBorder(
                    highlighted ? MusicTint.accent.opacity(0.42) : Color.white.opacity(0.26),
                    lineWidth: 0.75
                )
            }
        #endif
    }

    private func episodeRow(_ ep: QipaoDouyinMixEpisode) -> some View {
        let isCurrent = (player.current?.uniqueId == ep.track.id)
        return Button {
            let queue = episodes.map(\.track)
            player.play(ep.track, in: queue)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    DesktopArtworkView(
                        url: ep.track.coverURL(sidePixels: 320),
                        side: 84,
                        cornerRadius: 7
                    )
                    .frame(width: 84, height: 50)
                    .clipped()
                    .clipShape(.rect(cornerRadius: 7, style: .continuous))

                    if isCurrent {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(.black.opacity(0.42))
                            .frame(width: 84, height: 50)

                        Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("\(tr("第 \(ep.episodeNumber) 集")) | \(ep.track.name)")
                        .font(.system(size: 13.5, weight: isCurrent ? .bold : .medium))
                        .foregroundStyle(isCurrent ? MusicTint.accent : .primary)
                        .lineLimit(1)

                    HStack(spacing: 14) {
                        if let secs = ep.track.durationSeconds, secs > 0 {
                            Text(Self.formatEpisodeDuration(secs))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        if ep.diggCount > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "heart")
                                    .font(.system(size: 10.5))
                                Text(Self.compactLikes(ep.diggCount))
                                    .font(.system(size: 11.5).monospacedDigit())
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                isCurrent ? MusicTint.accent.opacity(0.11) : Color.clear,
                in: .rect(cornerRadius: 9, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
    }

    private func loadRange(_ rangeIndex: Int) async {
        isLoading = true
        defer { isLoading = false }
        let startCursor = max(0, rangeIndex * Self.rangeChunkSize)
        var collected: [QipaoDouyinMixEpisode] = []
        var cursor = startCursor
        var remaining = Self.rangeChunkSize
        while remaining > 0 {
            let batchCount = min(remaining, 30)
            let page = await catalog.fetchVideoMixEpisodes(
                mixInfo: mixInfo,
                cursor: cursor,
                count: batchCount,
                library: library
            )
            guard !page.episodes.isEmpty else { break }
            let seen = Set(collected.map(\.id))
            let fresh = page.episodes.filter { !seen.contains($0.id) }
            collected.append(contentsOf: fresh)
            remaining -= fresh.count
            if !page.hasMore || page.nextCursor <= cursor || fresh.isEmpty {
                break
            }
            cursor = page.nextCursor
        }
        episodes = collected.sorted { $0.episodeNumber < $1.episodeNumber }
    }

    private static func formatEpisodeDuration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private static func compactLikes(_ count: Int) -> String {
        switch QipaoL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
            if count >= 10_000 { return String(format: "%.1fK", Double(count) / 1_000.0) }
            return "\(count)"
        case .zhHant:
            if count >= 10_000 { return String(format: "%.1f萬", Double(count) / 10_000.0) }
            return "\(count)"
        case .zhHans:
            if count >= 10_000 { return String(format: "%.1fw", Double(count) / 10_000.0) }
            return "\(count)"
        }
    }
}

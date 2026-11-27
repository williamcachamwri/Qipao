import AppKit
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Full-bleed atmospheric backdrop for `漫游` (`DesktopStreamFeedPane`), mounted behind `NavigationStack` and
/// `DesktopTabBottomPlayer` in `DesktopTabPage` so there are zero top titlebar or bottom player seams.
struct DesktopStreamAmbientBackdrop: View {
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var artwork: CoverArtwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeTrack: (any Playable)? {
        player.current ?? catalog.streamTracks.first
    }

    var body: some View {
        let _ = artwork.revision
        let resolvedImg = activeTrack.flatMap { artwork.largest(for: $0) }

        GeometryReader { proxy in
            ZStack {
                Color(red: 0.07, green: 0.07, blue: 0.085)

                if let resolvedImg {
                    Image(doni: resolvedImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width * 1.35, height: proxy.size.height * 1.35)
                        .blur(radius: 96)
                        .saturation(1.12)
                        .opacity(0.50)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: activeTrack?.uniqueId)
                }

                Color.black.opacity(0.22)

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.18),
                        Color.black.opacity(0.30),
                        Color.black.opacity(0.58)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Official Qishui `/player-feed` (`PlayerBox` + `MusicPickbar`) translated into native Apple HIG for `QishuiMac`.
///
/// Edge-to-edge atmospheric canvas, a single quiet scene-mode selector in the top-left, a centered cover/video +
/// minimalist icon-only action row paired with pure word-synced KRC lyrics, and a subtle vertical `MusicPickbar` on the right.
struct DesktopStreamFeedPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var artwork: CoverArtwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var isSidebarHidden: Bool = true
    var isWindowFullScreen: Bool = false

    @State private var isModePopoverPresented = false
    @State private var isOverLyricsArea = false
    @State private var isCoverHovered = false
    @State private var slideDirection: CGFloat = 1
    @State private var scrollMonitor: Any?
    @State private var lastWheelStepAt: Date = .distantPast
    @State private var wheelAccumulator: CGFloat = 0

    private var activeTrack: (any Playable)? {
        player.current ?? catalog.streamTracks.first
    }

    private var activeMode: QishuiSceneModeItem? {
        catalog.sceneModes.first { $0.id == catalog.activeSceneModeID }
    }

    private var activeCommentCount: Int {
        guard let id = activeTrack?.uniqueId else { return 0 }
        return catalog.commentCountCache[id] ?? 0
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Centered `PlayerBox` stage
                centeredPlayerStage(viewport: proxy.size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Top-left sidebar toggle + quiet mode pill (aligned beside macOS traffic lights when full-window)
                topLeadingModeTrigger
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.leading, isSidebarHidden ? (isWindowFullScreen ? 22 : 86) : 28)
                    .padding(.top, isSidebarHidden ? (isWindowFullScreen ? 14 : 10) : 12)
                    .animation(reduceMotion ? nil : DesktopPlayerMotion.streamSidebarTransition,
                               value: isSidebarHidden)

                // Right-edge vertical `MusicPickbar`
                verticalPickbar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 20)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .environment(\.colorScheme, .dark)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .navigationTitle("")
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.downArrow) {
            stepStream(forward: true)
            return .handled
        }
        .onKeyPress(.upArrow) {
            stepStream(forward: false)
            return .handled
        }
        .task {
            await catalog.ensureStreamReady(player: player, library: library, autoStartIfIdle: true)
            if let id = activeTrack?.uniqueId {
                await catalog.prefetchCommentCount(for: id)
            }
        }
        .task(id: player.current?.uniqueId) {
            guard let track = player.current else { return }
            await artwork.load(track: track, side: 440)
            await catalog.prefetchCommentCount(for: track.uniqueId)
            await prefetchMoreStreamIfNeeded(currentID: track.uniqueId)
        }
        .onAppear {
            installTrackpadWheelMonitor()
        }
        .onDisappear {
            removeTrackpadWheelMonitor()
        }
    }

    // MARK: - Top-Left Sidebar Toggle & Quiet Mode Selector

    private var topLeadingModeTrigger: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : DesktopPlayerMotion.streamSidebarTransition) {
                    model.ui.toggleStreamSidebar()
                }
            } label: {
                Image(systemName: "sidebar.leading")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.10), in: .circle)
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                    }
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("s", modifiers: [.command, .control])
            .help(isSidebarHidden ? "展开导航栏（Esc / ⌃⌘S）" : "收起导航栏进入沉浸漫游（⌃⌘S）")

            Button {
                isModePopoverPresented.toggle()
            } label: {
                HStack(spacing: 6) {
                    if let iconURL = activeMode?.iconURL {
                        AsyncImage(url: iconURL) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit()
                            } else {
                                Image(systemName: "waveform")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                    }

                    Text(activeMode?.title ?? "个性推荐")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.52))
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(.white.opacity(0.10), in: .capsule)
                .overlay {
                    Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isModePopoverPresented, arrowEdge: .bottom) {
                streamModePopover
            }

            if player.isChorusPreviewMode {
                Button {
                    player.isChorusPreviewMode = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.horizontal.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text("副歌巡航中")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(MusicTint.accent.opacity(0.85), in: .capsule)
                }
                .buttonStyle(.plain)
                .help("点击关闭副歌巡航")
            }
        }
    }

    private var streamModePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("切换漫游模式")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Toggle("副歌巡航", isOn: $player.isChorusPreviewMode)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
            }

            Divider()

            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    modeGridCell(
                        title: "个性推荐",
                        iconURL: nil,
                        isSelected: catalog.activeSceneModeID == nil
                    ) {
                        isModePopoverPresented = false
                        Task { await catalog.clearActiveSceneMode(player: player, library: library) }
                    }

                    ForEach(catalog.sceneModes) { mode in
                        modeGridCell(
                            title: mode.title,
                            iconURL: mode.iconURL,
                            isSelected: catalog.activeSceneModeID == mode.id
                        ) {
                            isModePopoverPresented = false
                            Task { await catalog.playSceneMode(mode, player: player, library: library) }
                        }
                    }
                }
            }
            .frame(maxHeight: 280)
        }
        .padding(14)
        .frame(width: 308)
    }

    private func modeGridCell(
        title: String,
        iconURL: URL?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let iconURL {
                    AsyncImage(url: iconURL) { phase in
                        if let img = phase.image {
                            img.resizable().scaledToFit()
                        } else {
                            Image(systemName: "music.note")
                                .font(.system(size: 11))
                        }
                    }
                    .frame(width: 18, height: 18)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : MusicTint.accent)
                        .frame(width: 18, height: 18)
                }

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                isSelected ? MusicTint.accent : Color.primary.opacity(0.06),
                in: .rect(cornerRadius: 8, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Centered `PlayerBox` Stage (`Cover + TrackRow` | `Lyrics`)

    private func centeredPlayerStage(viewport: CGSize) -> some View {
        let usableWidth = max(viewport.width - 148, 480)
        let gap = min(max(usableWidth * 0.065, 36), 64)
        let coverSide = min(
            max(usableWidth * 0.36, 248),
            min(max(viewport.height - 140, 220), 348)
        )
        let lyricsWidth = min(max(usableWidth - coverSide - gap, 280), 460)
        let lyricsHeight = min(max(viewport.height * 0.78, 280), 490)

        return HStack(alignment: .center, spacing: gap) {
            leftCoverAndInfoColumn(side: coverSide)
                .frame(width: coverSide)
                .id(activeTrack?.uniqueId ?? "empty")
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .offset(y: slideDirection * 44).combined(with: .opacity),
                            removal: .offset(y: -slideDirection * 44).combined(with: .opacity)
                        )
                )

            DesktopLyricsPane(
                isActive: true,
                isPresented: true,
                keepsPlaybackFocusSynchronized: false,
                compact: false,
                allowsLyricBlur: true
            )
            .frame(width: lyricsWidth, height: lyricsHeight)
            .onHover { isOverLyricsArea = $0 }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.06), value: activeTrack?.uniqueId)
        .padding(.leading, 44)
        .padding(.trailing, 72)
    }

    private func leftCoverAndInfoColumn(side: CGFloat) -> some View {
        let track = activeTrack
        let showsVideo = player.activeVideoPlayer != nil && player.prefersVideoDisplay
        let isLiked = track.map { library.isFavorite($0.uniqueId) } == true

        return VStack(alignment: .leading, spacing: 22) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if showsVideo, let avPlayer = player.activeVideoPlayer {
                        DesktopInlineVideoSurface(avPlayer: avPlayer)
                            .clipShape(.rect(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                            }
                            .onTapGesture { player.toggle() }
                    } else if let track {
                        DesktopArtworkView(track: track, side: 400, cornerRadius: 12)
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(.white.opacity(0.10), lineWidth: 0.5)
                            }
                            .onTapGesture { player.toggle() }
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                    }
                }
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.32), radius: 28, y: 16)

                if !player.isPlaying, track != nil {
                    Image(systemName: "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                        .background(.black.opacity(0.45), in: .circle)
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
                        }
                        .frame(width: side, height: side)
                        .allowsHitTesting(false)
                }

                if player.activeVideoPlayer != nil, isCoverHovered {
                    Button {
                        player.prefersVideoDisplay.toggle()
                    } label: {
                        Text(player.prefersVideoDisplay ? "封面" : "视频")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.52), in: .capsule)
                            .overlay {
                                Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                            }
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    isCoverHovered = hovering
                }
            }

            // Authentic Qishui `PlayerBoxAudioFrame` bottom row: Title/Artist on left, clean icons on right
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(track?.displayTitle ?? "正在加载漫游推荐…")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        if track?.isVIPTrack == true {
                            QishuiTrackVIPBadge()
                        }
                    }

                    if let qTrack = track as? QishuiTrack,
                       let firstArtist = qTrack.artists?.first,
                       !firstArtist.id.isEmpty {
                        Button {
                            model.ui.navigate(to: .artist(firstArtist))
                        } label: {
                            Text(track?.displayPerformer ?? "")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .help("查看歌手详情")
                    } else {
                        Text(track?.displayPerformer ?? "")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let track {
                    HStack(spacing: 12) {
                        // 1. Heart
                        Button {
                            library.toggleFavorite(track)
                        } label: {
                            Image(systemName: isLiked ? "heart.fill" : "heart")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isLiked ? MusicTint.accent : .white.opacity(0.82))
                                .frame(width: 30, height: 30)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .help(isLiked ? "取消喜欢" : "喜欢")

                        // 2. Comment with superscript count (opens native side inspector!)
                        Button {
                            model.ui.toggleInspector(.comments)
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "bubble.left")
                                    .font(.system(size: 17.5, weight: .semibold))
                                    .foregroundStyle(
                                        model.ui.inspector == .comments ? MusicTint.accent : .white.opacity(0.82)
                                    )
                                    .frame(width: 30, height: 30)

                                if activeCommentCount > 0 {
                                    Text(Self.abbreviate(activeCommentCount))
                                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.86))
                                        .offset(x: 6, y: 1)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help("歌曲评论")

                        // 3. Clean More Menu (Cloud Playlist / Similar Radio / Chorus / Dislike)
                        Menu {
                            Button("开启相似歌曲漫游", systemImage: "sparkles") {
                                Task {
                                    await catalog.startRelatedRadio(seedTrack: track, player: player, library: library)
                                }
                            }
                            Button("不喜欢此内容", systemImage: "hand.thumbsdown") {
                                slideDirection = 1
                                Task { await catalog.dislike(track, player: player) }
                            }
                            Divider()
                            DesktopPlaylistMenuItems(track: track)
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.78))
                                .frame(width: 28, height: 28)
                                .contentShape(.circle)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .tint(.white)
                    }
                }
            }
        }
    }

    // MARK: - Right-Edge Vertical `MusicPickbar`

    private var verticalPickbar: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                Button {
                    stepStream(forward: false)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(player.hasPrevious ? .white.opacity(0.86) : .white.opacity(0.28))
                        .frame(width: 34, height: 36)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!player.hasPrevious)
                .help("上一首（↑）")

                Rectangle()
                    .fill(.white.opacity(0.12))
                    .frame(width: 16, height: 0.5)

                Button {
                    stepStream(forward: true)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(width: 34, height: 36)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("下一首（↓）")
            }
            .background(.white.opacity(0.09), in: .capsule)
            .overlay {
                Capsule().strokeBorder(.white.opacity(0.11), lineWidth: 0.5)
            }

            if let track = activeTrack {
                Button {
                    slideDirection = 1
                    Task { await catalog.dislike(track, player: player) }
                } label: {
                    Image(systemName: "hand.thumbsdown")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(width: 34, height: 34)
                        .background(.white.opacity(0.08), in: .circle)
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.10), lineWidth: 0.5)
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help("不喜欢并切至下一首")
            }
        }
    }

    // MARK: - Stream Paging & Trackpad Vertical Swipe

    private func stepStream(forward: Bool) {
        slideDirection = forward ? 1 : -1
        let items = catalog.streamTracks
        if player.queue.isEmpty, let first = items.first {
            player.play(first, in: items)
            return
        }
        if forward {
            player.next()
            if let id = player.current?.uniqueId {
                Task { await prefetchMoreStreamIfNeeded(currentID: id) }
            }
        } else {
            player.previous()
        }
    }

    private func prefetchMoreStreamIfNeeded(currentID: String) async {
        let list = catalog.streamTracks
        guard !list.isEmpty else { return }
        if let idx = list.firstIndex(where: { $0.id == currentID }),
           list.count - 1 - idx <= 3 {
            _ = await catalog.loadMoreStreamTracks(library: library, player: player)
        }
    }

    private func installTrackpadWheelMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard !isOverLyricsArea, !isModePopoverPresented, model.ui.inspector == nil else {
                return event
            }
            if event.phase == .began {
                wheelAccumulator = 0
            }
            guard event.momentumPhase == [] else { return event }
            wheelAccumulator += event.scrollingDeltaY

            let now = Date()
            guard now.timeIntervalSince(lastWheelStepAt) > 0.42 else { return event }

            let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 48 : 3
            if wheelAccumulator <= -threshold {
                lastWheelStepAt = now
                wheelAccumulator = 0
                stepStream(forward: true)
            } else if wheelAccumulator >= threshold {
                lastWheelStepAt = now
                wheelAccumulator = 0
                stepStream(forward: false)
            }
            return event
        }
    }

    private func removeTrackpadWheelMonitor() {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
    }

    private static func abbreviate(_ count: Int) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000.0)
        }
        if count >= 10_000 {
            return String(format: "%.0fw+", floor(Double(count) / 10_000.0))
        }
        return "\(count)"
    }
}

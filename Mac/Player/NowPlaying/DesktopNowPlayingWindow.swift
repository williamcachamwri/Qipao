import AppKit
import SwiftUI
import TelegramDesignSystem

struct DesktopNowPlayingWindow: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isActive: Bool
    let isRenderingActive: Bool

    @State private var page: DesktopInspector = .lyrics
    @State private var isOverLeftPlayerColumn = false
    @State private var isSwitcherHovered = false
    @State private var scrollMonitor: Any?
    @State private var lastWheelStepAt: Date = .distantPast
    @State private var wheelAccumulator: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let layout = DesktopNowPlayingLayout(viewport: proxy.size)

            content(in: proxy, layout: layout)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(
            minWidth: DesktopMainWindowMetrics.minimumContentWidth,
            minHeight: DesktopMainWindowMetrics.minimumContentHeight
        )
        .environment(\.colorScheme, .dark)
        .focusable(isActive && page == .lyrics)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) {
            guard isActive, page == .lyrics else { return .ignored }
            stepStream(forward: true)
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard isActive, page == .lyrics else { return .ignored }
            stepStream(forward: false)
            return .handled
        }
        .task(id: player.current?.uniqueId) {
            guard let track = player.current else { return }
            await CoverArtwork.shared.load(track: track, side: MusicArtworkMetrics.heroSide)
            await catalog.prefetchCommentCount(for: track.uniqueId, mediaType: track.qipaoMediaType)
            await prefetchMoreStreamIfNeeded(currentID: track.uniqueId)
        }
        .onAppear {
            installTrackpadWheelMonitor()
        }
        .onDisappear {
            removeTrackpadWheelMonitor()
        }
    }

    private var isVideoMediaActive: Bool {
        (player.activeVideoPlayer != nil || player.current?.isVideoMedia == true) && player.prefersVideoDisplay
    }

    private var isCenteredVideoCinema: Bool {
        isVideoMediaActive && page == .lyrics
    }

    private func content(in proxy: GeometryProxy, layout: DesktopNowPlayingLayout) -> some View {
        let panelWidth = max(proxy.size.width - layout.panelLeading - layout.trailing, 1)
        let isVisibleOnScreen = isActive && !model.ui.isMainWindowOccluded

        return ZStack(alignment: .topLeading) {
            if isCenteredVideoCinema {
                DesktopNowPlayingVideoCinemaView(
                    viewport: proxy.size,
                    layout: layout,
                    tint: .white,
                    isActive: isVisibleOnScreen,
                    activePage: $page
                )
                .frame(width: proxy.size.width, height: layout.contentHeight)
                .offset(x: 0, y: layout.chromeHeight)
                .onHover { isOverLeftPlayerColumn = $0 }
                .transition(.opacity)
            } else {
                DesktopNowPlayingColumn(
                    layout: layout,
                    tint: .white,
                    isActive: isVisibleOnScreen,
                    activePage: $page
                )
                .frame(width: layout.playerWidth, height: layout.contentHeight, alignment: .top)
                .onHover { isOverLeftPlayerColumn = $0 }
                .offset(x: layout.leading, y: layout.chromeHeight)

                panel(width: panelWidth, layout: layout)
                    .frame(width: panelWidth, height: layout.contentHeight, alignment: .top)
                    .offset(x: layout.panelLeading, y: layout.chromeHeight)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: page)
            }

            if player.isDanmakuEnabled, isVisibleOnScreen {
                DesktopAtmosphereDanmakuOverlay(viewportWidth: proxy.size.width)
                    .offset(x: 0, y: layout.chromeHeight + 2)
                    .zIndex(5)
                    .transition(.opacity)
            }

            pageSwitcher
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.06), value: isCenteredVideoCinema)
    }

    private func panel(width: CGFloat, layout: DesktopNowPlayingLayout) -> some View {
        Group {
            switch page {
            case .lyrics:
                DesktopLyricsPane(
                    isActive: isRenderingActive,
                    isPresented: isActive,
                    keepsPlaybackFocusSynchronized: true,
                    compact: false,
                    focusLift: layout.lyricsFocusLift
                )
            case .comments:
                DesktopCommentsPane(presentation: .nowPlaying)
            case .queue:
                DesktopQueuePane(presentation: .nowPlaying)
            }
        }
        .padding(.top, DesktopNowPlayingLayout.lyricsTopPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private var pageSwitcher: some View {
        ZStack {
            switcherSurface
                .frame(width: 108, height: 36)

            HStack(spacing: -18) {
                switchButton(.lyrics, systemImage: isVideoMediaActive ? "play.rectangle" : "text.quote")
                switchButton(.comments, systemImage: "bubble.left.and.bubble.right")
                switchButton(.queue, systemImage: "list.bullet")
            }
        }
        .frame(width: 128, height: 56)
        .onHover { isSwitcherHovered = $0 }
    }

    @ViewBuilder private var switcherSurface: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(isSwitcherHovered ? .clear.interactive() : .clear, in: .capsule)
        } else {
            fallbackSwitcherSurface
        }
        #else
        fallbackSwitcherSurface
        #endif
    }

    private var fallbackSwitcherSurface: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay {
                Capsule().stroke(.white.opacity(0.32), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
    }

    private func switchButton(_ destination: DesktopInspector, systemImage: String) -> some View {
        Button {
            page = destination
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 14.5, weight: .semibold))
                .frame(width: 52, height: 56)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(page == destination ? MusicTint.accent : Color.white)
        .help(LocalizedStringKey(destination.title))
    }

    // MARK: - Stream Swipe & Infinite Prefetch

    private func stepStream(forward: Bool) {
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
            guard isActive, isOverLeftPlayerColumn else { return event }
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
}

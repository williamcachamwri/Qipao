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
    @State private var keyMonitor: Any?
    @State private var lastWheelStepAt: Date = .distantPast
    @State private var wheelAccumulator: CGFloat = 0
    @Namespace private var switcherNamespace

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
        .task(id: player.current?.uniqueId) {
            guard let track = player.current else { return }
            await CoverArtwork.shared.load(track: track, side: MusicArtworkMetrics.heroSide)
            await catalog.prefetchCommentCount(for: track.uniqueId, mediaType: track.qipaoMediaType)
            await prefetchMoreStreamIfNeeded(currentID: track.uniqueId)
        }
        .onChange(of: player.current?.uniqueId) { _, _ in
            guard let current = player.current else { return }
            if current.isVideoMedia, page != .lyrics {
                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) {
                    page = .lyrics
                }
            }
        }
        .onAppear {
            if isActive {
                installEventMonitors()
            }
        }
        .onChange(of: isActive) { _, active in
            if active {
                installEventMonitors()
            } else {
                removeEventMonitors()
            }
        }
        .onDisappear {
            removeEventMonitors()
        }
    }

    private var isVideoMediaActive: Bool {
        player.current?.isVideoMedia == true || player.activeVideoPlayer != nil
    }

    private var isCenteredVideoCinema: Bool {
        isVideoMediaActive && page == .lyrics
    }

    private func content(in proxy: GeometryProxy, layout: DesktopNowPlayingLayout) -> some View {
        let panelWidth = max(proxy.size.width - layout.panelLeading - layout.trailing, 1)
        let isVisibleOnScreen = isActive && !model.ui.isMainWindowOccluded
        let stageTransition: AnyTransition = reduceMotion
            ? .opacity
            : .opacity.combined(with: .scale(scale: 0.982, anchor: .center))

        return ZStack(alignment: .topLeading) {
            if isCenteredVideoCinema {
                DesktopNowPlayingVideoCinemaView(
                    viewport: proxy.size,
                    layout: layout,
                    tint: .white,
                    isActive: isVisibleOnScreen,
                    activePage: $page
                )
                .id("videoCinemaStage")
                .frame(width: proxy.size.width, height: layout.contentHeight)
                .offset(x: 0, y: layout.chromeHeight)
                .onHover { isOverLeftPlayerColumn = $0 }
                .transition(stageTransition)
            } else {
                ZStack(alignment: .topLeading) {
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
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84),
                            value: page
                        )
                }
                .id("trackNowPlayingStage")
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .transition(stageTransition)
            }

            if player.isDanmakuEnabled, isVisibleOnScreen {
                DesktopAtmosphereDanmakuOverlay(viewportWidth: proxy.size.width)
                    .offset(x: 0, y: layout.chromeHeight + 2)
                    .zIndex(5)
                    .transition(.opacity)
            }

            pageSwitcher
                .padding(.trailing, 20)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .spring(response: 0.40, dampingFraction: 0.84), value: isCenteredVideoCinema)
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
                    allowsLyricBlur: true,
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
        PlayerLiquidGlassGroup(spacing: 4) {
            HStack(spacing: 4) {
                switchButton(.lyrics, systemImage: isVideoMediaActive ? "play.rectangle" : "quote.bubble")
                switchButton(.comments, systemImage: "bubble.left.and.bubble.right")
                switchButton(.queue, systemImage: "list.bullet")
            }
            .padding(4)
            .modifier(DesktopNowPlayingGlassCapsule())
        }
        .onHover { isSwitcherHovered = $0 }
    }

    private func switchButton(_ destination: DesktopInspector, systemImage: String) -> some View {
        let isSelected = (page == destination)
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                page = destination
            }
        } label: {
            ZStack {
                if isSelected {
                    Capsule()
                        .fill(Color.white.opacity(0.92))
                        .matchedGeometryEffect(id: "nowPlayingSwitcherPill", in: switcherNamespace)
                }

                Image(systemName: systemImage)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isSelected ? Color(rgb: 0x0D0E11) : Color.white.opacity(0.78))
            }
            .frame(width: 36, height: 30)
            .contentShape(.capsule)
        }
        .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 34, overDarkBackdrop: true))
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

    private func installEventMonitors() {
        if scrollMonitor == nil {
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                guard model.ui.isNowPlayingPresented,
                      isActive,
                      page == .lyrics,
                      isOverLeftPlayerColumn,
                      RunLoop.current.currentMode != .eventTracking,
                      let eventWin = event.window else {
                    return event
                }
                let winClass = NSStringFromClass(type(of: eventWin))
                if winClass.localizedCaseInsensitiveContains("Popover")
                    || winClass.localizedCaseInsensitiveContains("Menu")
                    || eventWin.parent != nil
                    || eventWin.attachedSheet != nil {
                    return event
                }
                if (eventWin.childWindows ?? []).contains(where: {
                    $0.isVisible && NSStringFromClass(type(of: $0)).localizedCaseInsensitiveContains("Popover")
                }) {
                    return event
                }
                if !isCenteredVideoCinema && event.locationInWindow.x > 490 {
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
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard model.ui.isNowPlayingPresented,
                      isActive,
                      page == .lyrics,
                      let keyWin = NSApp.keyWindow,
                      keyWin.attachedSheet == nil,
                      !(keyWin.firstResponder is NSTextView) else {
                    return event
                }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    .subtracting([.numericPad, .function])
                guard mods.isEmpty else { return event }
                switch event.keyCode {
                case 125: // downArrow
                    stepStream(forward: true)
                    return nil
                case 126: // upArrow
                    stepStream(forward: false)
                    return nil
                default:
                    return event
                }
            }
        }
    }

    private func removeEventMonitors() {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

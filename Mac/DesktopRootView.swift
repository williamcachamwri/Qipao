import AppKit
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

struct DesktopRootView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isWindowFullScreen = false
    @State private var isNowPlayingLayerMounted = false
    @State private var isNowPlayingRenderingActive = false

    var body: some View {
        @Bindable var ui = model.ui

        content
            .containerBackground(
                session.isAuthorized ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor)) : AnyShapeStyle(.thickMaterial),
                for: .window
            )
            .tint(MusicTint.accent)
            .desktopLaunchExperience()
            .sheet(item: $ui.sheet) { sheet in
                switch sheet {
                case .account:
                    DesktopAccountSheet()
                        .environment(model)
                case .settings:
                    DesktopSettingsView()
                        .environment(model)
                }
            }
            .sheet(item: $ui.playlistTarget) { target in
                DesktopNewPlaylistSheet(track: target.track)
                    .environment(model)
            }
            .task {
                session.start()
                await model.bootstrap()
            }
            .onChange(of: session.isAuthorized, initial: true) { _, authorized in
                if authorized { model.sessionDidBecomeAuthorized() }
            }
            .onAppear { model.installTeardown() }
    }

    @ViewBuilder private var content: some View {
        if !session.hasAnswered {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if session.isAuthorized {
            shell
                .frame(
                    minWidth: DesktopMainWindowMetrics.minimumContentWidth,
                    minHeight: DesktopMainWindowMetrics.minimumContentHeight
                )
        } else {
            DesktopLoginView(session: session)
        }
    }

    private var shell: some View {
        @Bindable var ui = model.ui

        return ZStack {
            DesktopSidebar()

            DesktopTabBottomPlayer()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .zIndex(0.5)

            GeometryReader { proxy in
                if ui.isNowPlayingPresented || isNowPlayingLayerMounted {
                    nowPlayingLayer(
                        isPresented: ui.isNowPlayingPresented,
                        isRenderingActive: isNowPlayingRenderingActive
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .offset(y: ui.isNowPlayingPresented ? 0 : proxy.size.height)
                    .allowsHitTesting(ui.isNowPlayingPresented)
                    .accessibilityHidden(!ui.isNowPlayingPresented)
                    .transition(.move(edge: .bottom))
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .zIndex(1)
            .animation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation,
                       value: ui.isNowPlayingPresented)
        }
        .toolbar(removing: .sidebarToggle)
        .toolbarVisibility(
            ui.isNowPlayingPresented && isWindowFullScreen ? .hidden : .automatic,
            for: .windowToolbar
        )
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background {
            ZStack {
                DesktopMainWindowConfiguration(
                    isPlayerSidePanelPresented: ui.inspector != nil,
                    isPlayerPresented: ui.isNowPlayingPresented,
                    isFullScreen: $isWindowFullScreen
                )

                DesktopNowPlayingLeadingAccessoryInstaller(
                    isPresented: ui.isNowPlayingPresented && !isWindowFullScreen,
                    close: { model.ui.isNowPlayingPresented = false }
                )

                DesktopNowPlayingTrailingAccessoryInstaller(
                    isPresented: ui.isNowPlayingPresented && !isWindowFullScreen,
                    player: player
                )
            }
            .allowsHitTesting(false)
        }
        .onExitCommand {
            if ui.isNowPlayingPresented { ui.isNowPlayingPresented = false }
        }
        .task(id: ui.isNowPlayingPresented) {
            await updateNowPlayingLifecycle(isPresented: ui.isNowPlayingPresented)
        }
    }

    private func nowPlayingLayer(isPresented: Bool, isRenderingActive: Bool) -> some View {
        @Bindable var ui = model.ui

        return ZStack(alignment: .top) {
            DesktopNowPlayingBackdrop(track: player.current, isActive: isRenderingActive)
                .ignoresSafeArea()

            DesktopNowPlayingWindow(isActive: isPresented, isRenderingActive: isRenderingActive)

            if isWindowFullScreen {
                HStack {
                    DesktopNowPlayingWindowControls(
                        close: { ui.isNowPlayingPresented = false },
                        openMiniPlayer: nil
                    )

                    Spacer()

                    DesktopNowPlayingVolumeControl()
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func updateNowPlayingLifecycle(isPresented: Bool) async {
        if isPresented {
            commitNowPlayingLayerMounted(true)
            guard await waitForNowPlayingTransition() else { return }
            guard model.ui.isNowPlayingPresented else { return }
            commitNowPlayingRenderingActivity(true)
            return
        }

        commitNowPlayingRenderingActivity(false)
        guard isNowPlayingLayerMounted else { return }
        guard await waitForNowPlayingTransition() else { return }
        guard !model.ui.isNowPlayingPresented else { return }
        commitNowPlayingLayerMounted(false)
    }

    private func waitForNowPlayingTransition() async -> Bool {
        if reduceMotion {
            await Task.yield()
        } else {
            do {
                try await Task.sleep(for: DesktopPlayerMotion.nowPlayingContentDelay)
            } catch {
                return false
            }
        }
        return !Task.isCancelled
    }

    private func commitNowPlayingLayerMounted(_ isMounted: Bool) {
        guard isNowPlayingLayerMounted != isMounted else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isNowPlayingLayerMounted = isMounted
        }
    }

    private func commitNowPlayingRenderingActivity(_ isActive: Bool) {
        guard isNowPlayingRenderingActive != isActive else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isNowPlayingRenderingActive = isActive
        }
    }
}

struct DesktopTabPage: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let section: DesktopSection

    var body: some View {
        @Bindable var ui = model.ui
        let isInspectorPresented = ui.inspector != nil

        let pageContent = NavigationStack(path: $ui.path) {
            DesktopSectionContentView(section: section)
                .navigationDestination(for: DesktopRoute.self) { route in
                    DesktopRouteView(route: route)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(removing: .sidebarToggle)
        .navigationTitle(Text(localized(section.title)))

        ZStack(alignment: .trailing) {
            pageContent
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .global).minX
                } action: { edge in
                    if section == ui.selection { ui.setTabLeadingInset(max(edge, 0)) }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    DesktopTabBottomPlayerInset()
                }
                .padding(.trailing, isInspectorPresented ? DesktopMainWindowMetrics.playerSidePanelWidth : 0)
                .animation(reduceMotion ? nil : DesktopMainWindowMetrics.presentationAnimation,
                           value: isInspectorPresented)

            DesktopPlayerSidePanel(
                selection: ui.retainedInspector,
                isPresented: isInspectorPresented
            )
            .frame(width: DesktopMainWindowMetrics.playerSidePanelWidth)
            .offset(x: isInspectorPresented ? 0 : DesktopMainWindowMetrics.playerSidePanelWidth)
            .opacity(isInspectorPresented ? 1 : 0)
            .allowsHitTesting(isInspectorPresented)
            .accessibilityHidden(!isInspectorPresented)
            .zIndex(2)
            .animation(reduceMotion ? nil : DesktopMainWindowMetrics.presentationAnimation,
                       value: isInspectorPresented)
        }
    }
}

struct DesktopSectionContentView: View {
    @Environment(DesktopAppModel.self) private var model
    let section: DesktopSection

    var body: some View {
        switch section {
        case .search:
            DesktopSearchPane()
        case .home:
            DesktopHomePane()
        case .discover:
            DesktopDiscoverPane()
        case .liked:
            DesktopTrackPane(
                title: localized("Yêu thích"),
                tracks: DesktopPanes.favorites(model),
                emptyPrompt: "Chưa có bài hát yêu thích"
            )
        case .playlists:
            DesktopPlaylistsPane()
        case .localMusic:
            DesktopLocalMusicPane()
        case .downloaded:
            DesktopTrackPane(
                title: localized("Đã tải"),
                tracks: DesktopPanes.downloaded(model)
            )
        case .recent:
            DesktopTrackPane(
                title: localized("Gần đây"),
                tracks: DesktopPanes.recent(model)
            )
        }
    }
}

struct DesktopLocalMusicPane: View {
    @EnvironmentObject private var library: Library
    @State private var picking = false

    var body: some View {
        DesktopTrackPane(
            title: localized("Nhạc trên máy"),
            tracks: library.storedTracks.filter(\.isLocal),
            emptyPrompt: "Chưa thêm nhạc từ máy Mac",
            onUpload: { picking = true }
        )
        .fileImporter(
            isPresented: $picking,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: true
        ) { result in
            guard case let .success(urls) = result, !urls.isEmpty else { return }
            let lib = library
            Task { await lib.importAudioFiles(urls: urls) }
        }
    }
}

struct DesktopRouteView: View {
    let route: DesktopRoute

    var body: some View {
        switch route {
        case let .cloudPlaylist(playlist):
            DesktopCloudPlaylistDetail(playlist: playlist)
        case let .localPlaylist(id):
            DesktopPlaylistDetail(id: id)
        case let .album(album):
            DesktopAlbumDetail(album: album)
        case let .artist(artist):
            DesktopArtistDetail(artist: artist)
        case let .chart(_, title, subtitle, tracks):
            DesktopTrackPane(title: title, subtitle: subtitle, tracks: tracks)
        }
    }
}

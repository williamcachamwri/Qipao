import AppKit
import QishuiCore
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

struct DesktopRootView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isWindowFullScreen = false
    @State private var isNowPlayingLayerVisible = false
    @State private var isNowPlayingRenderingActive = false
    @State private var isModePopoverPresented = false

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
                .allowsHitTesting(!ui.isNowPlayingPresented)
                .accessibilityHidden(ui.isNowPlayingPresented)

            if let toast = model.catalog.modeToastMessage {
                Text(toast)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: .capsule)
                    .overlay {
                        Capsule().strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1.8)
            }

            DesktopTabBottomPlayer()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .zIndex(0.5)

            // Unified Native Now Playing & Streaming Feed Stage (`漫游`).
            // Pre-mounted at full window bounds with pure GPU composite slide/scale/opacity (0 layout thrash!).
            GeometryReader { proxy in
                nowPlayingLayer(
                    isPresented: ui.isNowPlayingPresented,
                    isRenderingActive: isNowPlayingRenderingActive
                )
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(ui.isNowPlayingPresented ? 1.0 : 0.97, anchor: .bottom)
                .offset(y: ui.isNowPlayingPresented ? 0 : proxy.size.height)
                .opacity(ui.isNowPlayingPresented || isNowPlayingLayerVisible ? 1 : 0)
                .allowsHitTesting(ui.isNowPlayingPresented)
                .accessibilityHidden(!ui.isNowPlayingPresented)
            }
            .ignoresSafeArea()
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
                    catalog: catalog,
                    player: player,
                    library: library,
                    close: {
                        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                            model.ui.isNowPlayingPresented = false
                        }
                    }
                )

                DesktopNowPlayingTrailingAccessoryInstaller(
                    isPresented: ui.isNowPlayingPresented && !isWindowFullScreen,
                    player: player
                )
            }
            .allowsHitTesting(false)
        }
        .onExitCommand {
            if ui.isNowPlayingPresented {
                withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                    ui.isNowPlayingPresented = false
                }
            } else if ui.inspector != nil {
                ui.inspector = nil
            }
        }
        .task(id: ui.isNowPlayingPresented) {
            await updateNowPlayingLifecycle(isPresented: ui.isNowPlayingPresented)
        }
    }

    private func nowPlayingLayer(isPresented: Bool, isRenderingActive: Bool) -> some View {
        @Bindable var ui = model.ui
        let activeMode = catalog.sceneModes.first { $0.id == catalog.activeSceneModeID }

        return ZStack(alignment: .top) {
            DesktopNowPlayingBackdrop(track: player.current, isActive: isRenderingActive)
                .ignoresSafeArea()

            DesktopNowPlayingWindow(isActive: isPresented, isRenderingActive: isRenderingActive)

            if isWindowFullScreen {
                HStack(spacing: 10) {
                    DesktopNowPlayingWindowControls(
                        close: {
                            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                ui.isNowPlayingPresented = false
                            }
                        },
                        openMiniPlayer: nil
                    )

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
                                            .font(.system(size: 11.5, weight: .semibold))
                                    }
                                }
                                .frame(width: 14, height: 14)
                            } else {
                                Image(systemName: "waveform")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }

                            Text(activeMode?.title ?? "个性推荐")
                                .font(.system(size: 12.5, weight: .semibold))

                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .opacity(0.66)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .contentShape(.capsule)
                        .modifier(DesktopNowPlayingGlassCapsule())
                    }
                    .buttonStyle(.plain)
                    .help("切换漫游听歌模式")
                    .popover(isPresented: $isModePopoverPresented, arrowEdge: .bottom) {
                        DesktopNowPlayingModePopoverView(
                            catalog: catalog,
                            player: player,
                            library: library,
                            dismissPopover: { isModePopoverPresented = false }
                        )
                    }

                    Button {
                        Task { await catalog.refreshStreamFeed(player: player, library: library) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(catalog.isLoadingStream ? 360 : 0))
                            .animation(
                                catalog.isLoadingStream
                                    ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                    : .default,
                                value: catalog.isLoadingStream
                            )
                            .frame(width: 36, height: 36)
                            .contentShape(.circle)
                            .modifier(DesktopNowPlayingGlassCapsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(catalog.isLoadingStream)
                    .help("刷新漫游推荐歌曲")

                    Spacer()

                    DesktopNowPlayingVolumeControl()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func updateNowPlayingLifecycle(isPresented: Bool) async {
        if isPresented {
            commitNowPlayingLayerVisible(true)
            guard await waitForNowPlayingTransition() else { return }
            guard model.ui.isNowPlayingPresented else { return }
            commitNowPlayingRenderingActivity(true)
            return
        }

        commitNowPlayingRenderingActivity(false)
        guard isNowPlayingLayerVisible else { return }
        guard await waitForNowPlayingTransition() else { return }
        guard !model.ui.isNowPlayingPresented else { return }
        commitNowPlayingLayerVisible(false)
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

    private func commitNowPlayingLayerVisible(_ isVisible: Bool) {
        guard isNowPlayingLayerVisible != isVisible else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isNowPlayingLayerVisible = isVisible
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

        let pageContent = Group {
            if ui.isProfilePresented {
                NavigationStack(path: $ui.profilePath) {
                    DesktopProfilePane()
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .transition(.opacity)
            } else {
                NavigationStack(path: $ui.path) {
                    DesktopSectionContentView(section: section)
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(removing: .sidebarToggle)
        .navigationTitle(Text(ui.isProfilePresented ? "个人主页" : section.title))
        .animation(reduceMotion ? nil : .smooth(duration: 0.20), value: ui.isProfilePresented)

        ZStack(alignment: .trailing) {
            pageContent
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .global).minX
                } action: { edge in
                    if section == ui.selection, edge > 40 {
                        ui.setTabLeadingInset(edge)
                    }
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
        case .home, .stream:
            DesktopHomePane()
        case .discover:
            DesktopDiscoverPane()
        case .liked:
            DesktopTrackPane(
                title: "我喜欢的音乐",
                tracks: DesktopPanes.favorites(model),
                emptyPrompt: "暂无喜欢的音乐"
            )
        case .playlists:
            DesktopPlaylistsPane()
        case .downloaded:
            DesktopTrackPane(
                title: "下载管理",
                tracks: DesktopPanes.downloaded(model),
                emptyPrompt: "暂无已下载歌曲"
            )
        case .recent:
            DesktopTrackPane(
                title: "历史播放",
                tracks: DesktopPanes.recent(model),
                emptyPrompt: "暂无最近播放记录"
            )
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

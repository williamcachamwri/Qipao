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
            DesktopMainWindowConfiguration(
                isPlayerSidePanelPresented: ui.inspector != nil,
                isPlayerPresented: ui.isNowPlayingPresented,
                isFullScreen: $isWindowFullScreen
            )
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
                    nowPlayingModePopover
                }

                Spacer()

                DesktopNowPlayingVolumeControl()
            }
            .padding(.leading, isWindowFullScreen ? 14 : 84)
            .padding(.trailing, 16)
            .padding(.top, isWindowFullScreen ? 10 : 7)
        }
        .environment(\.colorScheme, .dark)
    }

    private var nowPlayingModePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("切换漫游模式")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Toggle("副歌巡航", isOn: Binding(
                    get: { player.isChorusPreviewMode },
                    set: { player.isChorusPreviewMode = $0 }
                ))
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
                    modePopoverCell(
                        title: "个性推荐",
                        iconURL: nil,
                        isSelected: catalog.activeSceneModeID == nil
                    ) {
                        isModePopoverPresented = false
                        Task { await catalog.clearActiveSceneMode(player: player, library: library) }
                    }

                    ForEach(catalog.sceneModes) { mode in
                        modePopoverCell(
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

    private func modePopoverCell(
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

import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

struct DesktopRootView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isWindowFullScreen = false
    @State private var isNowPlayingLayerMounted = false
    @State private var isNowPlayingRenderingActive = false
    @State private var isModePopoverPresented = false

    var body: some View {
        @Bindable var ui = model.ui
        let activeLang = AppLocalization.shared.language

        content
            .frame(
                minWidth: DesktopMainWindowMetrics.minimumContentWidth,
                minHeight: DesktopMainWindowMetrics.minimumContentHeight
            )
            .environment(\.locale, activeLang.locale)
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
                }
            }
            .sheet(item: $ui.playlistTarget) { target in
                DesktopNewPlaylistSheet(track: target.track)
                    .environment(model)
            }
            .sheet(item: $ui.posterTarget) { target in
                DesktopLyricPosterStudioSheet(track: target.track)
                    .environment(model)
                    .environmentObject(player)
                    .environmentObject(model.lyrics)
                    .environmentObject(catalog)
                    .environmentObject(model.artwork)
            }
            .sheet(isPresented: $ui.showsOpenLinkSheet) {
                DesktopOpenShareLinkSheet()
                    .environment(model)
                    .environmentObject(catalog)
                    .environmentObject(player)
                    .environmentObject(library)
            }
            .sheet(isPresented: $ui.showsAIAssistantSheet) {
                DesktopAIMusicAssistantSheet()
                    .environment(model)
                    .environmentObject(catalog)
                    .environmentObject(library)
                    .environmentObject(player)
            }
            .sheet(isPresented: $ui.showsAICreationStudioSheet) {
                DesktopAICreationStudioSheet()
                    .environment(model)
                    .environmentObject(session)
                    .environmentObject(catalog)
                    .environmentObject(library)
                    .environmentObject(player)
            }
            .sheet(isPresented: $ui.showsSongRecognizerSheet) {
                DesktopSongRecognizerSheet()
                    .environmentObject(catalog)
                    .environmentObject(library)
                    .environmentObject(player)
            }
            .sheet(isPresented: $ui.showsListeningReportSheet) {
                DesktopListeningReportSheet()
                    .environment(model)
                    .environmentObject(session)
                    .environmentObject(catalog)
                    .environmentObject(library)
                    .environmentObject(player)
                    .environmentObject(model.artwork)
            }
            .onOpenURL { incomingURL in
                Task {
                    await catalog.resolveAndOpenShareInput(
                        incomingURL.absoluteString,
                        ui: model.ui,
                        player: player,
                        library: library,
                        listenTogether: model.listenTogether
                    )
                }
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

            if let toast = model.catalog.modeToastMessage {
                DesktopRootGlassToastPill(text: toast)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.96))
                    )
                    .zIndex(1.8)
            }

            DesktopTabBottomPlayer()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .zIndex(0.5)

            // Unified Native Now Playing & Streaming Feed Stage (`漫游`).
            // Uses 2-phase mount (`isNowPlayingLayerMounted`) so AppKit Liquid Glass views slide off-screen cleanly
            // before tearing down in a non-animated transaction — never leaving orphaned hit-test layers!
            GeometryReader { proxy in
                if ui.isNowPlayingPresented || isNowPlayingLayerMounted {
                    nowPlayingLayer(
                        isPresented: ui.isNowPlayingPresented,
                        isRenderingActive: ui.isNowPlayingPresented && isNowPlayingRenderingActive && !ui.isMainWindowOccluded
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .offset(y: ui.isNowPlayingPresented ? 0 : proxy.size.height)
                    .opacity(ui.isNowPlayingPresented ? 1 : 0)
                    .allowsHitTesting(ui.isNowPlayingPresented)
                    .accessibilityHidden(!ui.isNowPlayingPresented)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(ui.isNowPlayingPresented)
            .zIndex(1)
            .animation(
                reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation,
                value: ui.isNowPlayingPresented
            )
        }
        .toolbar(removing: .sidebarToggle)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background {
            ZStack {
                DesktopMainWindowConfiguration(
                    isPlayerSidePanelPresented: ui.inspector != nil,
                    isPlayerPresented: ui.isNowPlayingPresented,
                    isFullScreen: $isWindowFullScreen,
                    isOccluded: $ui.isMainWindowOccluded
                )

                DesktopNowPlayingLeadingAccessoryInstaller(
                    isPresented: ui.isNowPlayingPresented && !isWindowFullScreen,
                    isFullScreen: isWindowFullScreen,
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
                    isFullScreen: isWindowFullScreen,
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
        .onChange(of: ui.isMainWindowOccluded, initial: true) { _, occluded in
            player.suppressesMainWindowProgressUpdates = occluded
        }
        .onChange(of: isWindowFullScreen, initial: true) { _, fullScreen in
            ui.isWindowFullScreen = fullScreen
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
                fullScreenNowPlayingTopBar(ui: ui, activeMode: activeMode)
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .zIndex(20)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func fullScreenNowPlayingTopBar(
        ui: DesktopUIState,
        activeMode: QipaoSceneModeItem?
    ) -> some View {
        let row = HStack(spacing: 10) {
            DesktopNowPlayingWindowControls(
                close: {
                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                        ui.isNowPlayingPresented = false
                    }
                },
                openMiniPlayer: nil
            )

            Button {
                DesktopPlayerToolbarController.requestCleanExitFullScreen()
            } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
            .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
            .help(tr("退出全屏"))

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

                    Text(activeMode?.localizedTitle ?? tr("个性推荐"))
                        .font(.system(size: 12.5, weight: .semibold))

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .opacity(0.66)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 30)
                .contentShape(.capsule)
                .modifier(DesktopNowPlayingGlassCapsule())
            }
            .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
            .help(tr("切换漫游听歌模式"))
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
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(catalog.isLoadingStream ? 360 : 0))
                    .animation(
                        catalog.isLoadingStream
                            ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                            : .default,
                        value: catalog.isLoadingStream
                    )
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
            .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
            .disabled(catalog.isLoadingStream)
            .help(tr("刷新漫游推荐歌曲"))

            Button {
                player.isChorusPreviewMode.toggle()
                catalog.showToast(
                    player.isChorusPreviewMode
                        ? "已开启副歌巡航模式 — 自动连播每首歌高潮段落"
                        : "已关闭副歌巡航，恢复完整歌曲播放"
                )
            } label: {
                HStack(spacing: 4.5) {
                    Circle()
                        .fill(player.isChorusPreviewMode ? MusicTint.accent : .white.opacity(0.45))
                        .frame(width: 5, height: 5)

                    Text(tr("副歌"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(player.isChorusPreviewMode ? .white : .white.opacity(0.84))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(
                    player.isChorusPreviewMode ? MusicTint.accent.opacity(0.32) : .clear,
                    in: .capsule
                )
                .contentShape(.capsule)
                .modifier(DesktopNowPlayingGlassCapsule())
            }
            .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
            .help(tr("开启或关闭副歌巡航模式（右键仅跳至当前副歌）"))
            .contextMenu {
                Button(tr("跳至当前歌曲副歌")) {
                    player.seekToChorus()
                }
                Toggle(tr("副歌巡航模式"), isOn: Binding(
                    get: { player.isChorusPreviewMode },
                    set: { player.isChorusPreviewMode = $0 }
                ))
            }

            if player.activeVideoPlayer == nil && player.current?.isVideoMedia != true {
                Button {
                    player.isVinylTurntableMode.toggle()
                } label: {
                    Image(systemName: player.isVinylTurntableMode ? "opticaldisc.fill" : "opticaldisc")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(player.isVinylTurntableMode ? MusicTint.accent : .white.opacity(0.84))
                        .frame(width: 30, height: 30)
                        .contentShape(.circle)
                        .modifier(DesktopNowPlayingCircularGlass())
                }
                .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
                .help(tr(player.isVinylTurntableMode ? "切换为经典方形封面" : "开启黑胶唱机模式"))
            }

            Button {
                player.isDanmakuEnabled.toggle()
            } label: {
                Image(systemName: player.isDanmakuEnabled ? "captions.bubble.fill" : "captions.bubble")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(player.isDanmakuEnabled ? MusicTint.accent : .white.opacity(0.82))
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
            .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
            .help(tr(player.isDanmakuEnabled ? "关闭气氛弹幕" : "开启气氛弹幕"))

            let isRomaOn = Lyrics.settings.lyricsRomanizationEnabled
            Button {
                Lyrics.settings.lyricsRomanizationEnabled.toggle()
                catalog.showToast(
                    Lyrics.settings.lyricsRomanizationEnabled
                        ? "已开启歌词注音（拼音 / 罗马音）"
                        : "已关闭歌词注音"
                )
            } label: {
                Text(tr("音"))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(isRomaOn ? MusicTint.accent : .white.opacity(0.84))
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
            .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
            .help(tr(isRomaOn ? "关闭歌词注音（右键选择显示范围）" : "开启歌词注音（拼音 / 罗马音）"))

            Spacer()

            DesktopNowPlayingVolumeControl()
        }

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                row
            }
        } else {
            row
        }
        #else
        row
        #endif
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
        if !reduceMotion {
            try? await Task.sleep(for: .milliseconds(420))
        } else {
            await Task.yield()
        }
        guard !Task.isCancelled, !model.ui.isNowPlayingPresented else { return }
        commitNowPlayingLayerMounted(false)
    }

    private func commitNowPlayingLayerMounted(_ isMounted: Bool) {
        guard isNowPlayingLayerMounted != isMounted else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isNowPlayingLayerMounted = isMounted
        }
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
        let isSelectedTab = (section == ui.selection)
        let isInspectorPresented = isSelectedTab && (ui.inspector != nil)

        let activePathBinding: Binding<[DesktopRoute]> = isSelectedTab
            ? $ui.path
            : .constant([])

        let stageTransition: AnyTransition = reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 6)).combined(with: .scale(scale: 0.994)),
                removal: .opacity
            )

        let pageContent = ZStack {
            if isSelectedTab && ui.isProfilePresented {
                NavigationStack(path: $ui.profilePath) {
                    DesktopProfilePane()
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .id("profile-stage")
                .transition(stageTransition)
            } else if isSelectedTab && ui.isSettingsPresented {
                DesktopSettingsView()
                    .id("settings-stage")
                    .transition(stageTransition)
            } else if isSelectedTab {
                NavigationStack(path: activePathBinding) {
                    DesktopSectionContentView(section: section)
                        .id(section)
                        .transition(stageTransition)
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .id("section-stage-\(section.rawValue)")
                .transition(stageTransition)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(removing: .sidebarToggle)
        .navigationTitle(Text(
            isSelectedTab && ui.isProfilePresented
                ? tr("个人主页")
                : (isSelectedTab && ui.isSettingsPresented ? tr("设置") : section.title)
        ))
        .animation(
            reduceMotion ? nil : DesktopNavigationMotion.tabSwitchSpring,
            value: "\(section.rawValue)|\(isSelectedTab)|\(ui.isProfilePresented)|\(ui.isSettingsPresented)"
        )

        ZStack(alignment: .trailing) {
            pageContent
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .global).minX
                } action: { edge in
                    if isSelectedTab, edge > 40 {
                        ui.setTabLeadingInset(edge)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if isSelectedTab {
                        DesktopTabBottomPlayerInset()
                    }
                }
                .padding(.trailing, isInspectorPresented ? DesktopMainWindowMetrics.playerSidePanelWidth : 0)
                .animation(reduceMotion ? nil : DesktopMainWindowMetrics.presentationAnimation,
                           value: isInspectorPresented)

            if isSelectedTab {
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
        case .listenDouyin:
            DesktopListenDouyinPane()
        case .discover:
            DesktopDiscoverPane()
        case .liked:
            DesktopLikedMediaPane()
        case .playlists:
            DesktopPlaylistsPane()
        case .downloaded:
            DesktopTrackPane(
                title: tr("下载与本地"),
                subtitle: tr("包含汽水无损离线缓存与本机导入的音频文件（支持直接拖入音频文件）"),
                tracks: DesktopPanes.downloaded(model),
                emptyPrompt: tr("暂无已下载或本地导入歌曲"),
                extraToolbarTitle: tr("导入本地音乐…"),
                extraToolbarIcon: "square.and.arrow.down",
                extraToolbarAction: {
                    Task {
                        let count = await model.library.promptImportAudioFiles()
                        if count > 0 {
                            model.catalog.showToast("已导入 \(count) 首本地音乐")
                        }
                    }
                },
                acceptsAudioFileDrop: true
            )
        case .recent:
            DesktopTrackPane(
                title: tr("历史播放"),
                tracks: DesktopPanes.recent(model),
                emptyPrompt: tr("暂无最近播放记录"),
                onRemove: { removed in
                    Task { await model.catalog.removeRecentTrack(removed, library: model.library) }
                },
                removeMenuLabel: tr("从历史播放移除"),
                destructiveToolbarTitle: tr("清空历史"),
                destructiveConfirmPrompt: tr("确定要清空全部历史播放记录吗？（将同步清理汽水音乐云端历史）"),
                destructiveToolbarAction: {
                    Task { await model.catalog.clearAllRecentHistory(library: model.library) }
                }
            )
        }
    }
}

struct DesktopRouteView: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let route: DesktopRoute

    @State private var isRouteRevealed = false

    private func popRoute() {
        withAnimation(reduceMotion ? nil : DesktopNavigationMotion.routeTransitionSpring) {
            if model.ui.isProfilePresented {
                if !model.ui.profilePath.isEmpty {
                    model.ui.profilePath.removeLast()
                    return
                }
            } else if !model.ui.path.isEmpty {
                model.ui.path.removeLast()
                return
            }
            dismiss()
        }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        Group {
            switch route {
            case let .cloudPlaylist(playlist):
                DesktopCloudPlaylistDetail(playlist: playlist)
            case let .localPlaylist(id):
                DesktopPlaylistDetail(id: id)
            case let .album(album):
                DesktopAlbumDetail(album: album)
            case let .artist(artist):
                DesktopArtistDetail(artist: artist)
            case let .user(profile):
                DesktopUserDetail(initialProfile: profile)
            case let .chart(_, title, subtitle, tracks):
                DesktopTrackPane(title: title, subtitle: subtitle, tracks: tracks)
            case let .hashtag(id, title):
                DesktopHashtagDetailPane(hashtagID: id, title: title)
            }
        }
        .id(route)
        .opacity(reduceMotion || isRouteRevealed ? 1.0 : 0.0)
        .offset(y: reduceMotion || isRouteRevealed ? 0 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .topLeading) {
            DesktopHIGGlassBackButton(
                isBlockedByOverlay: model.ui.isNowPlayingPresented,
                appearsActive: appearsActive,
                reduceMotion: reduceMotion,
                action: popRoute
            )
            .padding(.leading, 14)
            .padding(.top, model.ui.isWindowFullScreen ? 10 : 12)
            .ignoresSafeArea(.container, edges: .top)
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            if reduceMotion {
                isRouteRevealed = true
            } else {
                isRouteRevealed = false
                withAnimation(DesktopNavigationMotion.routeTransitionSpring) {
                    isRouteRevealed = true
                }
            }
        }
        .onChange(of: route) { _, _ in
            guard !reduceMotion else {
                isRouteRevealed = true
                return
            }
            isRouteRevealed = false
            withAnimation(DesktopNavigationMotion.routeTransitionSpring) {
                isRouteRevealed = true
            }
        }
    }
}

/// Coda × Apple Music Unified-Toolbar Leading Navigation Control:
/// Circular `<` accent-tinted Liquid Glass button floating in the top-left corner right beside the sidebar.
/// Uses `DesktopTitlebarButtonEventBridge` because AppKit's `NSTitlebarContainerView` sits above `window.contentView`
/// in the top `0..52pt` strip and would otherwise swallow `mouseDown` for window-dragging.
private struct DesktopHIGGlassBackButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let isBlockedByOverlay: Bool
    let appearsActive: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        chevronGlyph
            .scaleEffect(isPressed ? 0.90 : (isHovered && !reduceMotion ? 1.05 : 1.0))
            .animation(reduceMotion ? nil : DesktopNavigationMotion.buttonPressSpring, value: isPressed)
            .animation(reduceMotion ? nil : DesktopNavigationMotion.buttonHoverSpring, value: isHovered)
            .overlay {
                DesktopTitlebarButtonEventBridge(
                    isEnabled: !isBlockedByOverlay,
                    isHovered: $isHovered,
                    isPressed: $isPressed,
                    helpText: tr("返回（⌘[）"),
                    action: action
                )
            }
            .background {
                // Hidden SwiftUI shortcut responder for `⌘[`
                Button("", action: action)
                    .keyboardShortcut("[", modifiers: .command)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("返回"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .opacity(appearsActive ? 1.0 : 0.65)
    }

    @ViewBuilder
    private var chevronGlyph: some View {
        let icon = Image(systemName: "chevron.backward")
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(isHovered ? MusicTint.accent : MusicTint.accent.opacity(0.92))
            .offset(x: isHovered && !reduceMotion ? -1.1 : 0)
            .frame(width: 32, height: 32)
            .contentShape(.circle)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) {
                icon
                    .background(MusicTint.accent.opacity(isHovered ? 0.11 : 0.03), in: .circle)
                    .glassEffect(
                        .regular.tint(MusicTint.accent.opacity(isHovered ? 0.14 : 0.04)).interactive(),
                        in: .circle
                    )
            }
        } else {
            legacyChevronGlyph(icon)
        }
        #else
        legacyChevronGlyph(icon)
        #endif
    }

    private func legacyChevronGlyph<Content: View>(_ icon: Content) -> some View {
        icon
            .background(.ultraThinMaterial, in: .circle)
            .background(MusicTint.accent.opacity(isHovered ? 0.10 : 0.035), in: .circle)
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? (isHovered ? 0.36 : 0.24) : (isHovered ? 0.72 : 0.56)),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.08), radius: 6, x: 0, y: 2)
    }
}

/// Intercepts pointer hover and click events in the `0..52pt` unified titlebar region before `NSTitlebarView`
/// can consume `leftMouseDown` as a window-drag gesture.
private struct DesktopTitlebarButtonEventBridge: NSViewRepresentable {
    let isEnabled: Bool
    @Binding var isHovered: Bool
    @Binding var isPressed: Bool
    let helpText: String
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isHovered: $isHovered, isPressed: $isPressed, action: action)
    }

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.toolTip = helpText
        context.coordinator.isEnabled = isEnabled
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.toolTip = helpText
        context.coordinator.isEnabled = isEnabled
        context.coordinator.isHovered = $isHovered
        context.coordinator.isPressed = $isPressed
        context.coordinator.action = action
        context.coordinator.attach(to: nsView)
    }

    static func dismantleNSView(_ nsView: ProbeView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class ProbeView: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
    }

    @MainActor
    final class Coordinator {
        weak var probeView: ProbeView?
        var isEnabled = true
        var isHovered: Binding<Bool>
        var isPressed: Binding<Bool>
        var action: () -> Void
        private var eventMonitor: Any?
        private var trackingMouseDownInside = false

        init(isHovered: Binding<Bool>, isPressed: Binding<Bool>, action: @escaping () -> Void) {
            self.isHovered = isHovered
            self.isPressed = isPressed
            self.action = action
        }

        func attach(to view: ProbeView) {
            if probeView !== view {
                probeView = view
            }
            guard eventMonitor == nil else { return }

            let mask: NSEvent.EventTypeMask = [
                .mouseMoved,
                .leftMouseDown,
                .leftMouseDragged,
                .leftMouseUp
            ]
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                nonisolated(unsafe) let carried = event
                var shouldConsume = false
                MainActor.assumeIsolated {
                    shouldConsume = self?.handleShouldConsume(carried) ?? false
                }
                return shouldConsume ? nil : event
            }
        }

        func detach() {
            if let eventMonitor {
                NSEvent.removeMonitor(eventMonitor)
                self.eventMonitor = nil
            }
            trackingMouseDownInside = false
        }

        /// Returns `true` when the event is consumed by the back button (blocking `NSTitlebarView` window-dragging).
        private func handleShouldConsume(_ event: NSEvent) -> Bool {
            guard isEnabled,
                  let view = probeView,
                  let win = view.window,
                  !view.isHiddenOrHasHiddenAncestor,
                  win.attachedSheet == nil,
                  event.window === win else {
                if isHovered.wrappedValue { isHovered.wrappedValue = false }
                if isPressed.wrappedValue { isPressed.wrappedValue = false }
                trackingMouseDownInside = false
                return false
            }

            // Fast-path reject for `.mouseMoved` outside the top-left `440×96pt` header zone (avoids coordinate conversion across the whole window)
            if event.type == .mouseMoved && !trackingMouseDownInside {
                let winPt = event.locationInWindow
                if winPt.x > 440 || (win.frame.height - winPt.y) > 96 {
                    if isHovered.wrappedValue { isHovered.wrappedValue = false }
                    return false
                }
            }

            let local = view.convert(event.locationInWindow, from: nil)
            let hitBounds = view.bounds.insetBy(dx: -2, dy: -2)
            let inside = hitBounds.contains(local)

            switch event.type {
            case .mouseMoved:
                if isHovered.wrappedValue != inside {
                    isHovered.wrappedValue = inside
                }
                return false

            case .leftMouseDown:
                if inside {
                    trackingMouseDownInside = true
                    isHovered.wrappedValue = true
                    isPressed.wrappedValue = true
                    return true
                }
                return false

            case .leftMouseDragged:
                if trackingMouseDownInside {
                    let releaseBounds = view.bounds.insetBy(dx: -8, dy: -8)
                    let stillInside = releaseBounds.contains(local)
                    if isPressed.wrappedValue != stillInside {
                        isPressed.wrappedValue = stillInside
                    }
                    if isHovered.wrappedValue != stillInside {
                        isHovered.wrappedValue = stillInside
                    }
                    return true
                }
                return false

            case .leftMouseUp:
                if trackingMouseDownInside {
                    trackingMouseDownInside = false
                    isPressed.wrappedValue = false
                    let releaseBounds = view.bounds.insetBy(dx: -8, dy: -8)
                    let shouldFire = releaseBounds.contains(local)
                    isHovered.wrappedValue = hitBounds.contains(local)
                    if shouldFire {
                        action()
                    }
                    return true
                }
                return false

            default:
                return false
            }
        }
    }
}

private struct DesktopRootGlassToastPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String

    var body: some View {
        let label = Text(text)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 15)
            .padding(.vertical, 7.5)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            label
                .glassEffect(.regular, in: .capsule)
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        } else {
            fallback(label)
        }
        #else
        fallback(label)
        #endif
    }

    private func fallback<Content: View>(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.26 : 0.58),
                        lineWidth: 0.65
                    )
            }
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }
}

private struct DesktopRootGlassPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
            .animation(reduceMotion ? nil : DesktopNavigationMotion.buttonPressSpring, value: configuration.isPressed)
    }
}

private struct DesktopOpenShareLinkSheet: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    @State private var inputText = ""
    @State private var isResolving = false
    @State private var isHoveringClose = false
    @FocusState private var isFieldFocused: Bool

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center, spacing: 12) {
                Text(tr("打开汽水分享口令或链接"))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                closeButton
                    .keyboardShortcut(.cancelAction)
            }

            Text(tr("粘贴来自汽水音乐或抖音的歌曲、歌单、专辑、歌手分享口令或短链（如 qishui.douyin.com/s/…），即可立即跳转或播放。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField(tr("粘贴分享口令或 https:// 链接…"), text: $inputText, axis: .vertical)
                .focused($isFieldFocused)
                .lineLimit(2...4)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    Color.primary.opacity(isFieldFocused ? 0.065 : 0.04),
                    in: .rect(cornerRadius: 11, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            isFieldFocused ? MusicTint.accent.opacity(0.65) : Color.primary.opacity(0.11),
                            lineWidth: isFieldFocused ? 1.0 : 0.6
                        )
                }
                .onAppear {
                    if inputText.isEmpty,
                       let clip = NSPasteboard.general.string(forType: .string),
                       (clip.contains("douyin.com") || clip.contains("qishui.com") || clip.contains("luna://")) {
                        inputText = clip
                    }
                    isFieldFocused = true
                }

            HStack(spacing: 10) {
                glassActionButton(
                    title: tr("粘贴剪贴板"),
                    systemImage: "doc.on.clipboard",
                    isProminent: false,
                    isDisabled: isResolving
                ) {
                    if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !clip.isEmpty {
                        inputText = clip
                    }
                }

                Spacer()

                glassActionButton(
                    title: tr("取消"),
                    systemImage: nil,
                    isProminent: false,
                    isDisabled: false
                ) {
                    dismiss()
                }

                glassActionButton(
                    title: tr(isResolving ? "正在解析…" : "立即打开"),
                    systemImage: isResolving ? nil : "arrow.up.forward.circle.fill",
                    isProminent: true,
                    isDisabled: isResolving || trimmedInput.isEmpty
                ) {
                    let raw = inputText
                    isResolving = true
                    Task {
                        dismiss()
                        try? await Task.sleep(for: .milliseconds(220))
                        await catalog.resolveAndOpenShareInput(
                            raw,
                            ui: model.ui,
                            player: player,
                            library: library,
                            listenTogether: model.listenTogether
                        )
                        isResolving = false
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 2)
        }
        .padding(22)
        .frame(width: 428)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            let icon = Image(systemName: "xmark")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isHoveringClose ? Color.primary : Color.secondary)
                .frame(width: 26, height: 26)
                .contentShape(.circle)

            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                icon
                    .background(Color.primary.opacity(isHoveringClose ? 0.08 : 0.0), in: .circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            } else {
                icon
                    .background(.ultraThinMaterial, in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.56), lineWidth: 0.6)
                    }
            }
            #else
            icon
                .background(.ultraThinMaterial, in: .circle)
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.56), lineWidth: 0.6)
                }
            #endif
        }
        .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
        .onHover { isHoveringClose = $0 }
    }

    @ViewBuilder
    private func glassActionButton(
        title: String,
        systemImage: String?,
        isProminent: Bool,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        if isProminent {
            fallbackActionButton(
                title: title,
                systemImage: systemImage,
                isProminent: true,
                isDisabled: isDisabled,
                action: action
            )
        } else {
            fallbackActionButton(
                title: title,
                systemImage: systemImage,
                isProminent: false,
                isDisabled: isDisabled,
                action: action
            )
        }
    }

    private func actionLabel(title: String, systemImage: String?, forceWhiteText: Bool) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 12.5, weight: isProminentStyleText(forceWhiteText) ? .semibold : .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(forceWhiteText ? MusicTint.onAccent : Color.primary)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
    }

    private func isProminentStyleText(_ forceWhite: Bool) -> Bool {
        forceWhite
    }

    private func fallbackActionButton(
        title: String,
        systemImage: String?,
        isProminent: Bool,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            actionLabel(title: title, systemImage: systemImage, forceWhiteText: isProminent)
                .padding(.horizontal, 7)
                .frame(height: 30)
                .background {
                    if isProminent {
                        Capsule().fill(MusicTint.accent.opacity(isDisabled ? 0.42 : 1.0))
                    } else {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay { Capsule().fill(Color.primary.opacity(0.04)) }
                    }
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            Color.white.opacity(isProminent ? 0.34 : (colorScheme == .dark ? 0.24 : 0.56)),
                            lineWidth: 0.65
                        )
                }
                .contentShape(.capsule)
        }
        .buttonStyle(DesktopRootGlassPressStyle(reduceMotion: reduceMotion))
        .disabled(isDisabled)
    }
}

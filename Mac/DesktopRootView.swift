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
            // Mounted on demand with composite `.move(edge: .bottom)` + `.opacity` transition so zero
            // NowPlaying / Turntable / Lyrics / Backdrop nodes exist in AttributeGraph while closed!
            if ui.isNowPlayingPresented {
                nowPlayingLayer(
                    isPresented: ui.isNowPlayingPresented,
                    isRenderingActive: ui.isNowPlayingPresented && isNowPlayingRenderingActive && !ui.isMainWindowOccluded
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(ui.isNowPlayingPresented)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .move(edge: .bottom).combined(with: .opacity)
                )
                .zIndex(1)
            }
        }
        .animation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation,
                   value: ui.isNowPlayingPresented)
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
                        DesktopPlayerToolbarController.requestCleanExitFullScreen()
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.90))
                            .frame(width: 30, height: 30)
                            .contentShape(.circle)
                            .modifier(DesktopNowPlayingGlassCapsule())
                    }
                    .buttonStyle(.plain)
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
                    .buttonStyle(.plain)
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
                            .modifier(DesktopNowPlayingGlassCapsule())
                    }
                    .buttonStyle(.plain)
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
                    .buttonStyle(.plain)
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
                                .modifier(DesktopNowPlayingGlassCapsule())
                        }
                        .buttonStyle(.plain)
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
                            .modifier(DesktopNowPlayingGlassCapsule())
                    }
                    .buttonStyle(.plain)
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
                            .modifier(DesktopNowPlayingGlassCapsule())
                    }
                    .buttonStyle(.plain)
                    .help(tr(isRomaOn ? "关闭歌词注音（右键选择显示范围）" : "开启歌词注音（拼音 / 罗马音）"))

                    Spacer()

                    DesktopNowPlayingVolumeControl()
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .zIndex(20)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func updateNowPlayingLifecycle(isPresented: Bool) async {
        if isPresented {
            guard await waitForNowPlayingTransition() else { return }
            guard model.ui.isNowPlayingPresented else { return }
            commitNowPlayingRenderingActivity(true)
            return
        }
        if isNowPlayingRenderingActive {
            isNowPlayingRenderingActive = false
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

        let pageContent = Group {
            if isSelectedTab && ui.isProfilePresented {
                NavigationStack(path: $ui.profilePath) {
                    DesktopProfilePane()
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .transition(.opacity)
            } else if isSelectedTab && ui.isSettingsPresented {
                DesktopSettingsView()
                    .transition(.opacity)
            } else if isSelectedTab {
                NavigationStack(path: activePathBinding) {
                    DesktopSectionContentView(section: section)
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .transition(.opacity)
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
            reduceMotion ? nil : .smooth(duration: 0.20),
            value: "\(isSelectedTab)|\(ui.isProfilePresented)|\(ui.isSettingsPresented)"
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

    private func popRoute() {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .topLeading) {
            DesktopHIGGlassBackButton(
                isBlockedByOverlay: model.ui.isNowPlayingPresented,
                appearsActive: appearsActive,
                reduceMotion: reduceMotion,
                action: popRoute
            )
            .padding(.leading, 12)
            .padding(.top, 10)
            .ignoresSafeArea(.container, edges: .top)
        }
        .navigationBarBackButtonHidden(true)
    }
}

/// Apple HIG Unified-Toolbar Leading Navigation Control:
/// Icon-only `chevron.backward` floating on native Liquid Glass in the top-left corner right beside the sidebar split.
/// Uses `DesktopTitlebarButtonEventBridge` because AppKit's `NSTitlebarContainerView` sits above `window.contentView`
/// in the top `0..52pt` strip and would otherwise swallow `mouseDown` for window-dragging.
private struct DesktopHIGGlassBackButton: View {
    let isBlockedByOverlay: Bool
    let appearsActive: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        chevronGlyph
            .scaleEffect(isPressed ? 0.89 : (isHovered && !reduceMotion ? 1.04 : 1.0))
            .animation(reduceMotion ? nil : .spring(duration: 0.14, bounce: 0.12), value: isPressed)
            .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.0), value: isHovered)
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
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isHovered ? Color.primary : Color.primary.opacity(0.86))
            .offset(x: isHovered && !reduceMotion ? -0.9 : 0)
            .frame(width: 30, height: 30)
            .contentShape(.circle)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            icon
                .background(Color.primary.opacity(isHovered ? 0.07 : 0.0), in: .circle)
                .glassEffect(.regular, in: .circle)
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
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.36 : 0.22),
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
            }
            .shadow(color: .black.opacity(0.14), radius: 5, x: 0, y: 2)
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

            // Fast-path reject for `.mouseMoved` outside the top-left `320×76pt` header zone (avoids coordinate conversion across the whole window)
            if event.type == .mouseMoved && !trackingMouseDownInside {
                let winPt = event.locationInWindow
                if winPt.x > 340 || (win.frame.height - winPt.y) > 78 {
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

private struct DesktopOpenShareLinkSheet: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    @State private var inputText = ""
    @State private var isResolving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("打开汽水分享口令或链接"))
                .font(.system(size: 16, weight: .semibold))

            Text(tr("粘贴来自汽水音乐或抖音的歌曲、歌单、专辑、歌手分享口令或短链（如 qishui.douyin.com/s/…），即可立即跳转或播放。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField(tr("粘贴分享口令或 https:// 链接…"), text: $inputText, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .onAppear {
                    if inputText.isEmpty,
                       let clip = NSPasteboard.general.string(forType: .string),
                       (clip.contains("douyin.com") || clip.contains("qishui.com") || clip.contains("luna://")) {
                        inputText = clip
                    }
                }

            HStack {
                Spacer()
                Button(tr("取消")) { dismiss() }
                Button {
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
                } label: {
                    Text(tr(isResolving ? "正在解析…" : "立即打开"))
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .keyboardShortcut(.defaultAction)
                .disabled(isResolving || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 410)
    }
}

import AppKit
import QishuiCore
import Support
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

                    Spacer()

                    DesktopNowPlayingVolumeControl()
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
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

        let activePathBinding: Binding<[DesktopRoute]> = section == ui.selection
            ? $ui.path
            : .constant([])

        let pageContent = Group {
            if ui.isProfilePresented {
                NavigationStack(path: section == ui.selection ? $ui.profilePath : .constant([])) {
                    DesktopProfilePane()
                        .navigationDestination(for: DesktopRoute.self) { route in
                            DesktopRouteView(route: route)
                        }
                }
                .transition(.opacity)
            } else if ui.isSettingsPresented {
                DesktopSettingsView()
                    .transition(.opacity)
            } else {
                NavigationStack(path: activePathBinding) {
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
        .navigationTitle(Text(
            ui.isProfilePresented
                ? tr("个人主页")
                : (ui.isSettingsPresented ? tr("设置") : section.title)
        ))
        .animation(
            reduceMotion ? nil : .smooth(duration: 0.20),
            value: "\(ui.isProfilePresented)|\(ui.isSettingsPresented)"
        )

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
                title: tr("我喜欢的音乐"),
                tracks: DesktopPanes.favorites(model),
                emptyPrompt: tr("暂无喜欢的音乐")
            )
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
    @State private var isBackHovered = false
    let route: DesktopRoute

    private var routeHorizontalInset: CGFloat {
        switch route {
        case .cloudPlaylist, .localPlaylist, .album, .artist:
            return 42
        case .user:
            return 36
        case .chart:
            return 34
        }
    }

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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button(action: popRoute) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(tr("返回"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(isBackHovered ? Color.primary : Color.secondary)
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .background(
                        Color.primary.opacity(isBackHovered ? 0.085 : 0.045),
                        in: .capsule
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("[", modifiers: .command)
                .onHover { isBackHovered = $0 }
                .help(tr("返回（⌘[）"))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, routeHorizontalInset)
            .padding(.top, 16)
            .padding(.bottom, 2)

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
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationBarBackButtonHidden(true)
    }
}

private struct DesktopOpenShareLinkSheet: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var catalog: QishuiCatalogController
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
                       (clip.contains("douyin.com") || clip.contains("qishui") || clip.contains("luna://")) {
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

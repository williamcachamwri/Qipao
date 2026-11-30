import AppKit
import Observation
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

@MainActor
@Observable
final class TitlebarTrafficLightAlignment {
    var downwardOffset: CGFloat = 2.6
}

/// `NSHostingView` subclass for `NSTitlebarAccessoryViewController` that:
/// 1. Prevents `NSWindow` titlebar dragging from stealing clicks when interactive (`mouseDownCanMoveWindow == false`).
/// 2. Accepts clicks immediately even on inactive windows (`acceptsFirstMouse == true`).
/// 3. Passes all mouse events cleanly through to the window drag region when hidden (`hitTest == nil`),
///    allowing the accessory controller to remain permanently attached so `NSTitlebar` height never jumps!
/// 4. Continuously aligns its vertical centerline with the live `NSWindow.standardWindowButton(.closeButton)`.
final class DesktopTitlebarHostingView<Content: View>: NSHostingView<Content> {
    var isInteractive = false
    let alignment = TitlebarTrafficLightAlignment()

    override var mouseDownCanMoveWindow: Bool {
        !isInteractive
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        isInteractive
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isInteractive else { return nil }
        return super.hitTest(point)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncTrafficLightAlignment()
    }

    override func layout() {
        super.layout()
        syncTrafficLightAlignment()
    }

    private func syncTrafficLightAlignment() {
        guard let window,
              bounds.height > 1,
              let closeBtn = window.standardWindowButton(.closeButton),
              closeBtn.window === window else {
            return
        }
        let closeMidYInWin = closeBtn.convert(CGPoint(x: closeBtn.bounds.midX, y: closeBtn.bounds.midY), to: nil).y
        let hostMidYInWin = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil).y
        let clamped = min(max(hostMidYInWin - closeMidYInWin, -6.0), 6.0)
        if abs(alignment.downwardOffset - clamped) > 0.15 {
            alignment.downwardOffset = clamped
        }
    }
}

/// Hosts the `[×]` close button and `[个性推荐 ▾]` scene-mode capsule in the window's real left titlebar slot
/// right next to the macOS traffic lights (`NSTitlebarAccessoryViewController`), kept permanently attached
/// so opening/closing Now Playing never mutates `NSTitlebar` height while receiving 100% reliable clicks.
struct DesktopNowPlayingLeadingAccessoryInstaller: NSViewRepresentable {
    let isPresented: Bool
    let isFullScreen: Bool
    let catalog: QipaoCatalogController
    let player: Player
    let library: Library
    let close: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> DesktopNowPlayingAccessoryProbe {
        let probe = DesktopNowPlayingAccessoryProbe()
        probe.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        context.coordinator.update(
            isPresented: isPresented,
            isFullScreen: isFullScreen,
            catalog: catalog,
            player: player,
            library: library,
            close: close
        )
        return probe
    }

    func updateNSView(_ nsView: DesktopNowPlayingAccessoryProbe, context: Context) {
        context.coordinator.update(
            isPresented: isPresented,
            isFullScreen: isFullScreen,
            catalog: catalog,
            player: player,
            library: library,
            close: close
        )
        if !context.coordinator.hasInstalledWindow,
           let liveWindow = DesktopWindowLifetime.liveWindow(nsView.window) {
            context.coordinator.attach(to: liveWindow)
        }
    }

    static func dismantleNSView(_ nsView: DesktopNowPlayingAccessoryProbe,
                                coordinator: Coordinator) {
        nsView.windowDidChange = nil
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject {
        private weak var installedWindow: NSWindow?
        var hasInstalledWindow: Bool { installedWindow != nil }
        private var windowCloseObserver: NSObjectProtocol?
        private var isPresented = false
        private var isFullScreen = false
        private var lastRenderedIsPresented: Bool?
        private var lastRenderedModeID: String??
        private var lastRenderedChorusMode: Bool?
        private var lastRenderedTurntable: Bool?
        private var lastRenderedDanmaku: Bool?
        private var lastRenderedSing: Bool?
        private var lastRenderedEQ: Bool?
        private var lastRenderedIsVideo: Bool?
        private var lastRenderedLanguage: AppLanguage?
        private var accessoryController: NSTitlebarAccessoryViewController?
        private var hostingView: DesktopTitlebarHostingView<AnyView>?
        private let modePopover = NSPopover()
        private let singPopover = NSPopover()
        private let eqPopover = NSPopover()
        private var lastCatalog: QipaoCatalogController?
        private var lastPlayer: Player?
        private var lastLibrary: Library?
        private var lastClose: (() -> Void)?
        nonisolated(unsafe) private var languageObserver: NSObjectProtocol?

        override init() {
            super.init()
            modePopover.behavior = .transient
            modePopover.animates = true
            singPopover.behavior = .transient
            singPopover.animates = true
            eqPopover.behavior = .transient
            eqPopover.animates = true
            languageObserver = NotificationCenter.default.addObserver(
                forName: .qipaoLanguageDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self,
                          let catalog = self.lastCatalog,
                          let player = self.lastPlayer,
                          let library = self.lastLibrary,
                          let close = self.lastClose else { return }
                    self.update(
                        isPresented: self.isPresented,
                        isFullScreen: self.isFullScreen,
                        catalog: catalog,
                        player: player,
                        library: library,
                        close: close
                    )
                }
            }
        }

        deinit {
            if let languageObserver {
                NotificationCenter.default.removeObserver(languageObserver)
            }
        }

        func update(
            isPresented: Bool,
            isFullScreen: Bool,
            catalog: QipaoCatalogController,
            player: Player,
            library: Library,
            close: @escaping () -> Void
        ) {
            self.lastCatalog = catalog
            self.lastPlayer = player
            self.lastLibrary = library
            self.lastClose = close
            self.isFullScreen = isFullScreen
            let effectivePresented = isPresented && !isFullScreen
            if !effectivePresented {
                if modePopover.isShown { modePopover.performClose(nil) }
                if singPopover.isShown { singPopover.performClose(nil) }
                if eqPopover.isShown { eqPopover.performClose(nil) }
            }
            self.isPresented = effectivePresented

            let currentModeID = catalog.activeSceneModeID
            let currentChorus = player.isChorusPreviewMode
            let currentTurntable = player.isVinylTurntableMode
            let currentDanmaku = player.isDanmakuEnabled
            let currentSing = player.isVocalSingActive
            let currentEQ = player.customEQProfile.isEnabled || player.audioEffect != .off
            let currentIsVideo = (player.activeVideoPlayer != nil || player.current?.isVideoMedia == true)
            let currentLanguage = AppLocalization.shared.language
            let activeWidth: CGFloat = currentIsVideo ? 420 : 520
            let targetWidth: CGFloat = effectivePresented ? activeWidth : 1
            if let hostingView,
               lastRenderedIsPresented == effectivePresented,
               lastRenderedModeID == .some(currentModeID),
               lastRenderedChorusMode == currentChorus,
               lastRenderedTurntable == currentTurntable,
               lastRenderedDanmaku == currentDanmaku,
               lastRenderedSing == currentSing,
               lastRenderedEQ == currentEQ,
               lastRenderedIsVideo == currentIsVideo,
               lastRenderedLanguage == currentLanguage {
                hostingView.isInteractive = effectivePresented
                if abs(hostingView.frame.width - targetWidth) > 0.5 {
                    hostingView.frame.size = NSSize(width: targetWidth, height: 38)
                }
                ensureInstalled()
                return
            }
            lastRenderedIsPresented = effectivePresented
            lastRenderedModeID = .some(currentModeID)
            lastRenderedChorusMode = currentChorus
            lastRenderedTurntable = currentTurntable
            lastRenderedDanmaku = currentDanmaku
            lastRenderedSing = currentSing
            lastRenderedEQ = currentEQ
            lastRenderedIsVideo = currentIsVideo
            lastRenderedLanguage = currentLanguage

            let alignmentBox = hostingView?.alignment ?? TitlebarTrafficLightAlignment()
            let root = DesktopNowPlayingLeadingBarView(
                isPresented: effectivePresented,
                alignment: alignmentBox,
                catalog: catalog,
                player: player,
                close: close,
                toggleModePopover: { [weak self] in
                    self?.togglePopover(catalog: catalog, player: player, library: library)
                },
                toggleSingPopover: { [weak self] in
                    self?.toggleSingControlPopover(player: player)
                },
                toggleEQPopover: { [weak self] in
                    self?.toggleEqualizerPopover(player: player)
                },
                refreshStream: {
                    Task {
                        await catalog.refreshStreamFeed(player: player, library: library)
                    }
                }
            )
            .environment(\.colorScheme, .dark)
            .eraseToAnyView()

            if let hostingView {
                hostingView.isInteractive = effectivePresented
                hostingView.rootView = root
                if abs(hostingView.frame.width - targetWidth) > 0.5 {
                    hostingView.frame.size = NSSize(width: targetWidth, height: 38)
                }
            } else {
                let created = DesktopTitlebarHostingView(rootView: AnyView(EmptyView()))
                let boundRoot = DesktopNowPlayingLeadingBarView(
                    isPresented: effectivePresented,
                    alignment: created.alignment,
                    catalog: catalog,
                    player: player,
                    close: close,
                    toggleModePopover: { [weak self] in
                        self?.togglePopover(catalog: catalog, player: player, library: library)
                    },
                    toggleSingPopover: { [weak self] in
                        self?.toggleSingControlPopover(player: player)
                    },
                    toggleEQPopover: { [weak self] in
                        self?.toggleEqualizerPopover(player: player)
                    },
                    refreshStream: {
                        Task {
                            await catalog.refreshStreamFeed(player: player, library: library)
                        }
                    }
                )
                .environment(\.colorScheme, .dark)
                .eraseToAnyView()
                created.rootView = boundRoot
                created.sizingOptions = []
                created.isInteractive = effectivePresented
                created.frame = NSRect(x: 0, y: 0, width: targetWidth, height: 38)
                self.hostingView = created
            }

            ensureInstalled()
        }

        func attach(to window: NSWindow?) {
            let validWindow = DesktopWindowLifetime.liveWindow(window)
            guard installedWindow !== validWindow else {
                ensureInstalled()
                return
            }
            detach()
            guard let validWindow else { return }
            installedWindow = validWindow
            windowCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: validWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.detach()
                }
            }
            ensureInstalled()
        }

        func detach() {
            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
            }
            windowCloseObserver = nil
            if modePopover.isShown { modePopover.performClose(nil) }
            if singPopover.isShown { singPopover.performClose(nil) }
            if eqPopover.isShown { eqPopover.performClose(nil) }
            accessoryController?.removeFromParent()
            accessoryController = nil
            installedWindow = nil
        }

        private func ensureInstalled() {
            guard let window = installedWindow, let hostingView else { return }
            let isAlreadyInstalled = accessoryController.map { controller in
                window.titlebarAccessoryViewControllers.contains { $0 === controller }
            } ?? false

            if !isAlreadyInstalled {
                let controller = NSTitlebarAccessoryViewController()
                controller.layoutAttribute = .left
                controller.view = hostingView
                window.addTitlebarAccessoryViewController(controller)
                accessoryController = controller
            }
        }

        private func togglePopover(
            catalog: QipaoCatalogController,
            player: Player,
            library: Library
        ) {
            if modePopover.isShown {
                modePopover.performClose(nil)
                return
            }
            guard let hostingView else { return }
            let popoverView = DesktopNowPlayingModePopoverView(
                catalog: catalog,
                player: player,
                library: library,
                dismissPopover: { [weak self] in
                    self?.modePopover.performClose(nil)
                }
            )
            let vc = NSHostingController(rootView: popoverView)
            modePopover.contentSize = NSSize(width: 352, height: 340)
            modePopover.contentViewController = vc
            let anchorRect = NSRect(
                x: min(46, hostingView.bounds.width * 0.5),
                y: hostingView.bounds.minY,
                width: max(hostingView.bounds.width - 46, 80),
                height: hostingView.bounds.height
            )
            modePopover.show(relativeTo: anchorRect, of: hostingView, preferredEdge: .maxY)
        }

        private func toggleSingControlPopover(player: Player) {
            if singPopover.isShown {
                singPopover.performClose(nil)
                return
            }
            guard let hostingView else { return }
            let vc = NSHostingController(rootView: DesktopNowPlayingSingPopover(player: player))
            singPopover.contentSize = NSSize(width: 348, height: 196)
            singPopover.contentViewController = vc
            let anchorRect = NSRect(
                x: max(hostingView.bounds.width - 74, 120),
                y: hostingView.bounds.minY,
                width: 34,
                height: hostingView.bounds.height
            )
            singPopover.show(relativeTo: anchorRect, of: hostingView, preferredEdge: .maxY)
        }

        private func toggleEqualizerPopover(player: Player) {
            if eqPopover.isShown {
                eqPopover.performClose(nil)
                return
            }
            guard let hostingView else { return }
            let vc = NSHostingController(
                rootView: DesktopAudioStudioView(initialTab: .equalizer)
                    .environmentObject(player)
            )
            eqPopover.contentSize = NSSize(width: 428, height: 420)
            eqPopover.contentViewController = vc
            let anchorRect = NSRect(
                x: max(hostingView.bounds.width - 36, 150),
                y: hostingView.bounds.minY,
                width: 34,
                height: hostingView.bounds.height
            )
            eqPopover.show(relativeTo: anchorRect, of: hostingView, preferredEdge: .maxY)
        }
    }
}

private struct DesktopNowPlayingLeadingBarView: View {
    let isPresented: Bool
    let alignment: TitlebarTrafficLightAlignment
    @ObservedObject var catalog: QipaoCatalogController
    @ObservedObject var player: Player
    let close: () -> Void
    let toggleModePopover: () -> Void
    let toggleSingPopover: () -> Void
    let toggleEQPopover: () -> Void
    let refreshStream: () -> Void

    private var activeMode: QipaoSceneModeItem? {
        catalog.sceneModes.first { $0.id == catalog.activeSceneModeID }
    }

    var body: some View {
        let isChorusOn = player.isChorusPreviewMode
        let isTurntableOn = player.isVinylTurntableMode
        let isDanmakuOn = player.isDanmakuEnabled
        PlayerLiquidGlassGroup(spacing: 7) {
            HStack(spacing: 7) {
                DesktopNowPlayingWindowControls(
                    close: close,
                    openMiniPlayer: nil
                )

                Button(action: toggleModePopover) {
                    HStack(spacing: 5.5) {
                        if let iconURL = activeMode?.iconURL {
                            AsyncImage(url: iconURL) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFit()
                                } else {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                            }
                            .frame(width: 13, height: 13)
                        } else {
                            Image(systemName: "waveform")
                                .font(.system(size: 11, weight: .semibold))
                        }

                        Text(activeMode?.localizedTitle ?? tr("个性推荐"))
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .opacity(0.68)
                    }
                    .foregroundStyle(.white)
                    .frame(height: 18)
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        overDarkBackdrop: true,
                        horizontalPadding: 10,
                        verticalPadding: 4
                    )
                )
                .help(tr("切换漫游听歌模式"))

                Button(action: refreshStream) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .rotationEffect(.degrees(catalog.isLoadingStream ? 360 : 0))
                        .animation(
                            catalog.isLoadingStream
                                ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                : .default,
                            value: catalog.isLoadingStream
                        )
                }
                .buttonStyle(PlayerGlassCircleButtonStyle(size: 26, overDarkBackdrop: true))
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
                    HStack(spacing: 4) {
                        Circle()
                            .fill(isChorusOn ? Color(rgb: 0x0D0E11) : .white.opacity(0.45))
                            .frame(width: 5, height: 5)

                        Text(tr("副歌"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(height: 18)
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        isSelected: isChorusOn,
                        overDarkBackdrop: true,
                        horizontalPadding: 9.5,
                        verticalPadding: 4
                    )
                )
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

                // Vinyl Turntable Quick Toggle (`黑胶唱机`)
                if player.activeVideoPlayer == nil && player.current?.isVideoMedia != true {
                    Button {
                        player.isVinylTurntableMode.toggle()
                    } label: {
                        Image(systemName: isTurntableOn ? "opticaldisc.fill" : "opticaldisc")
                            .font(.system(size: 12, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(
                        PlayerGlassCircleButtonStyle(
                            size: 26,
                            isSelected: isTurntableOn,
                            overDarkBackdrop: true
                        )
                    )
                    .help(tr(isTurntableOn ? "切换为经典方形封面" : "开启黑胶唱机模式"))
                }

                // Atmosphere Comment Danmaku Quick Toggle (`气氛弹幕`)
                Button {
                    player.isDanmakuEnabled.toggle()
                    catalog.showToast(player.isDanmakuEnabled ? "已开启气氛弹幕" : "已关闭气氛弹幕")
                } label: {
                    Image(systemName: isDanmakuOn ? "captions.bubble.fill" : "captions.bubble")
                        .font(.system(size: 11.5, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(
                    PlayerGlassCircleButtonStyle(
                        size: 26,
                        isSelected: isDanmakuOn,
                        overDarkBackdrop: true
                    )
                )
                .help(tr(isDanmakuOn ? "关闭气氛弹幕" : "开启气氛弹幕"))

                // Phonetic Ruby Romanization Quick Toggle (`歌词注音 · 拼音 / 罗马音`)
                let lyricSettings = Lyrics.settings
                let isRomaOn = lyricSettings.lyricsRomanizationEnabled
                Button {
                    lyricSettings.lyricsRomanizationEnabled.toggle()
                    catalog.showToast(
                        lyricSettings.lyricsRomanizationEnabled
                            ? "已开启歌词注音（拼音 / 罗马音）"
                            : "已关闭歌词注音"
                    )
                } label: {
                    Text(tr("音"))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .buttonStyle(
                    PlayerGlassCircleButtonStyle(
                        size: 26,
                        isSelected: isRomaOn,
                        overDarkBackdrop: true
                    )
                )
                .help(tr(isRomaOn ? "关闭歌词注音（右键选择显示范围）" : "开启歌词注音（拼音 / 罗马音）"))
                .contextMenu {
                    Toggle(tr("显示歌词注音（拼音 / 罗马音）"), isOn: Binding(
                        get: { lyricSettings.lyricsRomanizationEnabled },
                        set: { lyricSettings.lyricsRomanizationEnabled = $0 }
                    ))
                    Divider()
                    Button {
                        lyricSettings.lyricsRomanizationEnabled = true
                        lyricSettings.lyricsRomanizationDisplayMode = .allLines
                    } label: {
                        HStack {
                            Text(tr("全部歌词行显示注音"))
                            if lyricSettings.lyricsRomanizationDisplayMode == .allLines {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    Button {
                        lyricSettings.lyricsRomanizationEnabled = true
                        lyricSettings.lyricsRomanizationDisplayMode = .focusedLine
                    } label: {
                        HStack {
                            Text(tr("仅当前演唱行显示注音"))
                            if lyricSettings.lyricsRomanizationDisplayMode == .focusedLine {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }

                // Karaoke Vocal Sing Mode (`K歌 · 伴奏消原唱`)
                if player.activeVideoPlayer == nil && player.current?.isVideoMedia != true {
                    let isSingOn = player.isVocalSingActive
                    Button(action: toggleSingPopover) {
                        Image(systemName: isSingOn ? "music.mic" : "mic")
                            .font(.system(size: 11.5, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(
                        PlayerGlassCircleButtonStyle(
                            size: 26,
                            isSelected: isSingOn,
                            overDarkBackdrop: true
                        )
                    )
                    .help(tr("K歌 · 伴奏消原唱"))

                    let isEQOn = player.customEQProfile.isEnabled || player.audioEffect != .off
                    Button(action: toggleEQPopover) {
                        Image(systemName: "slider.vertical.3")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(
                        PlayerGlassCircleButtonStyle(
                            size: 26,
                            isSelected: isEQOn,
                            overDarkBackdrop: true
                        )
                    )
                    .help(tr("自定义 10 段参量均衡器"))
                }
            }
        }
        .padding(.leading, 4)
        .offset(y: alignment.downwardOffset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .opacity(isPresented ? 1 : 0)
        .allowsHitTesting(isPresented)
        .animation(.easeOut(duration: 0.20), value: isPresented)
    }
}

struct DesktopNowPlayingModePopoverView: View {
    @ObservedObject var catalog: QipaoCatalogController
    @ObservedObject var player: Player
    let library: Library
    let dismissPopover: () -> Void

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("切换漫游模式"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                HStack(spacing: 10) {
                    Toggle(tr("视频混排"), isOn: Binding(
                        get: { catalog.feedContentMode == .mix },
                        set: { enabled in
                            let target: QipaoFeedContentMode = enabled ? .mix : .track
                            Task {
                                await catalog.setFeedContentMode(target, player: player, library: library)
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))

                    Toggle(tr("副歌巡航"), isOn: Binding(
                        get: { player.isChorusPreviewMode },
                        set: { player.isChorusPreviewMode = $0 }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
                }
            }

            Divider()

            ScrollView {
                PlayerLiquidGlassGroup(spacing: 8) {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                        spacing: 8
                    ) {
                        modeCell(
                            title: tr("个性推荐"),
                            iconURL: nil,
                            isSelected: catalog.activeSceneModeID == nil
                        ) {
                            dismissPopover()
                            Task { await catalog.clearActiveSceneMode(player: player, library: library) }
                        }

                        ForEach(catalog.sceneModes) { mode in
                            modeCell(
                                title: mode.localizedTitle,
                                iconURL: mode.iconURL,
                                isSelected: catalog.activeSceneModeID == mode.id
                            ) {
                                dismissPopover()
                                Task { await catalog.playSceneMode(mode, player: player, library: library) }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 276)
        }
        .padding(14)
        .frame(width: 352)
    }

    private func modeCell(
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
                        .foregroundStyle(isSelected ? MusicTint.accent : .secondary)
                        .frame(width: 18, height: 18)
                }

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MusicTint.accent)
                }
            }
            .foregroundStyle(isSelected ? MusicTint.accent : .primary)
            .padding(.horizontal, 10)
            .frame(height: 36)
        }
        .buttonStyle(PlayerGlassRoundedTileButtonStyle(cornerRadius: 9, isSelected: isSelected))
    }
}

/// The volume capsule in the titlebar's right slot, also kept permanently attached so `NSTitlebar` height never jumps.
struct DesktopNowPlayingTrailingAccessoryInstaller: NSViewRepresentable {
    let isPresented: Bool
    let isFullScreen: Bool
    let player: Player

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> DesktopNowPlayingAccessoryProbe {
        let probe = DesktopNowPlayingAccessoryProbe()
        probe.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        context.coordinator.update(isPresented: isPresented, isFullScreen: isFullScreen, player: player)
        return probe
    }

    func updateNSView(_ nsView: DesktopNowPlayingAccessoryProbe, context: Context) {
        context.coordinator.update(isPresented: isPresented, isFullScreen: isFullScreen, player: player)
        if !context.coordinator.hasInstalledWindow,
           let liveWindow = DesktopWindowLifetime.liveWindow(nsView.window) {
            context.coordinator.attach(to: liveWindow)
        }
    }

    static func dismantleNSView(_ nsView: DesktopNowPlayingAccessoryProbe,
                                coordinator: Coordinator) {
        nsView.windowDidChange = nil
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        private weak var installedWindow: NSWindow?
        var hasInstalledWindow: Bool { installedWindow != nil }
        private var windowCloseObserver: NSObjectProtocol?
        private var isPresented = false
        private var isFullScreen = false
        private var lastRenderedIsPresented: Bool?
        private var accessoryController: NSTitlebarAccessoryViewController?
        private var hostingView: DesktopTitlebarHostingView<AnyView>?

        func update(isPresented: Bool, isFullScreen: Bool, player: Player) {
            self.isFullScreen = isFullScreen
            let effectivePresented = isPresented && !isFullScreen
            self.isPresented = effectivePresented
            let targetWidth: CGFloat = effectivePresented ? 196 : 1
            if let hostingView, lastRenderedIsPresented == effectivePresented {
                hostingView.isInteractive = effectivePresented
                if abs(hostingView.frame.width - targetWidth) > 0.5 {
                    hostingView.frame.size = NSSize(width: targetWidth, height: 38)
                }
                ensureInstalled()
                return
            }
            lastRenderedIsPresented = effectivePresented
            if let hostingView {
                let root = content(player: player, isPresented: effectivePresented, alignment: hostingView.alignment).eraseToAnyView()
                hostingView.isInteractive = effectivePresented
                hostingView.rootView = root
                if abs(hostingView.frame.width - targetWidth) > 0.5 {
                    hostingView.frame.size = NSSize(width: targetWidth, height: 38)
                }
            } else {
                let view = DesktopTitlebarHostingView(rootView: AnyView(EmptyView()))
                view.rootView = content(player: player, isPresented: effectivePresented, alignment: view.alignment).eraseToAnyView()
                view.sizingOptions = []
                view.isInteractive = effectivePresented
                view.frame = NSRect(x: 0, y: 0, width: targetWidth, height: 38)
                hostingView = view
            }
            ensureInstalled()
        }

        func attach(to window: NSWindow?) {
            let validWindow = DesktopWindowLifetime.liveWindow(window)
            guard installedWindow !== validWindow else {
                ensureInstalled()
                return
            }
            detach()
            guard let validWindow else { return }
            installedWindow = validWindow
            windowCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: validWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.detach()
                }
            }
            ensureInstalled()
        }

        func detach() {
            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
            }
            windowCloseObserver = nil
            accessoryController?.removeFromParent()
            accessoryController = nil
            hostingView = nil
            installedWindow = nil
        }

        private func ensureInstalled() {
            guard let window = installedWindow, let hostingView else { return }
            let isInstalled = accessoryController.map { controller in
                window.titlebarAccessoryViewControllers.contains { $0 === controller }
            } ?? false

            if !isInstalled {
                let controller = NSTitlebarAccessoryViewController()
                controller.layoutAttribute = .right
                controller.view = hostingView
                window.addTitlebarAccessoryViewController(controller)
                accessoryController = controller
            }
        }

        private func content(player: Player, isPresented: Bool, alignment: TitlebarTrafficLightAlignment) -> some View {
            DesktopNowPlayingVolumeControl()
                .environmentObject(player)
                .environment(\.colorScheme, .dark)
                .padding(.trailing, 14)
                .offset(y: alignment.downwardOffset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .opacity(isPresented ? 1 : 0)
                .allowsHitTesting(isPresented)
                .animation(.easeOut(duration: 0.20), value: isPresented)
        }
    }
}

final class DesktopNowPlayingAccessoryProbe: NSView {
    var windowDidChange: ((NSWindow?) -> Void)?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            windowDidChange?(nil)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowDidChange?(DesktopWindowLifetime.liveWindow(window))
    }
}

private extension View {
    func eraseToAnyView() -> AnyView {
        AnyView(self)
    }
}

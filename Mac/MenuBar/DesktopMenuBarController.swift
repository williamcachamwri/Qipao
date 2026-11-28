import AppKit
import Carbon.HIToolbox
import Combine
import Observation
import QishuiCore
import SwiftUI
import TelegramDesignSystem

/// Persistent preferences for Menu Bar Mini Player (`NSStatusItem`) and system-wide Carbon global shortcuts.
@MainActor
@Observable
final class DesktopMenuBarPreferences {
    static let shared = DesktopMenuBarPreferences()

    private static let enabledKey = "qishui.menubar.enabled"
    private static let showTitleKey = "qishui.menubar.showTrackAndArtist"
    private static let globalHotKeysKey = "qishui.hotkeys.enabled"

    var isMenuBarEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isMenuBarEnabled, forKey: Self.enabledKey)
            onChange?()
        }
    }

    var showsSongTitleInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showsSongTitleInMenuBar, forKey: Self.showTitleKey)
            onChange?()
        }
    }

    var isGlobalHotKeysEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isGlobalHotKeysEnabled, forKey: Self.globalHotKeysKey)
            onChange?()
        }
    }

    @ObservationIgnored var onChange: (() -> Void)?

    private init() {
        let defaults = UserDefaults.standard
        self.isMenuBarEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        self.showsSongTitleInMenuBar = defaults.object(forKey: Self.showTitleKey) as? Bool ?? true
        self.isGlobalHotKeysEnabled = defaults.object(forKey: Self.globalHotKeysKey) as? Bool ?? true
    }
}

/// Manages the macOS `NSStatusItem` + transient `NSPopover` mini-player and Carbon `RegisterEventHotKey` global shortcuts.
@MainActor
final class DesktopMenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private weak var appModel: DesktopAppModel?

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private static weak var sharedInstanceForCarbon: DesktopMenuBarController?

    func bind(model: DesktopAppModel) {
        self.appModel = model
        Self.sharedInstanceForCarbon = self

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 316, height: 296)

        DesktopMenuBarPreferences.shared.onChange = { [weak self] in
            self?.syncAll()
        }

        model.player.$current
            .combineLatest(model.player.$isPlaying)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                self?.updateStatusButtonAppearance()
            }
            .store(in: &cancellables)

        syncAll()
    }

    func teardown() {
        unregisterGlobalHotKeys()
        if popover.isShown {
            popover.performClose(nil)
        }
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    func syncAll() {
        let prefs = DesktopMenuBarPreferences.shared
        if prefs.isMenuBarEnabled {
            ensureStatusItem()
            updateStatusButtonAppearance()
        } else {
            if popover.isShown { popover.performClose(nil) }
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
                self.statusItem = nil
            }
        }

        if prefs.isGlobalHotKeysEnabled {
            registerGlobalHotKeysIfNeeded()
        } else {
            unregisterGlobalHotKeys()
        }
    }

    private func ensureStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Self.makeTemplateStatusIcon()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "汽水音乐迷你播放器"
        }
        self.statusItem = item
    }

    private func updateStatusButtonAppearance() {
        guard let button = statusItem?.button, let model = appModel else { return }
        button.image = Self.makeTemplateStatusIcon(isPlaying: model.player.isPlaying)
        button.font = .menuBarFont(ofSize: 12.5)

        if let current = model.player.current {
            let fullTitle = current.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let fullArtist = current.displayPerformer.trimmingCharacters(in: .whitespacesAndNewlines)
            button.toolTip = fullArtist.isEmpty ? fullTitle : "\(fullTitle) — \(fullArtist)"

            if DesktopMenuBarPreferences.shared.showsSongTitleInMenuBar {
                let cleanTitle = Self.stripTrailingHashtags(from: fullTitle)
                let clippedTitle = Self.clip(cleanTitle, limit: 15)
                let clippedArtist = Self.clip(fullArtist, limit: 10)
                if !clippedArtist.isEmpty {
                    button.title = " \(clippedTitle) - \(clippedArtist)"
                } else {
                    button.title = " \(clippedTitle)"
                }
            } else {
                button.title = ""
            }
        } else {
            button.title = ""
            button.toolTip = "汽水音乐迷你播放器"
        }
    }

    private static func stripTrailingHashtags(from raw: String) -> String {
        guard raw.contains("#") else { return raw }
        let prefix = raw.components(separatedBy: "#").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return prefix.isEmpty ? raw : prefix
    }

    private static func clip(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "…"
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let model = appModel else { return }
        let rootView = DesktopMenuBarMiniPlayerView(closePopover: { [weak self] in
            self?.popover.performClose(nil)
        })
        .environment(model)
        .environmentObject(model.session)
        .environmentObject(model.catalog)
        .environmentObject(model.library)
        .environmentObject(model.player)
        .environmentObject(model.lyricsPrefs)
        .environmentObject(model.artwork)

        popover.contentViewController = NSHostingController(rootView: rootView)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Draws a clean 18×18 monochrome template icon (`isTemplate = true`) so macOS adapts it to light/dark menu bars.
    private static func makeTemplateStatusIcon(isPlaying: Bool = false) -> NSImage {
        let symbolName = isPlaying ? "waveform.circle.fill" : "music.note.circle"
        if let sys = NSImage(systemSymbolName: symbolName, accessibilityDescription: "汽水音乐") {
            let config = NSImage.SymbolConfiguration(pointSize: 14.5, weight: .semibold)
            let configured = sys.withSymbolConfiguration(config) ?? sys
            configured.isTemplate = true
            return configured
        }
        let fallback = NSImage(size: NSSize(width: 18, height: 18))
        fallback.isTemplate = true
        return fallback
    }

    // MARK: - Carbon Global Media Hotkeys (`⌃⌥Space`, `⌃⌥→`, `⌃⌥←`, `⌃⌥L`, `⌃⌥D`, `⌃⌥C`)

    private func registerGlobalHotKeysIfNeeded() {
        guard hotKeyRefs.isEmpty else { return }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr, hkID.signature == OSType(0x51534D43) else {
                    return OSStatus(eventNotHandledErr)
                }
                let actionID = hkID.id
                DispatchQueue.main.async {
                    DesktopMenuBarController.sharedInstanceForCarbon?.performHotKey(id: actionID)
                }
                return noErr
            },
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
        guard status == noErr else { return }

        let mods = UInt32(controlKey | optionKey)
        let bindings: [(id: UInt32, keyCode: Int)] = [
            (1, kVK_Space),       // ⌃⌥Space: 播放 / 暂停
            (2, kVK_RightArrow),  // ⌃⌥→: 下一首
            (3, kVK_LeftArrow),   // ⌃⌥←: 上一首
            (4, kVK_ANSI_L),      // ⌃⌥L: 喜欢 / 取消喜欢
            (5, kVK_ANSI_D),      // ⌃⌥D: 桌面歌词开关
            (6, kVK_ANSI_C)       // ⌃⌥C: 跳至副歌
        ]

        for b in bindings {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x51534D43), id: b.id) // "QSMC"
            if RegisterEventHotKey(UInt32(b.keyCode), mods, hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                hotKeyRefs.append(ref)
            }
        }
    }

    private func unregisterGlobalHotKeys() {
        for ref in hotKeyRefs {
            if let ref {
                UnregisterEventHotKey(ref)
            }
        }
        hotKeyRefs.removeAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func performHotKey(id: UInt32) {
        guard let model = appModel else { return }
        switch id {
        case 1:
            model.player.toggle()
        case 2:
            model.player.next()
        case 3:
            model.player.previous()
        case 4:
            if let track = model.player.current {
                model.library.toggleFavorite(track)
                let kept = model.library.isFavorite(track.uniqueId)
                model.catalog.showToast(kept ? "已加入我喜欢的音乐" : "已取消喜欢")
            }
        case 5:
            model.floatingLyrics.toggle()
        case 6:
            model.player.seekToChorus()
        default:
            break
        }
    }
}

// MARK: - Native Menu Bar Popover Mini Player UI

private struct DesktopMenuBarMiniPlayerView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences

    let closePopover: () -> Void

    private var isKept: Bool {
        player.current.map { library.isFavorite($0.uniqueId) } == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Header Track Row
            HStack(spacing: 11) {
                if let track = player.current {
                    DesktopArtworkView(track: track, side: 48, cornerRadius: 8)
                        .frame(width: 48, height: 48)
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .frame(width: 48, height: 48)
                        .overlay {
                            Image(systemName: "music.note")
                                .foregroundStyle(.tertiary)
                        }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(player.current?.displayTitle ?? "暂未播放歌曲")
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)

                        if player.current?.isVIPTrack == true {
                            QishuiTrackVIPBadge()
                        }
                    }
                    Text(player.current?.displayPerformer ?? "点击下方电台开启汽水音乐")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let track = player.current {
                    Button {
                        library.toggleFavorite(track)
                    } label: {
                        Image(systemName: isKept ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isKept ? MusicTint.accent : .secondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help(isKept ? "取消喜欢" : "喜欢")

                    Button {
                        Task { await catalog.dislike(track, player: player) }
                    } label: {
                        Image(systemName: "hand.thumbsdown")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .help("不喜欢此歌曲")
                }

                Button {
                    closePopover()
                    NSApp.activate(ignoringOtherApps: true)
                    for win in NSApp.windows where win.canBecomeMain {
                        win.makeKeyAndOrderFront(nil)
                        break
                    }
                } label: {
                    Image(systemName: "macwindow")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("显示主窗口")
            }

            // 2. Progress & Chorus Bar
            VStack(spacing: 5) {
                GeometryReader { geo in
                    let w = geo.size.width
                    let dur = max(player.duration, 1)
                    let frac = CGFloat(min(max(player.clock.elapsed / dur, 0), 1))

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 4)

                        if let chorus = player.activeChorus, player.duration > 0 {
                            let sFrac = CGFloat(min(max(chorus.start / dur, 0), 1))
                            let lFrac = CGFloat(min(max(chorus.duration / dur, 0.02), 1 - Double(sFrac)))
                            Capsule()
                                .fill(MusicTint.accent.opacity(0.55))
                                .frame(width: max(4, w * lFrac), height: 4)
                                .offset(x: w * sFrac)
                        }

                        Capsule()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: w * frac, height: 4)
                    }
                    .contentShape(.rect)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let target = Double(min(max(value.location.x / max(w, 1), 0), 1)) * dur
                                player.seek(to: target)
                            }
                    )
                }
                .frame(height: 8)

                HStack {
                    Text(clock(player.clock.elapsed))
                    if player.activeChorus != nil {
                        Button("跳至副歌") {
                            player.seekToChorus()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(MusicTint.accent)
                    }
                    Spacer()
                    Text(clock(player.duration))
                }
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.secondary)
            }

            // 3. Transport Row
            HStack {
                Button {
                    player.setShuffled(!player.isShuffled)
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(player.isShuffled ? MusicTint.accent : .secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(!player.hasPrevious)

                Spacer()

                Button {
                    if player.current == nil, let first = catalog.feedTracks.first {
                        player.play(first, in: catalog.feedTracks)
                    } else {
                        player.toggle()
                    }
                } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(!player.hasNext)

                Spacer()

                Button {
                    player.cycleRepeatMode()
                } label: {
                    Image(systemName: player.repeatSystemImage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? Color.secondary : MusicTint.accent)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }

            Divider()

            // 4. Quick Scene Switcher & Desktop Lyrics / Audio Effect Footer
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(catalog.sceneModes.prefix(6)) { mode in
                        let active = catalog.activeSceneModeID == mode.id
                        Button {
                            Task { await catalog.playSceneMode(mode, player: player, library: library) }
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? MusicTint.accent : .primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(
                                    active ? MusicTint.accent.opacity(0.14) : Color.primary.opacity(0.06),
                                    in: .capsule
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                Menu {
                    ForEach(QishuiAudioEffect.allCases) { preset in
                        Button {
                            player.audioEffect = preset
                        } label: {
                            HStack {
                                Text(preset.displayTitle)
                                if player.audioEffect == preset {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(player.audioEffect.displayTitle, systemImage: "waveform.badge.magnifyingglass")
                        .font(.system(size: 11.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Menu {
                    ForEach(QishuiSleepTimerOption.allCases) { opt in
                        Button {
                            player.setSleepTimer(opt)
                        } label: {
                            HStack {
                                Text(opt.displayTitle)
                                if player.sleepTimerOption == opt {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(
                        player.sleepTimerStatusLabel ?? "定时",
                        systemImage: player.sleepTimerOption == .off ? "moon.zzz" : "moon.zzz.fill"
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(player.sleepTimerOption == .off ? Color.secondary : MusicTint.accent)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                Button {
                    model.floatingLyrics.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "captions.bubble")
                        Text("桌面歌词")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(lyricsPrefs.desktopLyricsEnabled ? MusicTint.accent : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 316)
    }

    private func clock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let s = max(Int(time), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

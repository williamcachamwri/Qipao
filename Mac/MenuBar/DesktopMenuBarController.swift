import AppKit
import Carbon.HIToolbox
import Combine
import QipaoLyrics
import Observation
import QipaoCore
import Support
import SwiftUI
import QipaoDesignSystem

/// 全局媒体快捷键动作枚举，可在快捷键设置页自定义。
enum QipaoHotKeyAction: UInt32, CaseIterable, Identifiable, Codable {
    case playPause = 1
    case nextTrack = 2
    case previousTrack = 3
    case toggleLike = 4
    case toggleDesktopLyrics = 5
    case seekToChorus = 6
    case toggleMenuBarLyrics = 7

    var id: UInt32 { rawValue }

    var title: String {
        switch self {
        case .playPause: tr("播放 / 暂停")
        case .nextTrack: tr("下一首")
        case .previousTrack: tr("上一首")
        case .toggleLike: tr("喜欢 / 取消喜欢当前歌曲")
        case .toggleDesktopLyrics: tr("打开 / 关闭桌面歌词")
        case .seekToChorus: tr("跳至副歌高潮段落")
        case .toggleMenuBarLyrics: tr("打开 / 关闭菜单栏歌词")
        }
    }

    var symbol: String {
        switch self {
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.fill"
        case .previousTrack: "backward.fill"
        case .toggleLike: "heart.fill"
        case .toggleDesktopLyrics: "captions.bubble.fill"
        case .seekToChorus: "sparkles"
        case .toggleMenuBarLyrics: "menubar.rectangle"
        }
    }

    var defaultBinding: QipaoHotKeyBinding {
        let ctrlOpt = UInt32(controlKey | optionKey)
        switch self {
        case .playPause:
            return QipaoHotKeyBinding(keyCode: kVK_Space, carbonModifiers: ctrlOpt, isEnabled: true)
        case .nextTrack:
            return QipaoHotKeyBinding(keyCode: kVK_RightArrow, carbonModifiers: ctrlOpt, isEnabled: true)
        case .previousTrack:
            return QipaoHotKeyBinding(keyCode: kVK_LeftArrow, carbonModifiers: ctrlOpt, isEnabled: true)
        case .toggleLike:
            return QipaoHotKeyBinding(keyCode: kVK_ANSI_L, carbonModifiers: ctrlOpt, isEnabled: true)
        case .toggleDesktopLyrics:
            return QipaoHotKeyBinding(keyCode: kVK_ANSI_D, carbonModifiers: ctrlOpt, isEnabled: true)
        case .seekToChorus:
            return QipaoHotKeyBinding(keyCode: kVK_ANSI_C, carbonModifiers: ctrlOpt, isEnabled: true)
        case .toggleMenuBarLyrics:
            return QipaoHotKeyBinding(keyCode: kVK_ANSI_M, carbonModifiers: ctrlOpt, isEnabled: true)
        }
    }
}

struct QipaoHotKeyBinding: Codable, Equatable, Sendable {
    var keyCode: Int
    var carbonModifiers: UInt32
    var isEnabled: Bool

    var displayString: String {
        var parts = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts += "⌘" }
        parts += Self.keyName(for: keyCode)
        return parts
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var out: UInt32 = 0
        if flags.contains(.control) { out |= UInt32(controlKey) }
        if flags.contains(.option) { out |= UInt32(optionKey) }
        if flags.contains(.shift) { out |= UInt32(shiftKey) }
        if flags.contains(.command) { out |= UInt32(cmdKey) }
        return out
    }

    static func keyName(for keyCode: Int) -> String {
        switch keyCode {
        case kVK_Space: return "Space"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Return: return "↩"
        case kVK_Delete: return "⌫"
        case kVK_Tab: return "⇥"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        default: return "Key\(keyCode)"
        }
    }
}

/// 菜单栏迷你播放器、状态栏实时歌词与全局快捷键的持久化偏好设置。
@MainActor
@Observable
final class DesktopMenuBarPreferences {
    static let shared = DesktopMenuBarPreferences()

    private static let enabledKey = "qipao.menubar.enabled"
    private static let showTitleKey = "qipao.menubar.showTrackAndArtist"
    private static let showLyricsKey = "qipao.menubar.showLiveLyrics"
    private static let globalHotKeysKey = "qipao.hotkeys.enabled"
    private static let customBindingsKey = "qipao.hotkeys.customBindings"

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

    var showsLyricsInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showsLyricsInMenuBar, forKey: Self.showLyricsKey)
            onChange?()
        }
    }

    var isGlobalHotKeysEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isGlobalHotKeysEnabled, forKey: Self.globalHotKeysKey)
            onChange?()
        }
    }

    var customBindings: [UInt32: QipaoHotKeyBinding] {
        didSet {
            if let data = try? JSONEncoder().encode(customBindings) {
                UserDefaults.standard.set(data, forKey: Self.customBindingsKey)
            }
            onHotKeyBindingsChanged?()
        }
    }

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onHotKeyBindingsChanged: (() -> Void)?

    private init() {
        let defaults = UserDefaults.standard
        self.isMenuBarEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        self.showsSongTitleInMenuBar = defaults.object(forKey: Self.showTitleKey) as? Bool ?? true
        self.showsLyricsInMenuBar = defaults.object(forKey: Self.showLyricsKey) as? Bool ?? true
        self.isGlobalHotKeysEnabled = defaults.object(forKey: Self.globalHotKeysKey) as? Bool ?? true
        if let data = defaults.data(forKey: Self.customBindingsKey),
           let decoded = try? JSONDecoder().decode([UInt32: QipaoHotKeyBinding].self, from: data) {
            self.customBindings = decoded
        } else {
            self.customBindings = [:]
        }
    }

    func binding(for action: QipaoHotKeyAction) -> QipaoHotKeyBinding {
        customBindings[action.rawValue] ?? action.defaultBinding
    }

    func setBinding(_ binding: QipaoHotKeyBinding, for action: QipaoHotKeyAction) {
        customBindings[action.rawValue] = binding
    }

    func resetDefaultHotKeys() {
        customBindings = [:]
        UserDefaults.standard.removeObject(forKey: Self.customBindingsKey)
        onHotKeyBindingsChanged?()
    }
}

/// 管理顶部状态栏图标、状态栏实时歌词、瞬态迷你播放器弹窗与全局热键。
@MainActor
final class DesktopMenuBarController: NSObject, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private weak var appModel: DesktopAppModel?
    private var lastAppliedTitle: String = "__init__"
    private var lastActiveLyricID: String?
    private var lastMenuBarLyricWindowUpdateUptime: TimeInterval = 0
    private var didInstallStatusIcon = false
    private(set) var isPopoverVisible = false

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private static weak var sharedInstanceForCarbon: DesktopMenuBarController?

    func bind(model: DesktopAppModel) {
        self.appModel = model
        Self.sharedInstanceForCarbon = self

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 404, height: 312)

        DesktopMenuBarPreferences.shared.onChange = { [weak self] in
            self?.syncAll()
        }
        DesktopMenuBarPreferences.shared.onHotKeyBindingsChanged = { [weak self] in
            self?.reloadGlobalHotKeys()
        }

        model.player.$current
            .combineLatest(model.player.$isPlaying, model.lyrics.$lines)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.lastActiveLyricID = nil
                self?.updateStatusButtonAppearance()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .qipaoLanguageDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.lastActiveLyricID = nil
                self?.updateStatusButtonAppearance(force: true)
            }
            .store(in: &cancellables)

        // 仅在播放推进且开启状态栏歌词时按需更新状态栏标题，空闲状态零开销。
        model.player.elapsedSubject
            .sink { [weak self] elapsed in
                guard let self else { return }
                let prefs = DesktopMenuBarPreferences.shared
                guard prefs.isMenuBarEnabled,
                      prefs.showsLyricsInMenuBar,
                      self.appModel?.player.isPlaying == true else {
                    return
                }
                self.updateStatusButtonAppearance(playbackElapsed: elapsed)
            }
            .store(in: &cancellables)

        syncAll()
    }

    func teardown() {
        unregisterGlobalHotKeys()
        if popover.isShown {
            popover.performClose(nil)
        }
        popover.contentViewController = nil
        isPopoverVisible = false
        appModel?.dockPlayer.syncExternalProgressObserverFlag()
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    func syncAll() {
        let prefs = DesktopMenuBarPreferences.shared
        if prefs.isMenuBarEnabled {
            ensureStatusItem()
            updateStatusButtonAppearance(force: true)
        } else {
            if popover.isShown { popover.performClose(nil) }
            popover.contentViewController = nil
            isPopoverVisible = false
            appModel?.dockPlayer.syncExternalProgressObserverFlag()
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
                self.statusItem = nil
            }
            lastAppliedTitle = "__removed__"
            lastActiveLyricID = nil
            didInstallStatusIcon = false
        }

        if prefs.isGlobalHotKeysEnabled {
            registerGlobalHotKeysIfNeeded()
        } else {
            unregisterGlobalHotKeys()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        isPopoverVisible = false
        popover.contentViewController = nil
        appModel?.dockPlayer.syncExternalProgressObserverFlag()
    }

    private func reloadGlobalHotKeys() {
        unregisterGlobalHotKeys()
        if DesktopMenuBarPreferences.shared.isGlobalHotKeysEnabled {
            registerGlobalHotKeysIfNeeded()
        }
    }

    private func ensureStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Self.makeTemplateStatusIcon()
            button.imagePosition = .imageLeading
            button.font = .menuBarFont(ofSize: 12.5)
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = tr("气泡音迷你播放器")
        }
        self.statusItem = item
        lastAppliedTitle = "__created__"
        didInstallStatusIcon = true
    }

    private func updateStatusButtonAppearance(playbackElapsed: TimeInterval? = nil, force: Bool = false) {
        guard let button = statusItem?.button, let model = appModel else { return }
        let isPlaying = model.player.isPlaying
        if force || !didInstallStatusIcon || button.image == nil {
            button.image = Self.makeTemplateStatusIcon()
            didInstallStatusIcon = true
        }

        let prefs = DesktopMenuBarPreferences.shared
        if playbackElapsed != nil, !force, prefs.showsLyricsInMenuBar, isPlaying, !model.lyrics.lines.isEmpty {
            let t = playbackElapsed ?? model.player.elapsed
            if let activeLine = model.lyrics.activeSnapshot(at: t).active,
               activeLine.id == lastActiveLyricID {
                if activeLine.text.count <= 29 {
                    return
                }
                // 长句菜单栏滚动限频至 0.65s，避免 5Hz 变宽标题触发系统 WindowServer 菜单栏重排
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastMenuBarLyricWindowUpdateUptime < 0.65 {
                    return
                }
            }
        }

        let computedTitle: String

        if let current = model.player.current {
            let fullTitle = current.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let fullArtist = current.displayPerformer.trimmingCharacters(in: .whitespacesAndNewlines)
            if force || playbackElapsed == nil {
                button.toolTip = fullArtist.isEmpty ? fullTitle : "\(fullTitle) — \(fullArtist)"
            }

            let t = playbackElapsed ?? model.player.elapsed
            let activeLyricText: String? = {
                guard prefs.showsLyricsInMenuBar, isPlaying, !model.lyrics.lines.isEmpty else {
                    lastActiveLyricID = nil
                    return nil
                }
                let snap = model.lyrics.activeSnapshot(at: t)
                guard let activeLine = snap.active else {
                    lastActiveLyricID = nil
                    return nil
                }
                let raw = activeLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else {
                    lastActiveLyricID = nil
                    return nil
                }
                lastActiveLyricID = activeLine.id
                return Self.menuBarLyricWindow(for: activeLine, rawText: raw, at: t)
            }()

            if let lyricLine = activeLyricText {
                computedTitle = " \(lyricLine)"
            } else if prefs.showsSongTitleInMenuBar {
                let cleanTitle = Self.stripTrailingHashtags(from: fullTitle)
                let clippedTitle = Self.clip(cleanTitle, limit: 22)
                let clippedArtist = Self.clip(fullArtist, limit: 14)
                if !clippedArtist.isEmpty {
                    computedTitle = " \(clippedTitle) - \(clippedArtist)"
                } else {
                    computedTitle = " \(clippedTitle)"
                }
            } else {
                computedTitle = ""
            }
        } else {
            computedTitle = ""
            if force || playbackElapsed == nil {
                button.toolTip = tr("气泡音迷你播放器")
            }
        }

        if force || computedTitle != lastAppliedTitle {
            button.title = computedTitle
            lastAppliedTitle = computedTitle
            lastMenuBarLyricWindowUpdateUptime = ProcessInfo.processInfo.systemUptime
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

    /// 在菜单栏完整展示常规长度歌词，超长行按演唱进度与英文词边界平滑移动窗口。
    private static func menuBarLyricWindow(
        for line: LyricLine,
        rawText: String,
        at playbackTime: TimeInterval
    ) -> String {
        let maxVisualUnits = 58
        if rawText.count <= maxVisualUnits / 2 {
            return rawText
        }
        let chars = Array(rawText)
        var prefixUnits: [Int] = [0]
        prefixUnits.reserveCapacity(chars.count + 1)
        var running = 0
        for ch in chars {
            let isWide = ch.unicodeScalars.contains { $0.value >= 0x2E80 }
            running += isWide ? 2 : 1
            prefixUnits.append(running)
        }
        guard running > maxVisualUnits else {
            return rawText
        }

        // 根据逐字时间戳或整行时长计算当前已唱比例。
        let progress: Double = {
            if !line.syllables.isEmpty {
                var sungChars: Double = 0
                var totalChars: Double = 0
                for syl in line.syllables {
                    let wLen = Double(max(syl.text.count, 1))
                    totalChars += wLen
                    if playbackTime >= syl.endTime {
                        sungChars += wLen
                    } else if playbackTime > syl.startTime {
                        let span = max(0.05, syl.endTime - syl.startTime)
                        let frac = min(max((playbackTime - syl.startTime) / span, 0), 1)
                        sungChars += wLen * frac
                    }
                }
                if totalChars > 0 {
                    return min(max(sungChars / totalChars, 0), 1)
                }
            }
            if let dur = line.duration, dur > 0 {
                return min(max((playbackTime - line.time) / dur, 0), 1)
            }
            return min(max((playbackTime - line.time) / 4.2, 0), 1)
        }()

        let targetCenterUnit = Int((Double(running) * progress).rounded())
        let startUnit = min(max(targetCenterUnit - maxVisualUnits / 2, 0), running - maxVisualUnits)
        let endUnit = startUnit + maxVisualUnits

        var startIdx = prefixUnits.firstIndex(where: { $0 >= startUnit }) ?? 0
        var endIdx = prefixUnits.lastIndex(where: { $0 <= endUnit }) ?? chars.count

        // 西文字符边界自动对齐空白，避免半个单词被截断。
        if startIdx > 0, startIdx < chars.count, chars[startIdx].isASCII && !chars[startIdx].isWhitespace {
            while startIdx > 0 && !chars[startIdx - 1].isWhitespace && (prefixUnits[endIdx] - prefixUnits[startIdx - 1]) <= maxVisualUnits + 6 {
                startIdx -= 1
            }
        }
        if endIdx < chars.count, endIdx > startIdx, chars[endIdx - 1].isASCII && !chars[endIdx].isWhitespace {
            while endIdx < chars.count && !chars[endIdx].isWhitespace && (prefixUnits[endIdx + 1] - prefixUnits[startIdx]) <= maxVisualUnits + 6 {
                endIdx += 1
            }
        }

        let sliced = String(chars[startIdx..<max(startIdx, endIdx)]).trimmingCharacters(in: .whitespaces)
        return sliced.isEmpty ? rawText : sliced
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let model = appModel else { return }
        isPopoverVisible = true
        model.dockPlayer.syncExternalProgressObserverFlag()

        let rootView = DesktopMenuBarMiniPlayerView(closePopover: { [weak self] in
            self?.popover.performClose(nil)
        })
        .environment(\.locale, AppLocalization.shared.language.locale)
        .environment(model)
        .environmentObject(model.session)
        .environmentObject(model.catalog)
        .environmentObject(model.library)
        .environmentObject(model.player)
        .environmentObject(model.lyricsPrefs)
        .environmentObject(model.artwork)

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: 404, height: 312)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// 缓存状态栏单色矢量模板图标，自适应浅色与深色系统菜单栏。
    private static let cachedTemplateStatusIcon: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            let s: CGFloat = 15.2 / 680.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: 9.0 + (x - 492.0) * s, y: 9.0 + (y - 518.0) * s)
            }

            let cx: CGFloat = 488.0
            let cy: CGFloat = 640.0
            let r: CGFloat = 216.0
            let rHole: CGFloat = 56.0

            let path = CGMutablePath()
            // 绘制黑胶音符外轮廓路径
            path.move(to: pt(420.0, 180.0))
            path.addLine(to: pt(586.0, 180.0))
            path.addLine(to: pt(694.75, 615.0))
            path.addLine(to: pt(820.0, 615.0))
            path.addLine(to: pt(582.0, 680.0))
            path.addLine(to: pt(700.26, 680.0))

            let center = pt(cx, cy)
            let radius = r * s
            let aRightBot = atan2(680.0 - cy, 700.26 - cx)
            let aLeftBot  = atan2(650.0 - cy, 272.23 - cx)
            path.addArc(center: center, radius: radius, startAngle: aRightBot, endAngle: aLeftBot, clockwise: false)

            path.addLine(to: pt(164.0, 650.0))
            path.addLine(to: pt(408.0, 585.0))
            path.addLine(to: pt(279.12, 585.0))

            let aLeftTop = atan2(585.0 - cy, 279.12 - cx)
            let aStemTop = atan2(424.13 - cy, 481.03 - cx)
            path.addArc(center: center, radius: radius, startAngle: aLeftTop, endAngle: aStemTop, clockwise: false)
            path.closeSubpath()

            // 绘制中心黑胶圆孔镂空
            path.addEllipse(in: CGRect(
                x: center.x - rHole * s,
                y: center.y - rHole * s,
                width: rHole * 2 * s,
                height: rHole * 2 * s
            ))

            // 绘制右上角音符尾旗
            path.move(to: pt(614.0, 180.0))
            path.addLine(to: pt(750.0, 180.0))
            path.addLine(to: pt(790.0, 340.0))
            path.addLine(to: pt(654.0, 340.0))
            path.closeSubpath()

            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = tr("气泡音")
        return img
    }()

    private static func makeTemplateStatusIcon() -> NSImage {
        cachedTemplateStatusIcon
    }

    // MARK: - 全局媒体热键注册与分发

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

        let prefs = DesktopMenuBarPreferences.shared
        for action in QipaoHotKeyAction.allCases {
            let binding = prefs.binding(for: action)
            guard binding.isEnabled else { continue }
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x51534D43), id: action.rawValue) // 全局热键签名标识
            if RegisterEventHotKey(
                UInt32(binding.keyCode),
                binding.carbonModifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &ref
            ) == noErr {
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
        guard let model = appModel, let action = QipaoHotKeyAction(rawValue: id) else { return }
        switch action {
        case .playPause:
            model.player.toggle()
        case .nextTrack:
            model.player.next()
        case .previousTrack:
            model.player.previous()
        case .toggleLike:
            if let track = model.player.current {
                model.library.toggleFavorite(track)
                let kept = model.library.isFavorite(track.uniqueId)
                model.catalog.showToast(kept ? "已加入我喜欢的音乐" : "已取消喜欢")
            }
        case .toggleDesktopLyrics:
            model.floatingLyrics.toggle()
        case .seekToChorus:
            model.player.seekToChorus()
        case .toggleMenuBarLyrics:
            let prefs = DesktopMenuBarPreferences.shared
            prefs.showsLyricsInMenuBar.toggle()
            model.catalog.showToast(prefs.showsLyricsInMenuBar ? "已开启菜单栏歌词" : "已关闭菜单栏歌词")
        }
    }
}

// MARK: - 菜单栏迷你播放器弹窗视图

private struct DesktopMenuBarMiniPlayerView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let closePopover: () -> Void

    @State private var heartBounceCount = 0

    private var isKept: Bool {
        player.current.map { library.isFavorite($0.uniqueId) } == true
    }

    var body: some View {
        @Bindable var mbPrefs = model.menuBarPrefs

        VStack(alignment: .leading, spacing: 14) {
            // 顶部封面与曲目信息栏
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
                        Text(player.current?.displayTitle ?? tr("暂未播放歌曲"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)

                        if player.current != nil {
                            QipaoPlayingWaveformView(isPlaying: player.isPlaying, height: 11)
                        }

                        if player.current?.isVIPTrack == true {
                            QipaoTrackVIPBadge()
                        }
                    }
                    Text(player.current?.displayPerformer ?? tr("点击下方电台开启汽水音乐"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                QipaoGlassCluster(spacing: 5) {
                    HStack(spacing: 5) {
                        if let track = player.current {
                            Button {
                                if !reduceMotion { heartBounceCount += 1 }
                                library.toggleFavorite(track)
                            } label: {
                                Image(systemName: isKept ? "heart.fill" : "heart")
                                    .font(.system(size: 12, weight: .semibold))
                                    .symbolEffect(.bounce, options: .speed(1.3), value: heartBounceCount)
                            }
                            .buttonStyle(
                                QipaoGlassCircleButtonStyle(
                                    size: 28,
                                    tint: isKept ? MusicTint.accent : nil,
                                    isSelected: isKept,
                                    showsShadow: false
                                )
                            )
                            .help(tr(isKept ? "取消喜欢" : "喜欢"))

                            Button {
                                Task { await catalog.dislike(track, player: player) }
                            } label: {
                                Image(systemName: "hand.thumbsdown")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .buttonStyle(QipaoGlassCircleButtonStyle(size: 28, showsShadow: false))
                            .help(tr("不喜欢此歌曲"))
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
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(QipaoGlassCircleButtonStyle(size: 28, showsShadow: false))
                        .help(tr("显示主窗口"))
                    }
                }
            }

            // 独立叶子进度与副歌跳转区
            MenuBarPopoverProgressSection(player: player, reduceMotion: reduceMotion)

            // 播放控制按钮簇
            QipaoGlassCluster(spacing: 10) {
                HStack {
                    Button {
                        player.setShuffled(!player.isShuffled)
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(
                        QipaoGlassCircleButtonStyle(
                            size: 30,
                            tint: player.isShuffled ? MusicTint.accent : nil,
                            isSelected: player.isShuffled,
                            showsShadow: false
                        )
                    )

                    Spacer()

                    Button {
                        player.previous()
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .buttonStyle(QipaoGlassCircleButtonStyle(size: 34, showsShadow: false))
                    .disabled(!player.hasPrevious)

                    Spacer()

                    Button {
                        if player.current == nil, let first = catalog.feedTracks.first {
                            player.play(first, in: catalog.feedTracks)
                        } else {
                            player.toggle()
                        }
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .offset(x: player.isPlaying ? 0 : 1)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(
                        QipaoCodaPrimaryPlayButtonStyle(
                            minWidth: 68,
                            height: 36,
                            horizontalPadding: 18
                        )
                    )

                    Spacer()

                    Button {
                        player.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .buttonStyle(QipaoGlassCircleButtonStyle(size: 34, showsShadow: false))
                    .disabled(!player.hasNext)

                    Spacer()

                    Button {
                        player.cycleRepeatMode()
                    } label: {
                        Image(systemName: player.repeatSystemImage)
                            .font(.system(size: 12, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(
                        QipaoGlassCircleButtonStyle(
                            size: 30,
                            tint: player.repeatMode == .off ? nil : MusicTint.accent,
                            isSelected: player.repeatMode != .off,
                            showsShadow: false
                        )
                    )
                }
            }

            Divider()

            // 听歌场景快捷切换与歌词开关底栏
            ScrollView(.horizontal, showsIndicators: false) {
                QipaoGlassCluster(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(catalog.sceneModes.prefix(6)) { mode in
                            let active = catalog.activeSceneModeID == mode.id
                            Button {
                                Task { await catalog.playSceneMode(mode, player: player, library: library) }
                            } label: {
                                Text(mode.localizedTitle)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(
                                QipaoGlassChipButtonStyle(
                                    isSelected: active,
                                    tint: MusicTint.accent,
                                    horizontalPadding: 10,
                                    verticalPadding: 4.5
                                )
                            )
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Menu {
                    ForEach(QipaoAudioEffect.allCases) { preset in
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
                        .font(.system(size: 11))
                        .lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: true, vertical: false)

                Menu {
                    ForEach(QipaoSleepTimerOption.allCases) { opt in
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
                        player.sleepTimerStatusLabel ?? tr("定时"),
                        systemImage: player.sleepTimerOption == .off ? "moon.zzz" : "moon.zzz.fill"
                    )
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .foregroundStyle(player.sleepTimerOption == .off ? Color.secondary : MusicTint.accent)
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 6)

                QipaoGlassCluster(spacing: 5) {
                    HStack(spacing: 5) {
                        Button {
                            mbPrefs.showsLyricsInMenuBar.toggle()
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "menubar.rectangle")
                                Text(tr("状态栏词"))
                                    .lineLimit(1)
                            }
                            .font(.system(size: 10.5, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(
                            QipaoGlassChipButtonStyle(
                                isSelected: mbPrefs.showsLyricsInMenuBar,
                                tint: MusicTint.accent,
                                horizontalPadding: 8,
                                verticalPadding: 4
                            )
                        )
                        .help(tr("在顶部状态栏实时显示当前歌词（⌃⌥M）"))

                        Button {
                            model.floatingLyrics.toggle()
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "captions.bubble")
                                Text(tr("桌面词"))
                                    .lineLimit(1)
                            }
                            .font(.system(size: 10.5, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(
                            QipaoGlassChipButtonStyle(
                                isSelected: lyricsPrefs.desktopLyricsEnabled,
                                tint: MusicTint.accent,
                                horizontalPadding: 8,
                                verticalPadding: 4
                            )
                        )
                        .help(tr("打开或关闭悬浮桌面歌词"))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(width: 372)
        .padding(16)
        .frame(width: 404)
    }
}

/// 隔离菜单栏弹窗播放进度条与计时叶子视图，避免高频进度刷新重绘整个弹窗。
private struct MenuBarPopoverProgressSection: View {
    @ObservedObject var player: Player
    let reduceMotion: Bool
    @State private var isProgressHovered = false

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                let w = geo.size.width
                let dur = max(player.duration, 1)
                let frac = CGFloat(min(max(player.clock.elapsed / dur, 0), 1))
                let barHeight: CGFloat = isProgressHovered ? 7 : 4.5

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(height: barHeight)

                    if let chorus = player.effectiveChorus, player.duration > 0 {
                        let sFrac = CGFloat(min(max(chorus.start / dur, 0), 1))
                        let lFrac = CGFloat(min(max(chorus.duration / dur, 0.02), 1 - Double(sFrac)))
                        Capsule()
                            .fill(MusicTint.accent.opacity(0.55))
                            .frame(width: max(4, w * lFrac), height: barHeight)
                            .offset(x: w * sFrac)
                    }

                    Capsule()
                        .fill(Color.primary.opacity(0.88))
                        .frame(width: w * frac, height: barHeight)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .onHover { hovering in
                    withAnimation(QipaoGlassMotion.resolve(QipaoGlassMotion.hoverSpring, reduceMotion: reduceMotion)) {
                        isProgressHovered = hovering
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let target = Double(min(max(value.location.x / max(w, 1), 0), 1)) * dur
                            player.seek(to: target)
                        }
                )
            }
            .frame(height: 10)

            HStack {
                Text(formatClock(player.clock.elapsed))
                    .contentTransition(.numericText())
                if player.activeChorus != nil {
                    Button {
                        player.seekToChorus()
                    } label: {
                        Text(tr("跳至副歌"))
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(
                        QipaoGlassChipButtonStyle(
                            isSelected: false,
                            tint: MusicTint.accent,
                            horizontalPadding: 7,
                            verticalPadding: 2
                        )
                    )
                }
                Spacer()
                Text(formatClock(player.duration))
                    .contentTransition(.numericText())
            }
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func formatClock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let s = max(Int(time), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

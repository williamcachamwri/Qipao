import AppKit
import Support

@MainActor
final class DesktopAppDelegate: NSObject, NSApplicationDelegate {
    let model = DesktopAppModel()
    private var languageObserver: NSObjectProtocol?
    private var menuActiveObserver: NSObjectProtocol?
    private var menuTrackingObserver: NSObjectProtocol?
    private var signalSources: [DispatchSourceSignal] = []
    private var isCompletingTermination = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        localizeMainMenu()
        DispatchQueue.main.async { [weak self] in
            self?.localizeMainMenu()
        }

        languageObserver = NotificationCenter.default.addObserver(
            forName: .qipaoLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.localizeMainMenu()
                DispatchQueue.main.async { [weak self] in
                    self?.localizeMainMenu()
                }
            }
        }

        menuActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.localizeMainMenu()
            }
        }

        // Fires right as the user clicks the Menu Bar so lazy AppKit items (`Window`, `Edit`, `View`, `Help`)
        // are 100% localized & sanitized before the dropdown renders on screen.
        menuTrackingObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.localizeMainMenu()
            }
        }

        installTerminationSignalHandlers()
    }

    private func installTerminationSignalHandlers() {
        guard signalSources.isEmpty else { return }
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    OutputDeviceMonitor.restoreBaselineSampleRates()
                    self?.model.dockPlayer.teardownOnQuit()
                    Darwin.exit(0)
                }
            }
            src.resume()
            signalSources.append(src)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for win in NSApp.windows where win.canBecomeMain {
                if win.isMiniaturized {
                    win.deminiaturize(nil)
                }
                win.makeKeyAndOrderFront(nil)
                return false
            }
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isCompletingTermination, model.dockPlayerPrefs.isEnabled else {
            return .terminateNow
        }
        isCompletingTermination = true
        model.dockPlayer.animateOutAndRestoreDockIconForQuit {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        for token in [languageObserver, menuActiveObserver, menuTrackingObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(token)
        }
        OutputDeviceMonitor.restoreBaselineSampleRates()
        model.dockPlayer.teardownOnQuit()
        model.menuBar.teardown()
        model.floatingLyrics.hide()
        model.session.shutdown()
    }

    /// Dynamically localizes standard AppKit Menu Bar headers (`Qipao`/`气泡音`, `Edit`, `View`, `Window`, `Help`)
    /// and every submenu item while hiding unlocalized OS-injected clutter (`AutoFill`, `Move & Resize`, Beta Feedback).
    func localizeMainMenu() {
        guard let mainMenu = NSApp.mainMenu else { return }
        let appTitle = "气泡音"
        let lang = AppLocalization.shared.language

        for (index, topItem) in mainMenu.items.enumerated() {
            guard let submenu = topItem.submenu else { continue }

            // 1. Application Menu (Always `气泡音`, verbs localized to active language)
            if index == 0 {
                topItem.title = appTitle
                submenu.title = appTitle
                for sub in submenu.items {
                    if sub.submenu === NSApp.servicesMenu {
                        sub.isHidden = true
                        continue
                    }
                    switch sub.action {
                    case #selector(NSApplication.hide(_:)):
                        sub.title = lang == .en ? "Hide 气泡音" : (lang == .zhHant ? "隱藏 气泡音" : "隐藏 气泡音")
                    case #selector(NSApplication.hideOtherApplications(_:)):
                        sub.title = tr("隐藏其他")
                    case #selector(NSApplication.unhideAllApplications(_:)):
                        sub.title = tr("全部显示")
                    case #selector(NSApplication.terminate(_:)):
                        sub.title = lang == .en ? "Quit 气泡音" : (lang == .zhHant ? "結束 气泡音" : "退出 气泡音")
                    default:
                        break
                    }
                }
                Self.sanitizeMenuSeparators(in: submenu)
                continue
            }

            let rawTitle = topItem.title

            // IMPORTANT: Check `windowsMenu` and `helpMenu` BEFORE `View` because macOS 15/26 Window Tiling
            // places full-screen tile items inside `NSApp.windowsMenu`!
            let isWindowMenu = (submenu === NSApp.windowsMenu) || ["Window", "窗口", "視窗"].contains(rawTitle)
            let isHelpMenu = (submenu === NSApp.helpMenu) || ["Help", "帮助", "輔助說明"].contains(rawTitle)
            let isEditMenu = !isWindowMenu && !isHelpMenu && (
                ["Edit", "编辑", "編輯"].contains(rawTitle)
                || submenu.items.contains(where: { $0.action == #selector(NSText.copy(_:)) })
            )
            let isViewMenu = !isWindowMenu && !isHelpMenu && !isEditMenu && (
                ["View", "显示", "顯示"].contains(rawTitle)
                || submenu.items.contains(where: { $0.action == #selector(NSWindow.toggleFullScreen(_:)) })
            )

            if isEditMenu {
                let localized = tr("编辑")
                topItem.title = localized
                submenu.title = localized
                let allowedSelectors: Set<Selector> = [
                    Selector(("undo:")),
                    Selector(("redo:")),
                    #selector(NSText.cut(_:)),
                    #selector(NSText.copy(_:)),
                    #selector(NSText.paste(_:)),
                    #selector(NSText.delete(_:)),
                    #selector(NSText.selectAll(_:))
                ]
                for sub in submenu.items where !sub.isSeparatorItem {
                    if let action = sub.action, allowedSelectors.contains(action) {
                        sub.isHidden = false
                        switch action {
                        case Selector(("undo:")): sub.title = tr("撤销")
                        case Selector(("redo:")): sub.title = tr("重做")
                        case #selector(NSText.cut(_:)): sub.title = tr("剪切")
                        case #selector(NSText.copy(_:)): sub.title = tr("拷贝")
                        case #selector(NSText.paste(_:)): sub.title = tr("粘贴")
                        case #selector(NSText.delete(_:)): sub.title = tr("删除")
                        case #selector(NSText.selectAll(_:)): sub.title = tr("全选")
                        default: break
                        }
                    } else {
                        // Hide OS-injected `AutoFill`, `Writing Tools`, `Start Dictation…`, `Emoji & Symbols`
                        sub.isHidden = true
                    }
                }
                Self.sanitizeMenuSeparators(in: submenu)
            } else if isViewMenu {
                // Single unified `Window` menu already holds window sizing; hide redundant 1-item AppKit `View` menu
                // OR keep it only if it has custom items. Since `Controls` and `Browse` already hold all app views
                // (`Lyrics`, `Comments`, `Queue`, `Search`, `For You`, `Discover`), hiding the redundant 1-item
                // system `View` menu eliminates the confusing extra menu while keeping `⌘⌃F` Full Screen inside `Window`!
                topItem.isHidden = true
            } else if isWindowMenu {
                topItem.isHidden = false
                let localized = tr("窗口")
                topItem.title = localized
                submenu.title = localized
                for sub in submenu.items where !sub.isSeparatorItem {
                    let t = sub.title
                    if sub.hasSubmenu {
                        // Hide OS-language `Move & Resize` / `Full Screen Tile` submenus
                        sub.isHidden = true
                        continue
                    }
                    switch sub.action {
                    case #selector(NSWindow.performClose(_:)):
                        sub.isHidden = false
                        sub.title = sub.isAlternate ? tr("关闭全部窗口") : tr("关闭窗口")
                    case #selector(NSWindow.performMiniaturize(_:)):
                        sub.isHidden = false
                        sub.title = sub.isAlternate ? tr("全部最小化") : tr("最小化")
                    case #selector(NSWindow.performZoom(_:)):
                        sub.isHidden = false
                        sub.title = sub.isAlternate ? tr("全部缩放") : tr("缩放")
                    case #selector(NSWindow.toggleFullScreen(_:)):
                        sub.isHidden = false
                        let inFS = NSApp.keyWindow?.styleMask.contains(.fullScreen) == true
                        sub.title = tr(inFS ? "退出全屏幕" : "进入全屏幕")
                    case #selector(NSApplication.arrangeInFront(_:)):
                        sub.isHidden = false
                        sub.title = sub.isAlternate ? tr("排列在前面") : tr("前置全部窗口")
                    default:
                        if ["Close All", "关闭全部", "關閉全部"].contains(t) {
                            sub.title = tr("关闭全部窗口")
                        } else if ["Minimize All", "全部最小化"].contains(t) {
                            sub.title = tr("全部最小化")
                        } else if ["Zoom All", "全部缩放", "全部縮放"].contains(t) {
                            sub.title = tr("全部缩放")
                        } else if ["Fill", "填充", "填滿"].contains(t) {
                            sub.title = tr("填充窗口")
                        } else if ["Center", "居中", "置中"].contains(t) {
                            sub.title = tr("居中窗口")
                        } else if ["Arrange in Front", "排列在前面", "排列於最前"].contains(t) {
                            sub.title = tr("排列在前面")
                        } else if t.contains("Remove Window") || t.contains("从窗口组") || t.contains("從視窗群組") || t.contains("Tab") || t.contains("标签页") {
                            sub.isHidden = true
                        } else if ["Qipao", "气泡音", "氣泡音", "Qipao", "汽水音乐", "汽水音樂"].contains(t) {
                            sub.title = appTitle
                        }
                    }
                }
                // Ensure `Enter Full Screen` (`⌃⌘F`) is available directly inside `Window` if not already present
                if !submenu.items.contains(where: { !$0.isHidden && $0.action == #selector(NSWindow.toggleFullScreen(_:)) }) {
                    let inFS = NSApp.keyWindow?.styleMask.contains(.fullScreen) == true
                    let fsItem = NSMenuItem(
                        title: tr(inFS ? "退出全屏幕" : "进入全屏幕"),
                        action: #selector(NSWindow.toggleFullScreen(_:)),
                        keyEquivalent: "f"
                    )
                    fsItem.keyEquivalentModifierMask = [.command, .control]
                    let insertIndex = min(6, submenu.items.count)
                    submenu.insertItem(fsItem, at: insertIndex)
                }
                Self.sanitizeMenuSeparators(in: submenu)
            } else if isHelpMenu {
                let localized = tr("帮助")
                topItem.title = localized
                submenu.title = localized
                for sub in submenu.items where !sub.isSeparatorItem {
                    if sub.title.contains("Feedback to Apple") || sub.title.contains("向 Apple 发送") || sub.title.contains("傳送回饋") {
                        sub.isHidden = true
                    }
                }
                Self.sanitizeMenuSeparators(in: submenu)
            }
        }

        for window in NSApp.windows where window.canBecomeMain {
            if ["Qipao", "气泡音", "氣泡音", "Qipao", "汽水音乐", "汽水音樂"].contains(window.title) {
                window.title = appTitle
            }
        }
    }

    /// Hides leading, trailing, or consecutive duplicate `NSMenuItem.separator()` items after pruning OS clutter.
    private static func sanitizeMenuSeparators(in menu: NSMenu) {
        var sawVisibleContent = false
        var lastVisibleSeparator: NSMenuItem?

        for item in menu.items {
            if item.isSeparatorItem {
                if !sawVisibleContent || lastVisibleSeparator != nil {
                    item.isHidden = true
                } else {
                    item.isHidden = false
                    lastVisibleSeparator = item
                }
            } else if !item.isHidden {
                sawVisibleContent = true
                lastVisibleSeparator = nil
            }
        }
        if let trailingSep = lastVisibleSeparator {
            trailingSep.isHidden = true
        }
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let playing = model.player.current != nil
        let favourited = model.player.current.map { model.library.isFavorite($0.uniqueId) } == true

        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(item(
            model.player.isPlaying ? "暂停" : "播放",
            action: #selector(togglePlayback),
            enabled: playing
        ))
        menu.addItem(item(
            "上一首",
            action: #selector(playPrevious),
            enabled: model.player.hasPrevious
        ))
        menu.addItem(item(
            "下一首",
            action: #selector(playNext),
            enabled: model.player.hasNext
        ))
        menu.addItem(item(
            favourited ? "取消喜欢" : "喜欢",
            action: #selector(toggleFavourite),
            enabled: playing
        ))

        menu.addItem(.separator())

        let desktopLyricsItem = item(
            "桌面歌词",
            action: #selector(toggleDesktopLyrics),
            enabled: true
        )
        desktopLyricsItem.state = model.lyricsPrefs.desktopLyricsEnabled ? .on : .off
        menu.addItem(desktopLyricsItem)

        if model.lyricsPrefs.desktopLyricsEnabled {
            let lockItem = item(
                model.lyricsPrefs.desktopLyricsLocked ? "解锁桌面歌词" : "锁定桌面歌词",
                action: #selector(toggleDesktopLyricsLock),
                enabled: true
            )
            menu.addItem(lockItem)
        }

        let dockMiniItem = item(
            "程序坞内嵌播放器",
            action: #selector(toggleDockMiniPlayer),
            enabled: true
        )
        dockMiniItem.state = model.dockPlayerPrefs.isEnabled ? .on : .off
        menu.addItem(dockMiniItem)

        menu.addItem(.separator())

        let repeatItem = item(
            "循环播放",
            action: #selector(cycleRepeatMode),
            enabled: playing
        )
        repeatItem.state = model.player.repeatMode == .off ? .off : .on
        menu.addItem(repeatItem)

        let shuffleItem = item(
            "随机播放",
            action: #selector(toggleShuffle),
            enabled: playing
        )
        shuffleItem.state = model.player.isShuffled ? .on : .off
        menu.addItem(shuffleItem)

        return menu
    }

    private func item(_ title: String, action: Selector, enabled: Bool) -> NSMenuItem {
        let menuItem = NSMenuItem(title: tr(title), action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.isEnabled = enabled
        return menuItem
    }

    @objc private func togglePlayback() { model.player.toggle() }
    @objc private func playPrevious() { model.player.previous() }
    @objc private func playNext() { model.player.next() }

    @objc private func toggleFavourite() {
        guard let track = model.player.current else { return }
        model.library.toggleFavorite(track)
    }

    @objc private func toggleDesktopLyrics() {
        model.floatingLyrics.toggle()
    }

    @objc private func toggleDesktopLyricsLock() {
        model.floatingLyrics.setLocked(!model.lyricsPrefs.desktopLyricsLocked)
    }

    @objc private func toggleDockMiniPlayer() {
        model.dockPlayer.toggle()
    }

    @objc private func cycleRepeatMode() { model.player.cycleRepeatMode() }

    @objc private func toggleShuffle() {
        model.player.setShuffled(!model.player.isShuffled)
    }
}

import AppKit
import Support

@MainActor
final class DesktopAppDelegate: NSObject, NSApplicationDelegate {
    let model = DesktopAppModel()
    private var languageObserver: NSObjectProtocol?
    private var menuUpdateObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        localizeMainMenu()
        DispatchQueue.main.async { [weak self] in
            self?.localizeMainMenu()
        }

        languageObserver = NotificationCenter.default.addObserver(
            forName: .qishuiLanguageDidChange,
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

        menuUpdateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.localizeMainMenu()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
        if let menuUpdateObserver {
            NotificationCenter.default.removeObserver(menuUpdateObserver)
        }
        model.menuBar.teardown()
        model.floatingLyrics.hide()
        model.session.shutdown()
    }

    /// Dynamically localizes standard AppKit Menu Bar headers (`Qipao`/`气泡音`, `Edit`, `View`, `Window`, `Help`)
    /// and standard selector-driven submenu items whenever `AppLocalization.shared.language` changes.
    func localizeMainMenu() {
        guard let mainMenu = NSApp.mainMenu else { return }
        let appTitle = tr("气泡音")

        for (index, topItem) in mainMenu.items.enumerated() {
            guard let submenu = topItem.submenu else { continue }

            if index == 0 {
                topItem.title = appTitle
                submenu.title = appTitle
                for sub in submenu.items {
                    switch sub.action {
                    case #selector(NSApplication.hide(_:)):
                        sub.title = tr("隐藏气泡音")
                    case #selector(NSApplication.hideOtherApplications(_:)):
                        sub.title = tr("隐藏其他")
                    case #selector(NSApplication.unhideAllApplications(_:)):
                        sub.title = tr("全部显示")
                    case #selector(NSApplication.terminate(_:)):
                        sub.title = tr("退出气泡音")
                    default:
                        if sub.submenu === NSApp.servicesMenu {
                            sub.title = tr("服务")
                            sub.submenu?.title = tr("服务")
                        }
                    }
                }
                continue
            }

            let rawTitle = topItem.title
            let isEditMenu = ["Edit", "编辑", "編輯"].contains(rawTitle)
                || submenu.items.contains(where: { $0.action == #selector(NSText.copy(_:)) })
            let isViewMenu = ["View", "显示", "顯示"].contains(rawTitle)
                || submenu.items.contains(where: { $0.action == #selector(NSWindow.toggleFullScreen(_:)) })
            let isWindowMenu = submenu === NSApp.windowsMenu || ["Window", "窗口", "視窗"].contains(rawTitle)
            let isHelpMenu = submenu === NSApp.helpMenu || ["Help", "帮助", "輔助說明"].contains(rawTitle)

            if isEditMenu {
                let localized = tr("编辑")
                topItem.title = localized
                submenu.title = localized
                for sub in submenu.items {
                    switch sub.action {
                    case Selector(("undo:")): sub.title = tr("撤销")
                    case Selector(("redo:")): sub.title = tr("重做")
                    case #selector(NSText.cut(_:)): sub.title = tr("剪切")
                    case #selector(NSText.copy(_:)): sub.title = tr("拷贝")
                    case #selector(NSText.paste(_:)): sub.title = tr("粘贴")
                    case #selector(NSText.delete(_:)): sub.title = tr("删除")
                    case #selector(NSText.selectAll(_:)): sub.title = tr("全选")
                    case #selector(NSApplication.orderFrontCharacterPalette(_:)): sub.title = tr("表情与符号")
                    default: break
                    }
                }
            } else if isViewMenu {
                let localized = tr("显示")
                topItem.title = localized
                submenu.title = localized
                for sub in submenu.items where sub.action == #selector(NSWindow.toggleFullScreen(_:)) {
                    let inFS = NSApp.keyWindow?.styleMask.contains(.fullScreen) == true
                    sub.title = tr(inFS ? "退出全屏幕" : "进入全屏幕")
                }
            } else if isWindowMenu {
                let localized = tr("窗口")
                topItem.title = localized
                submenu.title = localized
                for sub in submenu.items {
                    switch sub.action {
                    case #selector(NSWindow.performClose(_:)): sub.title = tr("关闭窗口")
                    case #selector(NSWindow.performMiniaturize(_:)): sub.title = tr("最小化")
                    case #selector(NSWindow.performZoom(_:)): sub.title = tr("缩放")
                    case #selector(NSApplication.arrangeInFront(_:)): sub.title = tr("前置全部窗口")
                    default: break
                    }
                }
            } else if isHelpMenu {
                let localized = tr("帮助")
                topItem.title = localized
                submenu.title = localized
            }
        }

        for window in NSApp.windows where window.canBecomeMain {
            if ["Qipao", "气泡音", "氣泡音", "Qishui Music", "汽水音乐", "汽水音樂"].contains(window.title) {
                window.title = appTitle
            }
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

    @objc private func cycleRepeatMode() { model.player.cycleRepeatMode() }

    @objc private func toggleShuffle() {
        model.player.setShuffled(!model.player.isShuffled)
    }
}

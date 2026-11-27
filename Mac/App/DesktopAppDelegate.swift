import AppKit

@MainActor
final class DesktopAppDelegate: NSObject, NSApplicationDelegate {
    let model = DesktopAppModel()

    func applicationWillTerminate(_ notification: Notification) {
        model.floatingLyrics.hide()
        model.session.shutdown()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let playing = model.player.current != nil
        let favourited = model.player.current.map { model.library.isFavorite($0.uniqueId) } == true

        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(item(
            localized(model.player.isPlaying ? "Tạm dừng" : "Phát"),
            action: #selector(togglePlayback),
            enabled: playing
        ))
        menu.addItem(item(
            localized("Bài trước"),
            action: #selector(playPrevious),
            enabled: model.player.hasPrevious
        ))
        menu.addItem(item(
            localized("Bài tiếp theo"),
            action: #selector(playNext),
            enabled: model.player.hasNext
        ))
        menu.addItem(item(
            localized(favourited ? "Bỏ yêu thích" : "Yêu thích"),
            action: #selector(toggleFavourite),
            enabled: playing
        ))

        menu.addItem(.separator())

        let desktopLyricsItem = item(
            localized("Lời bài hát trên màn hình"),
            action: #selector(toggleDesktopLyrics),
            enabled: true
        )
        desktopLyricsItem.state = model.lyricsPrefs.desktopLyricsEnabled ? .on : .off
        menu.addItem(desktopLyricsItem)

        if model.lyricsPrefs.desktopLyricsEnabled {
            let lockItem = item(
                localized(model.lyricsPrefs.desktopLyricsLocked ? "Mở khoá lời bài hát nổi" : "Khoá xuyên chuột lời nổi"),
                action: #selector(toggleDesktopLyricsLock),
                enabled: true
            )
            menu.addItem(lockItem)
        }

        menu.addItem(.separator())

        let repeatItem = item(
            localized("Lặp lại"),
            action: #selector(cycleRepeatMode),
            enabled: playing
        )
        repeatItem.state = model.player.repeatMode == .off ? .off : .on
        menu.addItem(repeatItem)

        let shuffleItem = item(
            localized("Phát ngẫu nhiên"),
            action: #selector(toggleShuffle),
            enabled: playing
        )
        shuffleItem.state = model.player.isShuffled ? .on : .off
        menu.addItem(shuffleItem)

        return menu
    }

    private func item(_ title: String, action: Selector, enabled: Bool) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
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

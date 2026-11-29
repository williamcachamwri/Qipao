import AppKit
import SwiftUI
import TelegramDesignSystem

/// Always-on-top, non-activating `NSPanel` controller modeled directly on Qipao's `desktopLyrics` window:
/// joins all macOS Spaces & full-screen apps, supports click-through lock (`ignoresMouseEvents`), and remembers screen frame.
@MainActor
final class DesktopFloatingLyricsController {
    private var panel: FloatingLyricsPanel?
    private weak var player: Player?
    private weak var lyrics: Lyrics?
    private weak var prefs: LyricsPreferences?
    private var frameObserver: NSObjectProtocol?

    private static let frameDefaultsKey = "qipao.desktopLyrics.frame"

    func bind(player: Player, lyrics: Lyrics, prefs: LyricsPreferences) {
        self.player = player
        self.lyrics = lyrics
        self.prefs = prefs
    }

    func toggle() {
        guard let prefs else { return }
        prefs.desktopLyricsEnabled.toggle()
        syncVisibility()
    }

    func setLocked(_ locked: Bool) {
        guard let prefs else { return }
        prefs.desktopLyricsLocked = locked
        panel?.ignoresMouseEvents = locked
    }

    func syncVisibility() {
        guard let prefs else { return }
        if prefs.desktopLyricsEnabled {
            show()
        } else {
            hide()
        }
    }

    func show() {
        guard let player, let lyrics, let prefs else { return }
        if let existing = panel {
            existing.ignoresMouseEvents = prefs.desktopLyricsLocked
            existing.orderFrontRegardless()
            return
        }

        let initialRect = restoredFrame()
        let created = FloatingLyricsPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        created.isMovableByWindowBackground = true
        created.minSize = NSSize(width: QipaoDesktopLyricsTokens.minWidth, height: 92)
        created.maxSize = NSSize(width: QipaoDesktopLyricsTokens.maxWidth, height: 220)
        created.ignoresMouseEvents = prefs.desktopLyricsLocked

        let rootView = DesktopFloatingLyricsView(
            onClose: { [weak self] in
                self?.prefs?.desktopLyricsEnabled = false
                self?.hide()
            },
            onToggleLock: { [weak self] in
                guard let self, let prefs = self.prefs else { return }
                self.setLocked(!prefs.desktopLyricsLocked)
            }
        )
        .environmentObject(player)
        .environmentObject(lyrics)
        .environmentObject(prefs)

        let hv = NSHostingView(rootView: rootView)
        hv.sizingOptions = []
        created.contentView = hv
        created.orderFrontRegardless()
        self.panel = created

        frameObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: created,
            queue: .main
        ) { [weak created] _ in
            MainActor.assumeIsolated {
                guard let frame = created?.frame else { return }
                UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.frameDefaultsKey)
            }
        }
    }

    func hide() {
        if let frameObserver {
            NotificationCenter.default.removeObserver(frameObserver)
            self.frameObserver = nil
        }
        panel?.orderOut(nil)
        panel = nil
    }

    private func restoredFrame() -> NSRect {
        if let saved = UserDefaults.standard.string(forKey: Self.frameDefaultsKey) {
            let rect = NSRectFromString(saved)
            if rect.width >= QipaoDesktopLyricsTokens.minWidth, rect.height >= 80 {
                return rect
            }
        }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = QipaoDesktopLyricsTokens.defaultWidth
        let height = QipaoDesktopLyricsTokens.defaultHeight
        let x = screen.midX - width / 2
        let y = screen.minY + 44
        return NSRect(x: x, y: y, width: width, height: height)
    }
}

private final class FloatingLyricsPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

import AppKit
import Observation
import SwiftUI
import TelegramDesignSystem

/// 桌面悬浮歌词面板可见性状态，用于在遮挡或息屏时暂停逐帧刷新。
@MainActor
@Observable
final class FloatingLyricsVisibilityState {
    var isVisible = false
}

/// 置顶非激活桌面悬浮歌词面板控制器，支持跨空间显示、鼠标穿透锁定与位置记忆。
@MainActor
final class DesktopFloatingLyricsController {
    let visibilityState = FloatingLyricsVisibilityState()
    private var panel: FloatingLyricsPanel?
    private weak var player: Player?
    private weak var lyrics: Lyrics?
    private weak var prefs: LyricsPreferences?
    private var panelObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var frameSaveTask: Task<Void, Never>?
    private var pendingSavedFrame: NSRect?
    private var areScreensAsleep = false

    private static let frameDefaultsKey = "qipao.desktopLyrics.frame"

    func bind(player: Player, lyrics: Lyrics, prefs: LyricsPreferences) {
        self.player = player
        self.lyrics = lyrics
        self.prefs = prefs
        installWorkspaceObserversIfNeeded()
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
        installWorkspaceObserversIfNeeded()
        if let existing = panel {
            existing.ignoresMouseEvents = prefs.desktopLyricsLocked
            existing.orderFrontRegardless()
            updateVisibilityFlag()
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
            visibilityState: visibilityState,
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
        updateVisibilityFlag()

        let moveObs = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: created,
            queue: .main
        ) { [weak self, weak created] _ in
            MainActor.assumeIsolated {
                guard let self, let frame = created?.frame else { return }
                self.scheduleFrameSave(frame)
            }
        }
        let resizeObs = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: created,
            queue: .main
        ) { [weak self, weak created] _ in
            MainActor.assumeIsolated {
                guard let self, let frame = created?.frame else { return }
                self.scheduleFrameSave(frame)
            }
        }
        let occlusionObs = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: created,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateVisibilityFlag()
            }
        }
        panelObservers = [moveObs, resizeObs, occlusionObs]
    }

    func hide() {
        frameSaveTask?.cancel()
        frameSaveTask = nil
        if let pendingSavedFrame {
            UserDefaults.standard.set(NSStringFromRect(pendingSavedFrame), forKey: Self.frameDefaultsKey)
            self.pendingSavedFrame = nil
        }
        for obs in panelObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        panelObservers.removeAll()
        visibilityState.isVisible = false
        panel?.contentView = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func installWorkspaceObserversIfNeeded() {
        guard workspaceObservers.isEmpty else { return }
        let sleepObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.areScreensAsleep = true
                self?.updateVisibilityFlag()
            }
        }
        let wakeObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.areScreensAsleep = false
                self?.updateVisibilityFlag()
            }
        }
        workspaceObservers = [sleepObs, wakeObs]
    }

    private func updateVisibilityFlag() {
        let visible = !areScreensAsleep
            && panel != nil
            && (panel?.occlusionState.contains(.visible) ?? false)
        if visibilityState.isVisible != visible {
            visibilityState.isVisible = visible
        }
    }

    private func scheduleFrameSave(_ frame: NSRect) {
        pendingSavedFrame = frame
        frameSaveTask?.cancel()
        frameSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, let pending = self.pendingSavedFrame else { return }
            UserDefaults.standard.set(NSStringFromRect(pending), forKey: Self.frameDefaultsKey)
            self.pendingSavedFrame = nil
        }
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

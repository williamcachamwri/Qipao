import AppKit

@MainActor
final class DesktopPlayerToolbarController {
    private static weak var activeController: DesktopPlayerToolbarController?

    private weak var window: NSWindow?
    private var transparentToolbarWindows: [ToolbarWindowAppearance] = []
    private var transparentTitlebarViews: [TitlebarViewAppearance] = []
    private var windowUpdateObserver: NSObjectProtocol?
    private var windowCloseObserver: NSObjectProtocol?
    private var willEnterFSObserver: NSObjectProtocol?
    private var didEnterFSObserver: NSObjectProtocol?
    private var willExitFSObserver: NSObjectProtocol?
    private var didExitFSObserver: NSObjectProtocol?
    private var isPlayerPresented = false
    private var isApplyingChange = false
    private var isTransitioningFullScreen = false

    /// 立即退出全屏模式并清理残留的全屏过渡遮罩窗口。
    static func requestCleanExitFullScreen() {
        activeController?.prepareForFullScreenExit()
        let targetWin: NSWindow? = {
            if let win = activeController?.window {
                return win
            }
            if let fsWin = NSApp.windows.first(where: { $0.parent == nil && $0.styleMask.contains(.fullScreen) }) {
                return fsWin
            }
            return NSApp.mainWindow
        }()
        guard let targetWin, targetWin.styleMask.contains(.fullScreen) else {
            sweepOrphanedFullScreenOverlayWindows()
            return
        }
        targetWin.toggleFullScreen(nil)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            if !targetWin.styleMask.contains(.fullScreen) {
                sweepOrphanedFullScreenOverlayWindows()
            }
        }
    }

    static func sweepOrphanedFullScreenOverlayWindows() {
        let anyWindowStillFullScreen = NSApp.windows.contains {
            $0.parent == nil && $0.styleMask.contains(.fullScreen)
        }
        guard !anyWindowStillFullScreen else { return }
        for win in NSApp.windows {
            let clsName = NSStringFromClass(type(of: win))
            if clsName.contains("FullScreenTransitionOverlayWindow") {
                win.ignoresMouseEvents = true
                win.alphaValue = 0
                win.orderOut(nil)
            }
        }
    }

    func update(isPlayerPresented: Bool) {
        guard self.isPlayerPresented != isPlayerPresented else { return }
        self.isPlayerPresented = isPlayerPresented
        updateFullScreenToolbarObserverState()
        synchronize()
        if isPlayerPresented, window?.styleMask.contains(.fullScreen) == true {
            scheduleDeferredFullScreenSync()
        }
    }

    func attach(to window: NSWindow?) {
        let validWindow = DesktopWindowLifetime.liveWindow(window)
        guard self.window !== validWindow else {
            synchronize()
            return
        }
        detach()
        guard let validWindow else { return }
        self.window = validWindow
        Self.activeController = self

        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: validWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.detach()
            }
        }
        willEnterFSObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willEnterFullScreenNotification,
            object: validWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isTransitioningFullScreen = true
                self.updateFullScreenToolbarObserverState()
                if self.isPlayerPresented, let win = self.window {
                    self.makeFullScreenToolbarChromeTransparent(in: win)
                }
            }
        }
        didEnterFSObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEnterFullScreenNotification,
            object: validWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isTransitioningFullScreen = false
                self.updateFullScreenToolbarObserverState()
                self.synchronize()
                self.scheduleDeferredFullScreenSync()
            }
        }
        willExitFSObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willExitFullScreenNotification,
            object: validWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.prepareForFullScreenExit()
            }
        }
        didExitFSObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: validWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isTransitioningFullScreen = false
                self.updateFullScreenToolbarObserverState()
                self.restoreToolbarWindows()
                if let win = self.window {
                    if win.toolbar?.isVisible == false {
                        win.toolbar?.isVisible = true
                    }
                    win.makeKeyAndOrderFront(nil)
                }
                Self.sweepOrphanedFullScreenOverlayWindows()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    Self.sweepOrphanedFullScreenOverlayWindows()
                }
            }
        }
        updateFullScreenToolbarObserverState()
        synchronize()
    }

    /// 仅在全屏正在播放态按需监听工具栏子窗口刷新，消除常规窗口的高频事件回环。
    private func updateFullScreenToolbarObserverState() {
        let shouldObserve = isPlayerPresented
            && (isTransitioningFullScreen || window?.styleMask.contains(.fullScreen) == true)

        if shouldObserve {
            guard windowUpdateObserver == nil else { return }
            windowUpdateObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didUpdateNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                nonisolated(unsafe) let carried = notification
                MainActor.assumeIsolated {
                    guard let self,
                          !self.isTransitioningFullScreen,
                          let window = self.window,
                          let updatedWindow = carried.object as? NSWindow,
                          updatedWindow !== window else {
                        return
                    }
                    guard updatedWindow.alphaValue > 0 || !updatedWindow.ignoresMouseEvents else {
                        return
                    }
                    let cls = NSStringFromClass(type(of: updatedWindow))
                    guard updatedWindow.parent === window
                            || cls.contains("ToolbarFullScreenWindow") else {
                        return
                    }
                    self.synchronize()
                }
            }
        } else if let windowUpdateObserver {
            NotificationCenter.default.removeObserver(windowUpdateObserver)
            self.windowUpdateObserver = nil
        }
    }

    func detach() {
        for obs in [windowCloseObserver, willEnterFSObserver, didEnterFSObserver, willExitFSObserver, didExitFSObserver, windowUpdateObserver] {
            if let obs { NotificationCenter.default.removeObserver(obs) }
        }
        windowCloseObserver = nil
        willEnterFSObserver = nil
        didEnterFSObserver = nil
        willExitFSObserver = nil
        didExitFSObserver = nil
        windowUpdateObserver = nil
        isTransitioningFullScreen = false
        restoreToolbarWindows()
        if Self.activeController === self {
            Self.activeController = nil
        }
        window = nil
    }

    private func scheduleDeferredFullScreenSync() {
        Task { @MainActor [weak self] in
            for delayMs in [60, 180] {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard let self, !self.isTransitioningFullScreen else { return }
                self.synchronize()
            }
        }
    }

    private func prepareForFullScreenExit() {
        isTransitioningFullScreen = true
        updateFullScreenToolbarObserverState()
        // 退出全屏动画开始前先恢复窗口内标题栏子视图可见性。
        restoreTitlebarViews()
    }

    private func synchronize() {
        guard let window, !isApplyingChange, !isTransitioningFullScreen else { return }
        isApplyingChange = true
        defer { isApplyingChange = false }

        let fullScreen = window.styleMask.contains(.fullScreen)
        if window.titlebarSeparatorStyle != .none {
            window.titlebarSeparatorStyle = .none
        }
        if !fullScreen, window.toolbar?.isVisible == false {
            window.toolbar?.isVisible = true
        }

        if isPlayerPresented, fullScreen {
            makeFullScreenToolbarChromeTransparent(in: window)
        } else {
            restoreToolbarWindows()
        }
    }

    private func makeFullScreenToolbarChromeTransparent(in window: NSWindow) {
        let winFrame = window.frame
        let maxBarHeight = max(NSStatusBar.system.thickness * 5, 120)

        // 隐藏全屏工具栏宿主窗口及顶部分栏工具栏子窗口。
        var candidates: [NSWindow] = window.childWindows ?? []
        for appWin in NSApp.windows where !candidates.contains(where: { $0 === appWin }) {
            let cls = NSStringFromClass(type(of: appWin))
            if cls.contains("ToolbarFullScreenWindow") {
                candidates.append(appWin)
            }
        }

        for candidate in candidates {
            guard candidate !== window,
                  DesktopWindowLifetime.liveWindow(candidate) != nil else {
                continue
            }
            let cls = NSStringFromClass(type(of: candidate))
            if cls.contains("StatusBar") || cls.contains("DockEmbeddedPanel") || cls.contains("Popover") {
                continue
            }

            let frame = candidate.frame
            let isToolbarFSWindow = cls.contains("ToolbarFullScreenWindow")
            let isTopBarChild = (candidate.parent === window)
                && frame.height <= maxBarHeight
                && frame.width >= 120
                && abs(frame.maxY - winFrame.maxY) <= maxBarHeight

            guard isToolbarFSWindow || isTopBarChild else { continue }

            if !transparentToolbarWindows.contains(where: { $0.window === candidate }) {
                transparentToolbarWindows.append(ToolbarWindowAppearance(
                    window: candidate,
                    windowAlphaValue: candidate.alphaValue,
                    contentView: candidate.contentView,
                    contentAlphaValue: candidate.contentView?.alphaValue ?? 1.0,
                    ignoresMouseEvents: candidate.ignoresMouseEvents
                ))
            }
            if candidate.alphaValue != 0 {
                candidate.alphaValue = 0
            }
            if let cv = candidate.contentView, cv.alphaValue != 0 {
                cv.alphaValue = 0
            }
            if !candidate.ignoresMouseEvents {
                candidate.ignoresMouseEvents = true
            }
        }

        // 同步隐藏全屏正在播放期间窗口框架内的标题栏容器视图。
        if let themeFrame = window.contentView?.superview {
            for subview in themeFrame.subviews where subview !== window.contentView {
                let subCls = NSStringFromClass(type(of: subview))
                guard subCls.contains("Titlebar") || subCls.contains("Toolbar") else { continue }
                if !transparentTitlebarViews.contains(where: { $0.view === subview }) {
                    transparentTitlebarViews.append(TitlebarViewAppearance(
                        view: subview,
                        alphaValue: subview.alphaValue
                    ))
                }
                if subview.alphaValue != 0 {
                    subview.alphaValue = 0
                }
            }
        }
    }

    private func restoreTitlebarViews() {
        for item in transparentTitlebarViews {
            item.view?.alphaValue = item.alphaValue
        }
        transparentTitlebarViews.removeAll()
    }

    private func restoreToolbarWindows() {
        restoreTitlebarViews()
        for appearance in transparentToolbarWindows {
            appearance.window?.alphaValue = appearance.windowAlphaValue
            appearance.contentView?.alphaValue = appearance.contentAlphaValue
            appearance.window?.ignoresMouseEvents = appearance.ignoresMouseEvents
        }
        transparentToolbarWindows.removeAll()
    }

    private struct ToolbarWindowAppearance {
        weak var window: NSWindow?
        let windowAlphaValue: CGFloat
        weak var contentView: NSView?
        let contentAlphaValue: CGFloat
        let ignoresMouseEvents: Bool
    }

    private struct TitlebarViewAppearance {
        weak var view: NSView?
        let alphaValue: CGFloat
    }
}

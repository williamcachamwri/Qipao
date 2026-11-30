import AppKit
import SwiftUI

@MainActor
enum DesktopWindowLifetime {
    /// Returns `candidate` only when it is actively registered in `NSApplication.shared.windows` and not mid-teardown.
    /// Prevents `objc_initWeak` (`Cannot form weak reference to instance of class NSWindow`) when SwiftUI runs
    /// `updateNSView` during `-[NSWindow dealloc]` (`FirstResponderObserver.observeValue` -> `NSHostingView.focusDidChange`).
    static func liveWindow(_ candidate: NSWindow?) -> NSWindow? {
        guard let candidate,
              let app = NSApp,
              app.windows.contains(where: { $0 === candidate }) else {
            return nil
        }
        return candidate
    }
}

enum DesktopMainWindowMetrics {
    /// Minimum window frame matching Screenshot 4 (`1085 × 651` pt) — window cannot shrink below this horizontally or vertically.
    static let minimumWindowWidth: CGFloat = 1_085
    static let minimumWindowHeight: CGFloat = 651
    static let minimumContentWidth: CGFloat = 1_085
    static let minimumContentHeight: CGFloat = 613
    /// Floating Coda × Apple Music Liquid Glass sidebar metrics.
    static let sidebarDefaultWidth: CGFloat = 228
    static let sidebarMinimumWidth: CGFloat = 212
    static let sidebarMaximumWidth: CGFloat = 284
    static let sidebarOuterInset: CGFloat = 8
    static let sidebarWindowTopInset: CGFloat = 38
    static let sidebarFullScreenTopInset: CGFloat = 10
    static let sidebarCornerRadius: CGFloat = 20
    /// Music 1.6.6 grows the ordinary window by exactly 258 points before
    /// mounting the lyrics/up-next inspector.
    static let playerSidePanelWidth: CGFloat = 258
    static let presentationDuration: TimeInterval = 0.34
    static let presentationAnimation: Animation = .spring(
        response: 0.34,
        dampingFraction: 0.86
    )

    static func minimumWindowWidth(
        isPlayerSidePanelPresented: Bool
    ) -> CGFloat {
        minimumWindowWidth
            + (isPlayerSidePanelPresented ? playerSidePanelWidth : 0)
    }

    static func minimumContentWidth(
        isPlayerSidePanelPresented: Bool
    ) -> CGFloat {
        minimumContentWidth
            + (isPlayerSidePanelPresented ? playerSidePanelWidth : 0)
    }
}

/// Keeps the main page width stable while the player side panel is presented.
///
/// SwiftUI's inspector consumes space inside the current window. Apple Music
/// instead grows its window first, then presents the panel in the newly added
/// trailing area. The probe coordinates the native window frame and reports
/// full-screen transitions; the panel and its background remain SwiftUI-owned.
struct DesktopMainWindowConfiguration: NSViewRepresentable {
    let isPlayerSidePanelPresented: Bool
    let isPlayerPresented: Bool
    @Binding var isFullScreen: Bool
    @Binding var isOccluded: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isFullScreen: $isFullScreen, isOccluded: $isOccluded)
    }

    func makeNSView(context: Context) -> DesktopMainWindowProbe {
        let probe = DesktopMainWindowProbe()
        probe.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        context.coordinator.update(
            isPlayerSidePanelPresented: isPlayerSidePanelPresented,
            isPlayerPresented: isPlayerPresented
        )
        return probe
    }

    func updateNSView(
        _ nsView: DesktopMainWindowProbe,
        context: Context
    ) {
        context.coordinator.update(
            isPlayerSidePanelPresented: isPlayerSidePanelPresented,
            isPlayerPresented: isPlayerPresented
        )
        if !context.coordinator.hasInstalledWindow,
           let liveWindow = DesktopWindowLifetime.liveWindow(nsView.window) {
            context.coordinator.attach(to: liveWindow)
        }
    }

    static func dismantleNSView(
        _ nsView: DesktopMainWindowProbe,
        coordinator: Coordinator
    ) {
        nsView.windowDidChange = nil
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        private weak var installedWindow: NSWindow?
        var hasInstalledWindow: Bool { installedWindow != nil }
        private var requestedPresentation = false
        private var appliedPresentation = false
        private var presentationFrameAdjustment: FrameAdjustment?
        private var isApplyingPresentationChange = false
        private var isFullScreen: Binding<Bool>
        private var isOccluded: Binding<Bool>
        private var fullScreenObservers: [NSObjectProtocol] = []
        private let playerToolbar = DesktopPlayerToolbarController()

        init(isFullScreen: Binding<Bool>, isOccluded: Binding<Bool>) {
            self.isFullScreen = isFullScreen
            self.isOccluded = isOccluded
        }

        func update(
            isPlayerSidePanelPresented: Bool,
            isPlayerPresented: Bool
        ) {
            requestedPresentation = isPlayerSidePanelPresented
            playerToolbar.update(isPlayerPresented: isPlayerPresented)
            applyPresentationChangeIfNeeded()
        }

        func attach(to window: NSWindow?) {
            let validWindow = DesktopWindowLifetime.liveWindow(window)
            guard installedWindow !== validWindow else {
                applyPresentationChangeIfNeeded()
                return
            }

            detach()
            guard let validWindow else { return }
            installedWindow = validWindow
            validWindow.titlebarSeparatorStyle = .none
            validWindow.isMovableByWindowBackground = false
            playerToolbar.attach(to: validWindow)
            observeFullScreenChanges()
            applyPresentationChangeIfNeeded()
            applyMinimumContentSize()
        }

        func detach() {
            playerToolbar.detach()
            for observer in fullScreenObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            fullScreenObservers.removeAll()
            installedWindow = nil
            appliedPresentation = false
            presentationFrameAdjustment = nil
        }

        private func observeFullScreenChanges() {
            guard let window = installedWindow else { return }
            let willExitToken = NotificationCenter.default.addObserver(
                forName: NSWindow.willExitFullScreenNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.isFullScreen.wrappedValue == true {
                        self?.isFullScreen.wrappedValue = false
                    }
                }
            }
            let fsTokens = [
                NSWindow.didEnterFullScreenNotification,
                NSWindow.didExitFullScreenNotification,
            ].map { name in
                NotificationCenter.default.addObserver(
                    forName: name,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.publishFullScreenState()
                    }
                }
            }
            let occlusionToken = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.publishOcclusionState()
                }
            }
            let closeToken = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.detach()
                }
            }
            fullScreenObservers = [willExitToken] + fsTokens + [occlusionToken, closeToken]
            publishFullScreenState()
            publishOcclusionState()
        }

        private func publishFullScreenState() {
            // The initial attachment can occur inside a SwiftUI view update.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let full = self.installedWindow?.styleMask.contains(.fullScreen) == true
                if self.isFullScreen.wrappedValue != full {
                    self.isFullScreen.wrappedValue = full
                }
            }
        }

        private func publishOcclusionState() {
            guard let window = installedWindow else { return }
            let occluded = !window.occlusionState.contains(.visible)
            if isOccluded.wrappedValue != occluded {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let win = self.installedWindow else { return }
                    let latest = !win.occlusionState.contains(.visible)
                    if self.isOccluded.wrappedValue != latest {
                        self.isOccluded.wrappedValue = latest
                    }
                }
            }
        }

        private func applyPresentationChangeIfNeeded() {
            guard let window = installedWindow else { return }
            guard !isApplyingPresentationChange else { return }

            isApplyingPresentationChange = true
            defer { isApplyingPresentationChange = false }

            guard appliedPresentation != requestedPresentation else {
                if !requestedPresentation {
                    contractIfNeeded(window)
                }
                applyMinimumContentSize()
                return
            }

            let wasPresented = appliedPresentation
            // `setFrame` performs layout synchronously. Commit the logical
            // state first so a reentrant SwiftUI update cannot apply the same
            // expansion or contraction for a second time.
            appliedPresentation = requestedPresentation

            if requestedPresentation {
                expandIfNeeded(window)
            } else if wasPresented {
                // Release the expanded minimum before removing the width
                // that was added for the panel.
                applyMinimumContentSize()
                contractIfNeeded(window)
            }
            applyMinimumContentSize()
        }

        private func expandIfNeeded(_ window: NSWindow) {
            let initialFrame = window.frame

            guard !window.styleMask.contains(.fullScreen) else { return }

            var targetFrame = initialFrame
            let requestedWidth = initialFrame.width
                + DesktopMainWindowMetrics.playerSidePanelWidth

            if let visibleFrame = window.screen?.visibleFrame {
                targetFrame.size.width = min(
                    requestedWidth,
                    max(initialFrame.width, visibleFrame.width)
                )

                if targetFrame.maxX > visibleFrame.maxX {
                    targetFrame.origin.x -= targetFrame.maxX
                        - visibleFrame.maxX
                }
                targetFrame.origin.x = max(
                    targetFrame.origin.x,
                    visibleFrame.minX
                )
            } else {
                targetFrame.size.width = requestedWidth
            }

            presentationFrameAdjustment = FrameAdjustment(
                originX: targetFrame.origin.x - initialFrame.origin.x,
                width: targetFrame.width - initialFrame.width
            )
            setFrame(targetFrame, on: window)
        }

        private func contractIfNeeded(_ window: NSWindow) {
            guard let adjustment = presentationFrameAdjustment else { return }
            guard !window.styleMask.contains(.fullScreen) else { return }

            var targetFrame = window.frame
            targetFrame.origin.x -= adjustment.originX
            targetFrame.size.width -= adjustment.width
            targetFrame.size.width = max(
                targetFrame.width,
                DesktopMainWindowMetrics.minimumWindowWidth
            )
            targetFrame.size.height = max(
                targetFrame.height,
                DesktopMainWindowMetrics.minimumWindowHeight
            )

            // Clear the adjustment before `setFrame` starts a synchronous
            // layout pass. This prevents the collapsed frame from being
            // treated as another pending contraction during reentry.
            presentationFrameAdjustment = nil
            setFrame(targetFrame, on: window)
        }

        private func applyMinimumContentSize() {
            guard let window = installedWindow else { return }

            let requestedWinWidth = DesktopMainWindowMetrics.minimumWindowWidth(
                isPlayerSidePanelPresented: requestedPresentation
            )
            let availableWinWidth = window.screen?.visibleFrame.width ?? requestedWinWidth
            let availableWinHeight = window.screen?.visibleFrame.height ?? DesktopMainWindowMetrics.minimumWindowHeight

            let minWinWidth = min(requestedWinWidth, availableWinWidth)
            let minWinHeight = min(DesktopMainWindowMetrics.minimumWindowHeight, availableWinHeight)
            let minWinSize = NSSize(width: minWinWidth, height: minWinHeight)

            if window.minSize != minWinSize {
                window.minSize = minWinSize
            }

            let minContentRect = window.contentRect(forFrameRect: NSRect(origin: .zero, size: minWinSize))
            let minContentSize = NSSize(
                width: max(minContentRect.width, minWinWidth),
                height: max(minContentRect.height, DesktopMainWindowMetrics.minimumContentHeight)
            )
            if window.contentMinSize != minContentSize {
                window.contentMinSize = minContentSize
            }

            if !window.styleMask.contains(.fullScreen) {
                var clampedFrame = window.frame
                var needsResize = false
                if clampedFrame.width < minWinWidth - 0.5 {
                    clampedFrame.size.width = minWinWidth
                    needsResize = true
                }
                if clampedFrame.height < minWinHeight - 0.5 {
                    let deltaH = minWinHeight - clampedFrame.height
                    clampedFrame.origin.y -= deltaH
                    clampedFrame.size.height = minWinHeight
                    needsResize = true
                }
                if needsResize {
                    setFrame(clampedFrame, on: window)
                }
            }
        }

        private func setFrame(_ frame: NSRect, on window: NSWindow) {
            guard frame != window.frame else { return }
            window.setFrame(frame, display: true)
        }

        private struct FrameAdjustment {
            let originX: CGFloat
            let width: CGFloat
        }

    }
}

final class DesktopMainWindowProbe: NSView {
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

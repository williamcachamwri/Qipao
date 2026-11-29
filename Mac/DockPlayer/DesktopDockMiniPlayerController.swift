import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import QipaoCore
import Support
import SwiftUI

/// Non-activating borderless `NSPanel` sitting directly inside the macOS Dock (`kCGDockWindowLevel + 1 = 21`).
/// Adapts in real time (`60fps` near the Dock, `0% CPU` when idle) across multi-monitor setups, all Dock sizes
/// (`16pt–128pt`), Dock Magnification, Auto-Hide slide, Full-Screen Spaces, and Bottom / Left / Right orientations.
@MainActor
@Observable
final class DesktopDockMiniPlayerController {
    private(set) var isAccessibilityTrusted = AXIsProcessTrusted()

    @ObservationIgnored private var panel: DockEmbeddedPanel?
    @ObservationIgnored private var hostingView: NSHostingView<AnyView>?
    @ObservationIgnored private weak var appModel: DesktopAppModel?
    @ObservationIgnored private var trackingTask: Task<Void, Never>?
    @ObservationIgnored private var environmentObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var lastAppliedFrame: NSRect = .zero
    @ObservationIgnored private var lastAppliedVisibility = false
    @ObservationIgnored private var lastObservedOrientation: String = DesktopDockSpacerManager.currentDockOrientation

    func bind(model: DesktopAppModel) {
        self.appModel = model
        self.isAccessibilityTrusted = AXIsProcessTrusted()
        self.lastObservedOrientation = DesktopDockSpacerManager.currentDockOrientation

        installEnvironmentObservers()

        let prefs = model.dockPlayerPrefs
        prefs.onEnabledChanged = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.enableDockMode(promptForAccessibilityIfNeeded: true)
            } else {
                self.disableDockMode(removeSpacers: true)
            }
        }
        prefs.onWidthPresetChanged = { [weak self] preset in
            guard let self, model.dockPlayerPrefs.isEnabled else { return }
            let targetTiles = DesktopDockSpacerManager.effectiveSlotTiles(for: preset)
            _ = DesktopDockSpacerManager.ensureSpacersInstalled(totalSlotTiles: targetTiles)
            self.boostTrackingShortly()
        }
        prefs.onAppearanceChanged = { [weak self] in
            self?.refreshHostingRootView()
        }

        if prefs.isEnabled {
            enableDockMode(promptForAccessibilityIfNeeded: false)
        }
    }

    func toggle() {
        guard let prefs = appModel?.dockPlayerPrefs else { return }
        prefs.isEnabled.toggle()
    }

    func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isAccessibilityTrusted = AXIsProcessTrustedWithOptions(options)
        if !isAccessibilityTrusted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @ObservationIgnored private var hasCleanedUpForExit = false

    func teardownOnQuit() {
        trackingTask?.cancel()
        trackingTask = nil
        removeEnvironmentObservers()
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        if !hasCleanedUpForExit, appModel?.dockPlayerPrefs.isEnabled == true {
            hasCleanedUpForExit = true
            _ = DesktopDockSpacerManager.restoreNormalAppIconOnAppExit()
        }
    }

    /// Smoothly dissolves the embedded Dock Mini-Player card (`130ms`) and collapses the Dock spacers
    /// back into the normal 1-tile `气泡音` app icon before the process exits.
    func animateOutAndRestoreDockIconForQuit(completion: @escaping @MainActor () -> Void) {
        trackingTask?.cancel()
        trackingTask = nil
        removeEnvironmentObservers()

        guard !hasCleanedUpForExit, appModel?.dockPlayerPrefs.isEnabled == true else {
            panel?.orderOut(nil)
            panel = nil
            hostingView = nil
            completion()
            return
        }
        hasCleanedUpForExit = true

        if let panel, panel.alphaValue > 0.01 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.13
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 0.0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.panel?.orderOut(nil)
                    self?.panel = nil
                    self?.hostingView = nil
                    _ = DesktopDockSpacerManager.restoreNormalAppIconOnAppExit()
                    completion()
                }
            }
        } else {
            panel?.orderOut(nil)
            panel = nil
            hostingView = nil
            _ = DesktopDockSpacerManager.restoreNormalAppIconOnAppExit()
            completion()
        }
    }

    // MARK: - Display, Space & Full-Screen Environment Observers

    private func installEnvironmentObservers() {
        guard environmentObservers.isEmpty else { return }

        let screenObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleEnvironmentChange()
            }
        }

        let spaceObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleEnvironmentChange()
            }
        }

        environmentObservers = [screenObs, spaceObs]
    }

    private func removeEnvironmentObservers() {
        for obs in environmentObservers {
            NotificationCenter.default.removeObserver(obs)
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        environmentObservers.removeAll()
    }

    private func handleEnvironmentChange() {
        guard let model = appModel, model.dockPlayerPrefs.isEnabled else { return }
        let newOrientation = DesktopDockSpacerManager.currentDockOrientation
        if newOrientation != lastObservedOrientation {
            lastObservedOrientation = newOrientation
            let targetTiles = DesktopDockSpacerManager.effectiveSlotTiles(
                for: model.dockPlayerPrefs.widthPreset,
                orientation: newOrientation
            )
            _ = DesktopDockSpacerManager.ensureSpacersInstalled(totalSlotTiles: targetTiles)
            startAdaptiveTrackingLoop(initialDelayMs: 550)
        } else {
            _ = syncPanelGeometryTick()
            startAdaptiveTrackingLoop(initialDelayMs: 0)
        }
    }

    // MARK: - Enable / Disable Lifecycle

    private func enableDockMode(promptForAccessibilityIfNeeded: Bool) {
        guard let model = appModel else { return }
        hasCleanedUpForExit = false
        isAccessibilityTrusted = AXIsProcessTrusted()
        if promptForAccessibilityIfNeeded && !isAccessibilityTrusted {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            isAccessibilityTrusted = AXIsProcessTrustedWithOptions(options)
        }

        applyAccessoryPolicyPreservingWindows()

        lastObservedOrientation = DesktopDockSpacerManager.currentDockOrientation
        let targetTiles = DesktopDockSpacerManager.effectiveSlotTiles(
            for: model.dockPlayerPrefs.widthPreset,
            orientation: lastObservedOrientation
        )
        let didRestartDock = DesktopDockSpacerManager.ensureSpacersInstalled(
            totalSlotTiles: targetTiles
        )

        ensurePanelCreated()
        startAdaptiveTrackingLoop(initialDelayMs: didRestartDock ? 650 : 30)
    }

    private func disableDockMode(removeSpacers: Bool) {
        trackingTask?.cancel()
        trackingTask = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        lastAppliedFrame = .zero
        lastAppliedVisibility = false

        restoreRegularDockPolicyPreservingWindows()

        if removeSpacers {
            _ = DesktopDockSpacerManager.removeAllQipaoSpacers()
        }
    }

    private func applyAccessoryPolicyPreservingWindows() {
        let visibleMainWindows = NSApp.windows.filter { $0.canBecomeMain && $0.isVisible }
        let wasActive = NSApp.isActive
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
        if !visibleMainWindows.isEmpty {
            DispatchQueue.main.async {
                for win in visibleMainWindows {
                    win.makeKeyAndOrderFront(nil)
                }
                if wasActive {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    private func restoreRegularDockPolicyPreservingWindows() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            for win in NSApp.windows where win.canBecomeMain {
                win.makeKeyAndOrderFront(nil)
                break
            }
        }
    }

    private func boostTrackingShortly() {
        guard appModel?.dockPlayerPrefs.isEnabled == true else { return }
        startAdaptiveTrackingLoop(initialDelayMs: 650)
    }

    // MARK: - NSPanel & Main Window Presenter

    private func ensurePanelCreated() {
        guard panel == nil else {
            refreshHostingRootView()
            return
        }
        let preset = appModel?.dockPlayerPrefs.widthPreset ?? .compact
        let targetTiles = DesktopDockSpacerManager.effectiveSlotTiles(for: preset)
        let initialRect = DesktopDockSpacerManager.fallbackAppKitSlotRect(
            totalSlotTiles: targetTiles,
            preferredPreset: preset
        ) ?? NSRect(x: 400, y: 13, width: 76, height: 38)

        let dockWindowLevel = Int(CGWindowLevelForKey(.dockWindow))
        let created = DockEmbeddedPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.hidesOnDeactivate = false
        created.isFloatingPanel = true
        created.isMovable = false
        created.isMovableByWindowBackground = false
        created.level = NSWindow.Level(rawValue: dockWindowLevel + 1)
        created.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        created.alphaValue = 0

        self.panel = created
        refreshHostingRootView(targetSize: initialRect.size)
        created.orderFrontRegardless()
    }

    private func presentMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        for win in NSApp.windows where win.canBecomeMain {
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.makeKeyAndOrderFront(nil)
            return
        }
        NSWorkspace.shared.open(Bundle.main.bundleURL)
    }

    private func refreshHostingRootView(targetSize: CGSize? = nil) {
        guard let panel, let model = appModel else { return }
        let size = targetSize ?? (lastAppliedFrame.size.width > 0 ? lastAppliedFrame.size : panel.frame.size)

        let root = AnyView(
            DesktopDockMiniPlayerView(
                pillSize: size,
                onOpenMainWindow: { [weak self] in
                    self?.presentMainWindow()
                },
                onDisableDockMode: { [weak model] in
                    model?.dockPlayerPrefs.isEnabled = false
                }
            )
            .environment(\.locale, AppLocalization.shared.language.locale)
            .environment(model)
            .environmentObject(model.session)
            .environmentObject(model.catalog)
            .environmentObject(model.library)
            .environmentObject(model.player)
            .environmentObject(model.lyricsPrefs)
            .environmentObject(model.artwork)
        )

        if let hostingView {
            hostingView.rootView = root
        } else {
            let hv = FirstMouseHostingView(rootView: root)
            hv.frame = NSRect(origin: .zero, size: size)
            panel.contentView = hv
            self.hostingView = hv
        }
    }

    // MARK: - 60fps Proximity-Aware Dock Slot Tracking (`16ms` near Dock, `360ms` idle)

    private func isCursorNearDockZone() -> Bool {
        let mouse = NSEvent.mouseLocation
        if lastAppliedFrame.width > 0 && lastAppliedFrame.insetBy(dx: -160, dy: -130).contains(mouse) {
            return true
        }
        let orientation = DesktopDockSpacerManager.currentDockOrientation
        for screen in NSScreen.screens where screen.frame.contains(mouse) {
            switch orientation {
            case "left":
                if mouse.x - screen.frame.minX < 150 { return true }
            case "right":
                if screen.frame.maxX - mouse.x < 150 { return true }
            default:
                if mouse.y - screen.frame.minY < 140 { return true }
            }
        }
        return false
    }

    private func startAdaptiveTrackingLoop(initialDelayMs: Int) {
        trackingTask?.cancel()
        trackingTask = Task { @MainActor [weak self] in
            if initialDelayMs > 0 {
                try? await Task.sleep(for: .milliseconds(initialDelayMs))
            }
            var burstTicksRemaining = 60 // ~1s at 60fps right after startup or geometry change
            while !Task.isCancelled {
                guard let self, self.appModel?.dockPlayerPrefs.isEnabled == true else { break }
                if NSApp.activationPolicy() != .accessory {
                    self.applyAccessoryPolicyPreservingWindows()
                }
                let didMove = self.syncPanelGeometryTick()
                let cursorNear = self.isCursorNearDockZone()
                if didMove {
                    burstTicksRemaining = 45
                } else if burstTicksRemaining > 0 {
                    burstTicksRemaining -= 1
                }
                // 60Hz (16ms) whenever Dock Magnification / Auto-Hide can occur; 360ms (0% CPU) when cursor is away
                let sleepMs = (burstTicksRemaining > 0 || cursorNear) ? 16 : 360
                try? await Task.sleep(for: .milliseconds(sleepMs))
            }
        }
    }

    private func syncPanelGeometryTick() -> Bool {
        guard let panel, let model = appModel else { return false }
        let trusted = AXIsProcessTrusted()
        if trusted != isAccessibilityTrusted {
            isAccessibilityTrusted = trusted
        }

        let currentOrientation = DesktopDockSpacerManager.currentDockOrientation
        if currentOrientation != lastObservedOrientation {
            handleEnvironmentChange()
            return true
        }

        let preset = model.dockPlayerPrefs.widthPreset
        let totalSlotTiles = DesktopDockSpacerManager.effectiveSlotTiles(for: preset, orientation: currentOrientation)
        let resolved = queryExactDockSlotGeometry(totalSlotTiles: totalSlotTiles, preferredPreset: preset)
            ?? fallbackSlotGeometry(totalSlotTiles: totalSlotTiles, preferredPreset: preset)

        guard let geometry = resolved, geometry.isVisibleOnScreen else {
            if lastAppliedVisibility {
                panel.alphaValue = 0
                panel.ignoresMouseEvents = true
                lastAppliedVisibility = false
                return true
            }
            return false
        }

        let sizeChanged = abs(geometry.appKitRect.width - lastAppliedFrame.width) > 0.4
            || abs(geometry.appKitRect.height - lastAppliedFrame.height) > 0.4
        let originChanged = abs(geometry.appKitRect.minX - lastAppliedFrame.minX) > 0.4
            || abs(geometry.appKitRect.minY - lastAppliedFrame.minY) > 0.4

        if sizeChanged {
            refreshHostingRootView(targetSize: geometry.appKitRect.size)
        }
        if sizeChanged || originChanged {
            panel.setFrame(geometry.appKitRect, display: true)
            lastAppliedFrame = geometry.appKitRect
        }
        if !lastAppliedVisibility {
            panel.ignoresMouseEvents = false
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            lastAppliedVisibility = true
            return true
        }
        return sizeChanged || originChanged
    }

    private struct ResolvedSlotGeometry {
        let appKitRect: NSRect
        let isVisibleOnScreen: Bool
    }

    private func fallbackSlotGeometry(totalSlotTiles: Int, preferredPreset: DockMiniPlayerWidthPreset) -> ResolvedSlotGeometry? {
        guard let rect = DesktopDockSpacerManager.fallbackAppKitSlotRect(
            totalSlotTiles: totalSlotTiles,
            preferredPreset: preferredPreset
        ) else {
            return nil
        }
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let autohide = dockDefaults?.bool(forKey: "autohide") ?? false
        guard autohide else {
            return ResolvedSlotGeometry(appKitRect: rect, isVisibleOnScreen: true)
        }

        // Smart Auto-Hide fallback even without Accessibility: reveal when cursor enters the Dock trigger strip,
        // and stay visible with hysteresis until cursor leaves the Dock strip!
        let orientation = dockDefaults?.string(forKey: "orientation") ?? "bottom"
        let mouse = NSEvent.mouseLocation
        guard let screen = DesktopDockSpacerManager.resolveDockHostScreen(orientation: orientation, autohide: true) else {
            return ResolvedSlotGeometry(appKitRect: rect, isVisibleOnScreen: false)
        }
        let revealThreshold: CGFloat = lastAppliedVisibility ? (rect.height + 28.0) : 8.0
        let shouldShow: Bool
        switch orientation {
        case "left":
            shouldShow = (mouse.x - screen.frame.minX) <= (lastAppliedVisibility ? (rect.maxX - screen.frame.minX + 18.0) : 8.0)
        case "right":
            shouldShow = (screen.frame.maxX - mouse.x) <= (lastAppliedVisibility ? (screen.frame.maxX - rect.minX + 18.0) : 8.0)
        default:
            shouldShow = (mouse.y - screen.frame.minY) <= revealThreshold
        }
        return ResolvedSlotGeometry(appKitRect: rect, isVisibleOnScreen: shouldShow)
    }

    private func queryExactDockSlotGeometry(
        totalSlotTiles: Int,
        preferredPreset: DockMiniPlayerWidthPreset
    ) -> ResolvedSlotGeometry? {
        guard AXIsProcessTrusted(),
              let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }

        let axDock = AXUIElementCreateApplication(dockApp.processIdentifier)
        var dockChildrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axDock, kAXChildrenAttribute as CFString, &dockChildrenRef) == .success,
              let dockChildren = dockChildrenRef as? [AXUIElement],
              let axList = dockChildren.first else {
            return nil
        }

        guard let listPos = axPoint(axList, kAXPositionAttribute as CFString),
              let listSize = axSize(axList, kAXSizeAttribute as CFString),
              listSize.width > 10, listSize.height > 10 else {
            return nil
        }

        var itemsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axList, kAXChildrenAttribute as CFString, &itemsRef) == .success,
              let items = itemsRef as? [AXUIElement], !items.isEmpty else {
            return nil
        }

        // Quartz (0,0) is ALWAYS the top-left corner of `NSScreen.screens[0]`, even across multi-monitor arrays
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? 1050.0
        let listAppKitRect = NSRect(
            x: listPos.x,
            y: primaryScreenHeight - listPos.y - listSize.height,
            width: listSize.width,
            height: listSize.height
        )

        let hostScreen = NSScreen.screens.max { a, b in
            let ia = a.frame.intersection(listAppKitRect)
            let ib = b.frame.intersection(listAppKitRect)
            let areaA = ia.isNull ? 0 : ia.width * ia.height
            let areaB = ib.isNull ? 0 : ib.width * ib.height
            return areaA < areaB
        } ?? NSScreen.screens.first

        guard let screen = hostScreen else { return nil }
        let visibleOverlap = screen.frame.intersection(listAppKitRect)
        let isHorizontalDock = listSize.width >= listSize.height
        let dockOnScreen: Bool = {
            guard !visibleOverlap.isNull else { return false }
            if isHorizontalDock {
                return visibleOverlap.height >= listSize.height * 0.62
            } else {
                return visibleOverlap.width >= listSize.width * 0.62
            }
        }()

        let dockApps = (UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        let expectedAXStart = DesktopDockSpacerManager.resolvedSpacerStartIndex(in: dockApps, totalSlotTiles: totalSlotTiles) + 1

        var resolvedStartAXIdx: Int?
        if expectedAXStart < items.count, isSpacerAXItem(items[expectedAXStart]) {
            resolvedStartAXIdx = expectedAXStart
        } else {
            for idx in items.indices where isSpacerAXItem(items[idx]) {
                resolvedStartAXIdx = idx
                if idx >= expectedAXStart - 2 { break }
            }
        }

        guard let startIdx = resolvedStartAXIdx,
              let firstPos = axPoint(items[startIdx], kAXPositionAttribute as CFString),
              let firstSize = axSize(items[startIdx], kAXSizeAttribute as CFString) else {
            return nil
        }

        if isHorizontalDock {
            var scanIdx = startIdx
            var consumed = 0
            while scanIdx < items.count, consumed < totalSlotTiles, isSpacerAXItem(items[scanIdx]) {
                consumed += 1
                scanIdx += 1
            }

            let spanRightQuartzX: CGFloat
            if scanIdx < items.count, let nextPos = axPoint(items[scanIdx], kAXPositionAttribute as CFString) {
                spanRightQuartzX = nextPos.x
            } else {
                spanRightQuartzX = firstPos.x + firstSize.width * CGFloat(totalSlotTiles)
            }

            let rawWidth = spanRightQuartzX - firstPos.x
            let outerTileInset = max(2.5, firstSize.width * 0.095)
            let expectedSpanWidth = firstSize.width * CGFloat(totalSlotTiles)
            // Note: During live Dock Magnification, `rawWidth` smoothly expands > `expectedSpanWidth`,
            // so allow up to `2.4x` expansion when `consumed == totalSlotTiles`!
            let clampedSpanWidth: CGFloat
            if consumed == totalSlotTiles && rawWidth >= firstSize.width * 1.4 {
                clampedSpanWidth = rawWidth
            } else if rawWidth >= firstSize.width * 1.6 && rawWidth <= expectedSpanWidth * 1.35 {
                clampedSpanWidth = rawWidth
            } else {
                clampedSpanWidth = expectedSpanWidth
            }
            let effectiveWidth = max(56.0, clampedSpanWidth - outerTileInset * 2.0)

            // Proportional vertical calibration across all Dock sizes (`16pt` mini to `128pt` 5K displays):
            // `AXList` extends ~8.3% above the visual frosted-glass top border (`4.5pt` at `54pt` height).
            let glassHeight = max(28.0, listSize.height - 1.0)
            let pillHeight = max(24.0, (glassHeight * 0.717).rounded(.toNearestOrEven))
            let headroomOffset = listSize.height * 0.083
            let visualGlassCenterAppKitY = listAppKitRect.midY - headroomOffset
            let pillAppKitY = visualGlassCenterAppKitY - pillHeight / 2.0
            let clampedX = min(
                max(screen.frame.minX + 4.0, firstPos.x + outerTileInset),
                screen.frame.maxX - effectiveWidth - 4.0
            )
            let pillRect = NSRect(
                x: clampedX.rounded(.toNearestOrEven),
                y: pillAppKitY.rounded(.toNearestOrEven),
                width: effectiveWidth.rounded(.toNearestOrEven),
                height: pillHeight
            )
            return ResolvedSlotGeometry(
                appKitRect: pillRect,
                isVisibleOnScreen: dockOnScreen
            )
        } else {
            // Left or Right Vertical Dock: anchor sleek horizontal card directly beside the reserved vertical spacer span
            let spanHeight = firstSize.height * CGFloat(max(1, totalSlotTiles))
            let slotTopAppKitY = primaryScreenHeight - firstPos.y
            let slotCenterAppKitY = slotTopAppKitY - spanHeight / 2.0

            let pillHeight = max(34.0, min(firstSize.height * 0.88, 46.0)).rounded(.toNearestOrEven)
            let pillWidth: CGFloat = {
                switch preferredPreset {
                case .compact: return (pillHeight * 2.0).rounded(.toNearestOrEven)
                case .standard: return (pillHeight * 3.1).rounded(.toNearestOrEven)
                case .wide: return (pillHeight * 4.2).rounded(.toNearestOrEven)
                }
            }()
            let isLeftDock = listAppKitRect.midX < screen.frame.midX
            let pillX = isLeftDock ? (listAppKitRect.maxX + 6.0) : (listAppKitRect.minX - pillWidth - 6.0)
            let clampedY = min(
                max(screen.frame.minY + 12.0, slotCenterAppKitY - pillHeight / 2.0),
                screen.frame.maxY - pillHeight - 36.0
            )
            return ResolvedSlotGeometry(
                appKitRect: NSRect(x: pillX.rounded(.toNearestOrEven), y: clampedY.rounded(.toNearestOrEven), width: pillWidth, height: pillHeight),
                isVisibleOnScreen: dockOnScreen
            )
        }
    }

    private func isSpacerAXItem(_ element: AXUIElement) -> Bool {
        let subrole = axString(element, kAXSubroleAttribute as CFString) ?? ""
        if subrole == "AXSpacerDockItem" { return true }
        let title = axString(element, kAXTitleAttribute as CFString) ?? ""
        return title.isEmpty && axURL(element) == nil && subrole != "AXSeparatorDockItem" && subrole != "AXTrashDockItem"
    }

    // MARK: - AX Value Unwrappers

    private func axPoint(_ element: AXUIElement, _ attr: CFString) -> CGPoint? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success,
              let val = ref, CFGetTypeID(val) == AXValueGetTypeID() else {
            return nil
        }
        var pt = CGPoint.zero
        return AXValueGetValue(val as! AXValue, .cgPoint, &pt) ? pt : nil
    }

    private func axSize(_ element: AXUIElement, _ attr: CFString) -> CGSize? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success,
              let val = ref, CFGetTypeID(val) == AXValueGetTypeID() else {
            return nil
        }
        var sz = CGSize.zero
        return AXValueGetValue(val as! AXValue, .cgSize, &sz) ? sz : nil
    }

    private func axString(_ element: AXUIElement, _ attr: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success else { return nil }
        return ref as? String
    }

    private func axURL(_ element: AXUIElement) -> URL? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &ref) == .success else { return nil }
        if let url = ref as? URL { return url }
        if let str = ref as? String { return URL(string: str) }
        return nil
    }
}

// MARK: - Non-Activating Dock Panel & First-Mouse Hosting View

private final class DockEmbeddedPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

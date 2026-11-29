import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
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
    /// Transparent optical bleed margin around the pill inside `DockEmbeddedPanel` so hover `scaleEffect`
    /// and drop shadows never clip against the `NSPanel` backing buffer at the left/right ends.
    fileprivate static let panelBleedInset: CGFloat = 10.0

    @ObservationIgnored private var lastAppliedFrame: NSRect = .zero
    @ObservationIgnored private var lastAppliedVisibility = false
    @ObservationIgnored private var lastObservedOrientation: String = DesktopDockSpacerManager.currentDockOrientation

    // Cached Dock process & AX handles to eliminate LaunchServices XPC + Dock plist parsing in hot loops
    @ObservationIgnored private var cachedDockPID: pid_t = 0
    @ObservationIgnored private var cachedAXDock: AXUIElement?
    @ObservationIgnored private var cachedAXList: AXUIElement?
    @ObservationIgnored private var cachedFirstSpacer: AXUIElement?
    @ObservationIgnored private var cachedTrailingNeighbor: AXUIElement?
    @ObservationIgnored private var cachedConsumedSpacers: Int = 0
    @ObservationIgnored private var cachedExpectedAXStart: Int = -1
    @ObservationIgnored private var cachedMagnificationEnabled = false
    @ObservationIgnored private var cachedAutohideEnabled = false
    @ObservationIgnored private var lastDockPrefsSampleTime: TimeInterval = 0
    @ObservationIgnored private var fastPathTicksSinceFullScan: Int = 999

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
            self.invalidateCachedDockElements()
            self.syncExternalProgressObserverFlag()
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
        invalidateCachedDockElements()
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
        invalidateCachedDockElements()

        ensurePanelCreated()
        syncExternalProgressObserverFlag()
        startAdaptiveTrackingLoop(initialDelayMs: didRestartDock ? 650 : 30)
    }

    private func disableDockMode(removeSpacers: Bool) {
        trackingTask?.cancel()
        trackingTask = nil
        invalidateCachedDockElements()
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        lastAppliedFrame = .zero
        lastAppliedVisibility = false
        syncExternalProgressObserverFlag()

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
        let expandedInitialRect = initialRect.insetBy(dx: -Self.panelBleedInset, dy: -Self.panelBleedInset)
        let created = DockEmbeddedPanel(
            contentRect: expandedInitialRect,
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
        let pillSize = targetSize ?? (
            lastAppliedFrame.size.width > 0
                ? lastAppliedFrame.size
                : CGSize(
                    width: max(40, panel.frame.width - Self.panelBleedInset * 2),
                    height: max(24, panel.frame.height - Self.panelBleedInset * 2)
                )
        )
        let hostSize = CGSize(
            width: pillSize.width + Self.panelBleedInset * 2,
            height: pillSize.height + Self.panelBleedInset * 2
        )

        let root = AnyView(
            DesktopDockMiniPlayerView(
                pillSize: pillSize,
                onOpenMainWindow: { [weak self] in
                    self?.presentMainWindow()
                },
                onDisableDockMode: { [weak model] in
                    model?.dockPlayerPrefs.isEnabled = false
                }
            )
            .frame(width: hostSize.width, height: hostSize.height)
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
            if hostingView.frame.size != hostSize {
                hostingView.frame = NSRect(origin: .zero, size: hostSize)
            }
        } else {
            let hv = FirstMouseHostingView(rootView: root)
            hv.sizingOptions = []
            hv.frame = NSRect(origin: .zero, size: hostSize)
            panel.contentView = hv
            self.hostingView = hv
        }
    }

    // MARK: - Zero-LaunchServices Cached AX Dock Slot Tracking (`60fps` on active Magnification/Auto-Hide, `0% CPU` idle)

    private func invalidateCachedDockElements() {
        cachedDockPID = 0
        cachedAXDock = nil
        cachedAXList = nil
        cachedFirstSpacer = nil
        cachedTrailingNeighbor = nil
        cachedConsumedSpacers = 0
        cachedExpectedAXStart = -1
        lastDockPrefsSampleTime = 0
        fastPathTicksSinceFullScan = 999
    }

    private func syncExternalProgressObserverFlag() {
        guard let model = appModel else { return }
        let needsProgress = model.dockPlayerPrefs.isEnabled
            && model.dockPlayerPrefs.widthPreset != .compact
            && lastAppliedVisibility
        if model.player.hasExternalProgressObserver != needsProgress {
            model.player.hasExternalProgressObserver = needsProgress
        }
    }

    private func refreshDockDefaultsMetadataIfNeeded(totalSlotTiles: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastDockPrefsSampleTime >= 3.5 || cachedExpectedAXStart < 0 else { return }
        lastDockPrefsSampleTime = now

        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        cachedMagnificationEnabled = dockDefaults?.bool(forKey: "magnification") ?? false
        cachedAutohideEnabled = dockDefaults?.bool(forKey: "autohide") ?? false
        let orient = dockDefaults?.string(forKey: "orientation") ?? "bottom"
        if orient != lastObservedOrientation {
            lastObservedOrientation = orient
            handleEnvironmentChange()
            return
        }
        let dockApps = (dockDefaults?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        cachedExpectedAXStart = DesktopDockSpacerManager.resolvedSpacerStartIndex(in: dockApps, totalSlotTiles: totalSlotTiles) + 1
    }

    private func isCursorNearDockZone() -> Bool {
        let mouse = NSEvent.mouseLocation
        if lastAppliedFrame.width > 0 && lastAppliedFrame.insetBy(dx: -92, dy: -34).contains(mouse) {
            return true
        }
        for screen in NSScreen.screens where screen.frame.contains(mouse) {
            switch lastObservedOrientation {
            case "left":
                if mouse.x - screen.frame.minX < 76 { return true }
            case "right":
                if screen.frame.maxX - mouse.x < 76 { return true }
            default:
                if mouse.y - screen.frame.minY < 76 { return true }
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
            var burstTicksRemaining = 24
            while !Task.isCancelled {
                guard let self, self.appModel?.dockPlayerPrefs.isEnabled == true else { break }
                if NSApp.activationPolicy() != .accessory {
                    self.applyAccessoryPolicyPreservingWindows()
                }
                let didMove = self.syncPanelGeometryTick()
                let cursorNear = self.isCursorNearDockZone()
                if didMove {
                    burstTicksRemaining = 24
                } else if burstTicksRemaining > 0 {
                    burstTicksRemaining -= 1
                }
                // Only run 60Hz (16ms) when Dock actually magnifies or auto-hides while cursor is at the Dock strip,
                // or briefly right after a Dock geometry shift. Static Docks sleep 950ms (0.0% CPU)!
                let needsHighRate = burstTicksRemaining > 0
                    || (cursorNear && (self.cachedMagnificationEnabled || self.cachedAutohideEnabled))
                let sleepMs = needsHighRate ? 16 : (cursorNear ? 280 : 950)
                try? await Task.sleep(for: .milliseconds(sleepMs))
            }
        }
    }

    private func syncPanelGeometryTick() -> Bool {
        guard let panel, let model = appModel else { return false }
        let trusted = AXIsProcessTrusted()
        if trusted != isAccessibilityTrusted {
            isAccessibilityTrusted = trusted
            invalidateCachedDockElements()
        }

        let preset = model.dockPlayerPrefs.widthPreset
        let totalSlotTiles = DesktopDockSpacerManager.effectiveSlotTiles(for: preset, orientation: lastObservedOrientation)
        refreshDockDefaultsMetadataIfNeeded(totalSlotTiles: totalSlotTiles)

        let resolved = queryExactDockSlotGeometry(totalSlotTiles: totalSlotTiles, preferredPreset: preset)
            ?? fallbackSlotGeometry(totalSlotTiles: totalSlotTiles, preferredPreset: preset)

        guard let geometry = resolved, geometry.isVisibleOnScreen else {
            if lastAppliedVisibility {
                panel.alphaValue = 0
                panel.ignoresMouseEvents = true
                lastAppliedVisibility = false
                syncExternalProgressObserverFlag()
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
            let expandedRect = geometry.appKitRect.insetBy(
                dx: -Self.panelBleedInset,
                dy: -Self.panelBleedInset
            )
            panel.setFrame(expandedRect, display: true)
            lastAppliedFrame = geometry.appKitRect
        }
        if !lastAppliedVisibility {
            panel.ignoresMouseEvents = false
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            lastAppliedVisibility = true
            syncExternalProgressObserverFlag()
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
        guard cachedAutohideEnabled else {
            return ResolvedSlotGeometry(appKitRect: rect, isVisibleOnScreen: true)
        }

        let orientation = lastObservedOrientation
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

    private func resolveDockAXApplication() -> AXUIElement? {
        if cachedDockPID > 0, kill(cachedDockPID, 0) == 0, let existing = cachedAXDock {
            return existing
        }
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            invalidateCachedDockElements()
            return nil
        }
        cachedDockPID = dockApp.processIdentifier
        let element = AXUIElementCreateApplication(dockApp.processIdentifier)
        cachedAXDock = element
        cachedAXList = nil
        cachedFirstSpacer = nil
        cachedTrailingNeighbor = nil
        fastPathTicksSinceFullScan = 999
        return element
    }

    private func queryExactDockSlotGeometry(
        totalSlotTiles: Int,
        preferredPreset: DockMiniPlayerWidthPreset
    ) -> ResolvedSlotGeometry? {
        guard AXIsProcessTrusted(), let axDock = resolveDockAXApplication() else {
            return nil
        }

        // Fast-path reuse of cached `AXList` + `firstSpacer` + `trailingNeighbor` during 60fps magnification,
        // performing a full child list re-validation every 32 ticks or whenever any cached element invalidates.
        let shouldRunFullScan = cachedAXList == nil
            || cachedFirstSpacer == nil
            || fastPathTicksSinceFullScan >= 32

        if shouldRunFullScan {
            var dockChildrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axDock, kAXChildrenAttribute as CFString, &dockChildrenRef) == .success,
                  let dockChildren = dockChildrenRef as? [AXUIElement],
                  let axList = dockChildren.first else {
                cachedDockPID = 0
                return nil
            }
            var itemsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axList, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                  let items = itemsRef as? [AXUIElement], !items.isEmpty else {
                cachedAXList = nil
                return nil
            }

            let expectedAXStart = max(0, cachedExpectedAXStart)
            var resolvedStartAXIdx: Int?
            if expectedAXStart < items.count, isSpacerAXItem(items[expectedAXStart]) {
                resolvedStartAXIdx = expectedAXStart
            } else {
                for idx in items.indices where isSpacerAXItem(items[idx]) {
                    resolvedStartAXIdx = idx
                    if idx >= expectedAXStart - 2 { break }
                }
            }
            guard let startIdx = resolvedStartAXIdx else {
                cachedFirstSpacer = nil
                return nil
            }

            var scanIdx = startIdx
            var consumed = 0
            while scanIdx < items.count, consumed < totalSlotTiles, isSpacerAXItem(items[scanIdx]) {
                consumed += 1
                scanIdx += 1
            }

            cachedAXList = axList
            cachedFirstSpacer = items[startIdx]
            cachedTrailingNeighbor = scanIdx < items.count ? items[scanIdx] : nil
            cachedConsumedSpacers = consumed
            fastPathTicksSinceFullScan = 0
        } else {
            fastPathTicksSinceFullScan += 1
        }

        guard let axList = cachedAXList,
              let firstSpacer = cachedFirstSpacer,
              let listPos = axPoint(axList, kAXPositionAttribute as CFString),
              let listSize = axSize(axList, kAXSizeAttribute as CFString),
              listSize.width > 10, listSize.height > 10,
              let firstPos = axPoint(firstSpacer, kAXPositionAttribute as CFString),
              let firstSize = axSize(firstSpacer, kAXSizeAttribute as CFString) else {
            fastPathTicksSinceFullScan = 999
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

        if isHorizontalDock {
            let consumed = cachedConsumedSpacers
            let spanRightQuartzX: CGFloat
            if let neighbor = cachedTrailingNeighbor,
               let nextPos = axPoint(neighbor, kAXPositionAttribute as CFString) {
                spanRightQuartzX = nextPos.x
            } else {
                spanRightQuartzX = firstPos.x + firstSize.width * CGFloat(totalSlotTiles)
            }

            let rawWidth = spanRightQuartzX - firstPos.x
            let outerTileInset = max(2.5, firstSize.width * 0.095)
            let expectedSpanWidth = firstSize.width * CGFloat(totalSlotTiles)
            let clampedSpanWidth: CGFloat
            if consumed == totalSlotTiles && rawWidth >= firstSize.width * 1.4 {
                clampedSpanWidth = rawWidth
            } else if rawWidth >= firstSize.width * 1.6 && rawWidth <= expectedSpanWidth * 1.35 {
                clampedSpanWidth = rawWidth
            } else {
                clampedSpanWidth = expectedSpanWidth
            }
            let effectiveWidth = max(56.0, clampedSpanWidth - outerTileInset * 2.0)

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

    override func hitTest(_ point: NSPoint) -> NSView? {
        let inset = max(0, DesktopDockMiniPlayerController.panelBleedInset - 2.0)
        guard bounds.insetBy(dx: inset, dy: inset).contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }
}

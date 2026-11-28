import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import QipaoCore
import Support
import SwiftUI

/// Non-activating borderless `NSPanel` sitting directly inside the macOS Dock (`kCGDockWindowLevel + 1 = 21`).
/// Uses pure `spacer-tile` slots + `.accessory` activation policy while active so `Dock.app` NEVER renders
/// an app icon or running-indicator dot (`•`) underneath the embedded Mini-Player card.
@MainActor
@Observable
final class DesktopDockMiniPlayerController {
    private(set) var isAccessibilityTrusted = AXIsProcessTrusted()

    @ObservationIgnored private var panel: DockEmbeddedPanel?
    @ObservationIgnored private var hostingView: NSHostingView<AnyView>?
    @ObservationIgnored private weak var appModel: DesktopAppModel?
    @ObservationIgnored private var trackingTask: Task<Void, Never>?
    @ObservationIgnored private var lastAppliedFrame: NSRect = .zero
    @ObservationIgnored private var lastAppliedVisibility = false

    func bind(model: DesktopAppModel) {
        self.appModel = model
        self.isAccessibilityTrusted = AXIsProcessTrusted()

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
            _ = DesktopDockSpacerManager.ensureSpacersInstalled(totalSlotTiles: preset.totalSlotTiles)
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

    func teardownOnQuit() {
        trackingTask?.cancel()
        trackingTask = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
    }

    // MARK: - Enable / Disable Lifecycle

    private func enableDockMode(promptForAccessibilityIfNeeded: Bool) {
        guard let model = appModel else { return }
        isAccessibilityTrusted = AXIsProcessTrusted()
        if promptForAccessibilityIfNeeded && !isAccessibilityTrusted {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            isAccessibilityTrusted = AXIsProcessTrustedWithOptions(options)
        }

        // Switch to `.accessory` BEFORE reloading Dock so `Dock.app` neither creates a running tile in
        // `recent-apps` nor draws a running-indicator dot (`•`), while preserving any open Qipao windows!
        applyAccessoryPolicyPreservingWindows()

        let didRestartDock = DesktopDockSpacerManager.ensureSpacersInstalled(
            totalSlotTiles: model.dockPlayerPrefs.widthPreset.totalSlotTiles
        )

        ensurePanelCreated()
        startAdaptiveTrackingLoop(initialDelayMs: didRestartDock ? 650 : 40)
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
        // Re-present visible main windows immediately so AppKit never hides them on policy transition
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
        let initialRect = DesktopDockSpacerManager.fallbackAppKitSlotRect(
            totalSlotTiles: appModel?.dockPlayerPrefs.widthPreset.totalSlotTiles ?? 2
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

    // MARK: - Adaptive Real-Time AXUIElement Dock Slot Tracking

    private func startAdaptiveTrackingLoop(initialDelayMs: Int) {
        trackingTask?.cancel()
        trackingTask = Task { @MainActor [weak self] in
            if initialDelayMs > 0 {
                try? await Task.sleep(for: .milliseconds(initialDelayMs))
            }
            var highRateTicksRemaining = 45
            while !Task.isCancelled {
                guard let self, self.appModel?.dockPlayerPrefs.isEnabled == true else { break }
                if NSApp.activationPolicy() != .accessory {
                    self.applyAccessoryPolicyPreservingWindows()
                }
                let didMove = self.syncPanelGeometryTick()
                if didMove {
                    highRateTicksRemaining = 36
                } else if highRateTicksRemaining > 0 {
                    highRateTicksRemaining -= 1
                }
                let sleepMs = highRateTicksRemaining > 0 ? 33 : 240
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

        let totalSlotTiles = model.dockPlayerPrefs.widthPreset.totalSlotTiles
        let resolved = queryExactDockSlotGeometry(totalSlotTiles: totalSlotTiles)
            ?? fallbackSlotGeometry(totalSlotTiles: totalSlotTiles)

        guard let geometry = resolved, geometry.isVisibleOnScreen else {
            if lastAppliedVisibility {
                panel.alphaValue = 0
                panel.ignoresMouseEvents = true
                lastAppliedVisibility = false
                return true
            }
            return false
        }

        let sizeChanged = abs(geometry.appKitRect.width - lastAppliedFrame.width) > 0.5
            || abs(geometry.appKitRect.height - lastAppliedFrame.height) > 0.5
        let originChanged = abs(geometry.appKitRect.minX - lastAppliedFrame.minX) > 0.5
            || abs(geometry.appKitRect.minY - lastAppliedFrame.minY) > 0.5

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

    private func fallbackSlotGeometry(totalSlotTiles: Int) -> ResolvedSlotGeometry? {
        guard let rect = DesktopDockSpacerManager.fallbackAppKitSlotRect(totalSlotTiles: totalSlotTiles) else {
            return nil
        }
        let autohide = UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "autohide") ?? false
        return ResolvedSlotGeometry(
            appKitRect: rect,
            isVisibleOnScreen: !autohide
        )
    }

    private func queryExactDockSlotGeometry(totalSlotTiles: Int) -> ResolvedSlotGeometry? {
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

        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? 1050.0
        let listAppKitRect = NSRect(
            x: listPos.x,
            y: primaryScreenHeight - listPos.y - listSize.height,
            width: listSize.width,
            height: listSize.height
        )

        let hostScreen = NSScreen.screens.max { a, b in
            a.frame.intersection(listAppKitRect).width * a.frame.intersection(listAppKitRect).height
                < b.frame.intersection(listAppKitRect).width * b.frame.intersection(listAppKitRect).height
        } ?? NSScreen.main

        guard let screen = hostScreen else { return nil }
        let visibleOverlap = screen.frame.intersection(listAppKitRect)
        let isHorizontalDock = listSize.width >= listSize.height
        let dockOnScreen: Bool = {
            guard !visibleOverlap.isNull else { return false }
            if isHorizontalDock {
                return visibleOverlap.height >= listSize.height * 0.65
            } else {
                return visibleOverlap.width >= listSize.width * 0.65
            }
        }()

        // Locate our contiguous `AXSpacerDockItem` block inside `AXList` (`Finder` is index 0, so `persistent-apps[k]` is `AXList[k + 1]`)
        let dockApps = (UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        let expectedAXStart = DesktopDockSpacerManager.resolvedSpacerStartIndex(in: dockApps, totalSlotTiles: totalSlotTiles) + 1

        var resolvedStartAXIdx: Int?
        if expectedAXStart < items.count, isSpacerAXItem(items[expectedAXStart]) {
            resolvedStartAXIdx = expectedAXStart
        } else {
            // Scan backwards from the first `AXSeparatorDockItem` for a spacer run matching `totalSlotTiles`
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
            let outerTileInset = max(3.5, firstSize.width * 0.095)
            let expectedSpanWidth = firstSize.width * CGFloat(totalSlotTiles)
            let clampedSpanWidth = (rawWidth >= firstSize.width * 1.6 && rawWidth <= expectedSpanWidth + firstSize.width * 0.4)
                ? rawWidth
                : expectedSpanWidth
            let effectiveWidth = clampedSpanWidth - outerTileInset * 2.0

            let glassHeight = max(44.0, listSize.height - 1.0)
            let pillHeight = max(34.0, (glassHeight * 0.717).rounded(.toNearestOrEven))
            let visualGlassCenterAppKitY = listAppKitRect.midY - 4.5
            let pillAppKitY = visualGlassCenterAppKitY - pillHeight / 2.0
            let pillRect = NSRect(
                x: (firstPos.x + outerTileInset).rounded(.toNearestOrEven),
                y: pillAppKitY.rounded(.toNearestOrEven),
                width: max(68.0, effectiveWidth.rounded(.toNearestOrEven)),
                height: pillHeight
            )
            return ResolvedSlotGeometry(
                appKitRect: pillRect,
                isVisibleOnScreen: dockOnScreen
            )
        } else {
            let sAppKitY = primaryScreenHeight - firstPos.y - firstSize.height
            let pillWidth: CGFloat = 84.0
            let pillHeight: CGFloat = 42.0
            let isLeftDock = listAppKitRect.midX < screen.frame.midX
            let pillX = isLeftDock ? (listAppKitRect.maxX + 8.0) : (listAppKitRect.minX - pillWidth - 8.0)
            let pillY = sAppKitY + (firstSize.height - pillHeight) / 2.0
            return ResolvedSlotGeometry(
                appKitRect: NSRect(x: pillX.rounded(), y: pillY.rounded(), width: pillWidth, height: pillHeight),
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

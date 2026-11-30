import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import Observation
import QipaoCore
import Support
import SwiftUI

/// 程序坞迷你播放器面板可见性状态，用于在隐藏或遮挡时停止进度刷新。
@MainActor
@Observable
final class DockMiniPlayerVisibilityState {
    var isVisible = false
}

/// 嵌入系统程序坞层的非激活无边框面板控制器，支持多显示器、放大与自动隐藏。
@MainActor
@Observable
final class DesktopDockMiniPlayerController {
    private(set) var isAccessibilityTrusted = AXIsProcessTrusted()

    @ObservationIgnored let visibilityState = DockMiniPlayerVisibilityState()
    @ObservationIgnored private var panel: DockEmbeddedPanel?
    @ObservationIgnored private var hostingView: NSHostingView<AnyView>?
    @ObservationIgnored private weak var appModel: DesktopAppModel?
    @ObservationIgnored private var trackingTask: Task<Void, Never>?
    @ObservationIgnored private var environmentObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var panelOcclusionObserver: NSObjectProtocol?
    @ObservationIgnored private var areScreensAsleep = false
    /// 面板外圈预留透明出血边距，防止悬停缩放与阴影被面板缓冲区裁切。
    fileprivate static let panelBleedInset: CGFloat = 10.0

    @ObservationIgnored private var lastAppliedFrame: NSRect = .zero
    @ObservationIgnored private var lastAppliedVisibility = false
    @ObservationIgnored private var lastObservedOrientation: String = DesktopDockSpacerManager.currentDockOrientation

    // 缓存程序坞进程与辅助功能句柄，消除热路径跨进程查询开销。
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
        removePanelOcclusionObserver()
        visibilityState.isVisible = false
        panel?.contentView = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        if !hasCleanedUpForExit, appModel?.dockPlayerPrefs.isEnabled == true {
            hasCleanedUpForExit = true
            _ = DesktopDockSpacerManager.restoreNormalAppIconOnAppExit()
        }
    }

    /// 退出应用前平滑淡出程序坞卡片并将空白占位格收拢还原为常规图标。
    func animateOutAndRestoreDockIconForQuit(completion: @escaping @MainActor () -> Void) {
        trackingTask?.cancel()
        trackingTask = nil
        removeEnvironmentObservers()
        removePanelOcclusionObserver()
        visibilityState.isVisible = false

        guard !hasCleanedUpForExit, appModel?.dockPlayerPrefs.isEnabled == true else {
            panel?.contentView = nil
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
                    self?.panel?.contentView = nil
                    self?.panel?.orderOut(nil)
                    self?.panel = nil
                    self?.hostingView = nil
                    _ = DesktopDockSpacerManager.restoreNormalAppIconOnAppExit()
                    completion()
                }
            }
        } else {
            panel?.contentView = nil
            panel?.orderOut(nil)
            panel = nil
            hostingView = nil
            _ = DesktopDockSpacerManager.restoreNormalAppIconOnAppExit()
            completion()
        }
    }

    // MARK: - 显示器、桌面空间与休眠唤醒监听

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

        let sleepObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.areScreensAsleep = true
                self.trackingTask?.cancel()
                self.trackingTask = nil
                self.updateVisibilityFlag()
                self.syncExternalProgressObserverFlag()
            }
        }

        let wakeObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.areScreensAsleep = false
                self.handleEnvironmentChange()
            }
        }

        environmentObservers = [screenObs, spaceObs, sleepObs, wakeObs]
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

    // MARK: - 启用与停用生命周期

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
        removePanelOcclusionObserver()
        invalidateCachedDockElements()
        panel?.contentView = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        lastAppliedFrame = .zero
        lastAppliedVisibility = false
        visibilityState.isVisible = false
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

    // MARK: - 悬浮面板创建与主窗口唤起

    private func removePanelOcclusionObserver() {
        if let panelOcclusionObserver {
            NotificationCenter.default.removeObserver(panelOcclusionObserver)
            self.panelOcclusionObserver = nil
        }
    }

    private func updateVisibilityFlag() {
        let panelVisible = !areScreensAsleep
            && lastAppliedVisibility
            && (panel?.occlusionState.contains(.visible) ?? true)
        if visibilityState.isVisible != panelVisible {
            visibilityState.isVisible = panelVisible
        }
    }

    var wantsExternalProgressUpdates: Bool {
        guard let model = appModel else { return false }
        return model.dockPlayerPrefs.isEnabled
            && model.dockPlayerPrefs.widthPreset != .compact
            && visibilityState.isVisible
    }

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
        removePanelOcclusionObserver()
        panelOcclusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: created,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateVisibilityFlag()
                self?.syncExternalProgressObserverFlag()
            }
        }
        refreshHostingRootView(targetSize: initialRect.size)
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
                visibilityState: visibilityState,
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

    // MARK: - 缓存辅助功能槽位几何追踪循环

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

    func syncExternalProgressObserverFlag() {
        guard let model = appModel else { return }
        let needsProgress = wantsExternalProgressUpdates || model.menuBar.isPopoverVisible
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
        guard !areScreensAsleep else { return }
        trackingTask = Task { @MainActor [weak self] in
            if initialDelayMs > 0 {
                try? await Task.sleep(for: .milliseconds(initialDelayMs))
            }
            var burstTicksRemaining = 24
            while !Task.isCancelled {
                guard let self,
                      !self.areScreensAsleep,
                      self.appModel?.dockPlayerPrefs.isEnabled == true else { break }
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
                // 仅在光标靠近且程序坞开启缩放或自动隐藏时使用高帧率，静止状态低频休眠。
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
                panel.orderOut(nil)
                lastAppliedVisibility = false
                updateVisibilityFlag()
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
            updateVisibilityFlag()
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

        // 放大跟踪期间复用已缓存节点，每满三十二帧或节点失效时重扫一次子元素。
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

        // 石英屏幕坐标系原点始终对应主屏幕左上角。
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

    // MARK: - 辅助功能属性值解包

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

// MARK: - 非激活程序坞面板与首击穿透宿主视图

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

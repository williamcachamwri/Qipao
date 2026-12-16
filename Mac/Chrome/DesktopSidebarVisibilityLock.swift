import AppKit
import SwiftUI

/// 锁定原生侧边栏展开状态，并移除工具栏自动注入的折叠与溢出按钮。
struct DesktopSidebarVisibilityLock: NSViewRepresentable {
    @Binding private var sidebarFrame: CGRect
    @Binding private var isSidebarCollapsed: Bool
    let navigationStamp: String
    let reservedBottomInset: CGFloat
    let isProfileActive: Bool
    let tracksSidebarFrame: Bool
    let onSidebarListClicked: () -> Void

    init(
        sidebarFrame: Binding<CGRect>,
        isSidebarCollapsed: Binding<Bool> = .constant(false),
        navigationStamp: String = "",
        reservedBottomInset: CGFloat = 0,
        isProfileActive: Bool = false,
        tracksSidebarFrame: Bool = true,
        onSidebarListClicked: @escaping () -> Void = {}
    ) {
        _sidebarFrame = sidebarFrame
        _isSidebarCollapsed = isSidebarCollapsed
        self.navigationStamp = navigationStamp
        self.reservedBottomInset = reservedBottomInset
        self.isProfileActive = isProfileActive
        self.tracksSidebarFrame = tracksSidebarFrame
        self.onSidebarListClicked = onSidebarListClicked
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            sidebarFrame: $sidebarFrame,
            isSidebarCollapsed: $isSidebarCollapsed,
            navigationStamp: navigationStamp,
            reservedBottomInset: reservedBottomInset,
            isProfileActive: isProfileActive,
            tracksSidebarFrame: tracksSidebarFrame,
            onSidebarListClicked: onSidebarListClicked
        )
    }

    func updateNSView(
        _ nsView: DesktopSidebarVisibilityProbe,
        context: Context
    ) {
        context.coordinator.sidebarFrame = $sidebarFrame
        context.coordinator.isSidebarCollapsed = $isSidebarCollapsed
        context.coordinator.reservedBottomInset = reservedBottomInset
        context.coordinator.isProfileActive = isProfileActive
        context.coordinator.tracksSidebarFrame = tracksSidebarFrame
        context.coordinator.onSidebarListClicked = onSidebarListClicked
        if context.coordinator.hasInstalledWindow {
            context.coordinator.refreshIfAttached(navigationStamp: navigationStamp)
        } else if let liveWindow = DesktopWindowLifetime.liveWindow(nsView.window) {
            context.coordinator.attach(to: liveWindow)
        }
    }

    func makeNSView(context: Context) -> DesktopSidebarVisibilityProbe {
        let probe = DesktopSidebarVisibilityProbe()
        probe.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return probe
    }

    static func dismantleNSView(
        _ nsView: DesktopSidebarVisibilityProbe,
        coordinator: Coordinator
    ) {
        nsView.windowDidChange = nil
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        private weak var installedWindow: NSWindow?
        var hasInstalledWindow: Bool { installedWindow != nil }
        private weak var installedSidebarItem: NSSplitViewItem?
        private weak var installedSplitView: NSSplitView?
        private weak var installedSidebarScrollView: NSScrollView?
        private var windowUpdateObserver: NSObjectProtocol?
        private var toolbarAddItemObserver: NSObjectProtocol?
        private var splitResizeObserver: NSObjectProtocol?
        private var windowCloseObserver: NSObjectProtocol?
        private var mouseMonitor: Any?
        private var deferredConfigurationTask: Task<Void, Never>?
        private var frameReportingTask: Task<Void, Never>?
        private var reportedSidebarFrame: CGRect?
        private var originalBottomContentInset: CGFloat?
        private var lastNavigationStamp: String
        private var didCompleteInitialConfig = false
        var sidebarFrame: Binding<CGRect>
        var isSidebarCollapsed: Binding<Bool>
        var reservedBottomInset: CGFloat
        var isProfileActive: Bool
        var tracksSidebarFrame: Bool
        var onSidebarListClicked: () -> Void

        init(
            sidebarFrame: Binding<CGRect>,
            isSidebarCollapsed: Binding<Bool>,
            navigationStamp: String,
            reservedBottomInset: CGFloat,
            isProfileActive: Bool,
            tracksSidebarFrame: Bool,
            onSidebarListClicked: @escaping () -> Void
        ) {
            self.sidebarFrame = sidebarFrame
            self.isSidebarCollapsed = isSidebarCollapsed
            self.lastNavigationStamp = navigationStamp
            self.reservedBottomInset = reservedBottomInset
            self.isProfileActive = isProfileActive
            self.tracksSidebarFrame = tracksSidebarFrame
            self.onSidebarListClicked = onSidebarListClicked
        }

        func refreshIfAttached(navigationStamp: String) {
            guard !didCompleteInitialConfig || navigationStamp != lastNavigationStamp else {
                return
            }
            lastNavigationStamp = navigationStamp
            configureWindow()
            scheduleDeferredSweep()
        }

        func attach(to window: NSWindow?) {
            let validWindow = DesktopWindowLifetime.liveWindow(window)
            guard installedWindow !== validWindow else {
                configureWindow()
                return
            }

            detach()
            guard let window = validWindow else { return }
            installedWindow = window

            windowCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.detach()
                }
            }

            windowUpdateObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    // 窗口缩放时合并延迟巡检，避免逐帧遍历标题栏与工具栏层级造成卡顿
                    self?.scheduleResizeSweep()
                }
            }

            toolbarAddItemObserver = NotificationCenter.default.addObserver(
                forName: NSToolbar.willAddItemNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                nonisolated(unsafe) let carried = notification
                MainActor.assumeIsolated {
                    guard let self,
                          let toolbar = carried.object as? NSToolbar,
                          toolbar === self.installedWindow?.toolbar else {
                        return
                    }
                    self.scheduleDeferredSweep()
                }
            }

            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self,
                          self.isProfileActive,
                          event.window === self.installedWindow,
                          let scrollView = self.installedSidebarScrollView else {
                        return
                    }
                    let localPoint = scrollView.convert(event.locationInWindow, from: nil)
                    let activeBounds = CGRect(
                        x: scrollView.bounds.minX,
                        y: scrollView.bounds.minY,
                        width: scrollView.bounds.width,
                        height: max(0, scrollView.bounds.height - self.reservedBottomInset)
                    )
                    if activeBounds.contains(localPoint) {
                        self.onSidebarListClicked()
                    }
                }
                return event
            }

            configureWindow()
            scheduleDeferredSweep()
        }

        private func scheduleDeferredSweep() {
            deferredConfigurationTask?.cancel()
            deferredConfigurationTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled else { return }
                self?.configureWindow()
                try? await Task.sleep(for: .milliseconds(45))
                guard !Task.isCancelled else { return }
                self?.configureWindow()
            }
        }

        private func scheduleResizeSweep() {
            deferredConfigurationTask?.cancel()
            deferredConfigurationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled else { return }
                self?.configureWindow()
            }
        }

        func detach() {
            deferredConfigurationTask?.cancel()
            deferredConfigurationTask = nil
            frameReportingTask?.cancel()
            frameReportingTask = nil

            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
            }
            windowCloseObserver = nil
            if let windowUpdateObserver {
                NotificationCenter.default.removeObserver(windowUpdateObserver)
            }
            windowUpdateObserver = nil
            if let toolbarAddItemObserver {
                NotificationCenter.default.removeObserver(toolbarAddItemObserver)
            }
            toolbarAddItemObserver = nil
            if let splitResizeObserver {
                NotificationCenter.default.removeObserver(splitResizeObserver)
            }
            splitResizeObserver = nil
            if let mouseMonitor {
                NSEvent.removeMonitor(mouseMonitor)
            }
            mouseMonitor = nil
            restoreOriginalBottomContentInset()
            installedSidebarItem = nil
            installedSplitView = nil
            installedSidebarScrollView = nil
            installedWindow = nil
            reportedSidebarFrame = nil
            originalBottomContentInset = nil
            didCompleteInitialConfig = false
        }

        private func configureWindow() {
            guard let window = installedWindow else { return }
            didCompleteInitialConfig = true
            if window.titlebarSeparatorStyle != .none {
                window.titlebarSeparatorStyle = .none
            }
            window.toolbar?.allowsUserCustomization = false
            removeSidebarToggle(from: window.toolbar)
            if let themeFrame = window.contentView?.superview {
                suppressSidebarAndOverflowControls(below: themeFrame)
            }

            guard tracksSidebarFrame else { return }

            if let installedSidebarItem,
               installedSidebarItem.viewController.view.window === window {
                configureSidebarItem(installedSidebarItem)
                return
            }
            installedSidebarItem = nil

            var configuredControllers = Set<ObjectIdentifier>()
            if let rootViewController = window.contentViewController {
                lockSidebarItems(
                    below: rootViewController,
                    configuredControllers: &configuredControllers
                )
            }
            if let contentView = window.contentView {
                lockSidebarItems(
                    below: contentView,
                    configuredControllers: &configuredControllers
                )
            }
        }

        private func removeSidebarToggle(from toolbar: NSToolbar?) {
            guard let toolbar else { return }

            let indexes = toolbar.items.indices.filter { index in
                let item = toolbar.items[index]
                let identifier = item.itemIdentifier
                if identifier == .toggleSidebar {
                    return true
                }
                let rawIdentifier = identifier.rawValue.lowercased()
                if rawIdentifier.contains("sidebar") && rawIdentifier.contains("toggle") {
                    return true
                }
                if let action = item.action, NSStringFromSelector(action).lowercased().contains("sidebar") {
                    return true
                }
                if let btn = item.view as? NSButton,
                   let action = btn.action,
                   NSStringFromSelector(action).lowercased().contains("sidebar") {
                    return true
                }
                return false
            }

            for index in indexes.reversed() {
                toolbar.removeItem(at: index)
            }
        }

        private func suppressSidebarAndOverflowControls(below view: NSView) {
            let cls = NSStringFromClass(type(of: view))
            if cls.contains("ClippedItems") || cls.contains("ToolbarOverflow") {
                if view.alphaValue > 0.001 {
                    view.alphaValue = 0
                }
                if let control = view as? NSControl, control.isEnabled {
                    control.isEnabled = false
                }
                return
            }

            if let button = view as? NSButton {
                let actionName = button.action.map { NSStringFromSelector($0).lowercased() } ?? ""
                let imageDesc = button.image?.description.lowercased() ?? ""
                let isSidebarButton = actionName.contains("togglesidebar")
                    || actionName.contains("togglefirstsidebar")
                    || imageDesc.contains("sidebar.left")
                    || imageDesc.contains("sidebar.leading")
                    || imageDesc.contains("sidebar.squares")
                if isSidebarButton {
                    if button.alphaValue > 0.001 {
                        button.alphaValue = 0
                    }
                    if button.isEnabled {
                        button.isEnabled = false
                    }
                    return
                }
            }

            // 仅扫描标题栏与工具栏层级，不递归主内容视图或分栏视图。
            if view === installedWindow?.contentView || view is NSSplitView {
                return
            }
            for subview in view.subviews {
                suppressSidebarAndOverflowControls(below: subview)
            }
        }

        private func lockSidebarItems(
            below viewController: NSViewController,
            configuredControllers: inout Set<ObjectIdentifier>
        ) {
            if let splitViewController = viewController as? NSSplitViewController {
                lockSidebarItems(
                    in: splitViewController,
                    configuredControllers: &configuredControllers
                )
            }

            for child in viewController.children {
                lockSidebarItems(
                    below: child,
                    configuredControllers: &configuredControllers
                )
            }
        }

        private func lockSidebarItems(
            below view: NSView,
            configuredControllers: inout Set<ObjectIdentifier>
        ) {
            if let splitView = view as? NSSplitView,
               let splitViewController = splitView.delegate
                as? NSSplitViewController {
                lockSidebarItems(
                    in: splitViewController,
                    configuredControllers: &configuredControllers
                )
            }

            for subview in view.subviews {
                lockSidebarItems(
                    below: subview,
                    configuredControllers: &configuredControllers
                )
            }
        }

        private func lockSidebarItems(
            in splitViewController: NSSplitViewController,
            configuredControllers: inout Set<ObjectIdentifier>
        ) {
            let identifier = ObjectIdentifier(splitViewController)
            guard configuredControllers.insert(identifier).inserted else {
                return
            }

            observeSplitViewIfNeeded(splitViewController.splitView)

            for item in splitViewController.splitViewItems
            where item.behavior == .sidebar {
                installedSidebarItem = item
                configureSidebarItem(item)
            }
        }

        private func observeSplitViewIfNeeded(_ splitView: NSSplitView) {
            guard installedSplitView !== splitView else { return }
            if let splitResizeObserver {
                NotificationCenter.default.removeObserver(splitResizeObserver)
                self.splitResizeObserver = nil
            }
            installedSplitView = splitView
            splitResizeObserver = NotificationCenter.default.addObserver(
                forName: NSSplitView.didResizeSubviewsNotification,
                object: splitView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.removeSidebarToggle(from: self.installedWindow?.toolbar)
                    if let item = self.installedSidebarItem {
                        self.syncSidebarState(of: item)
                    }
                }
            }
        }

        private func configureSidebarItem(_ item: NSSplitViewItem) {
            if item.isCollapsed {
                item.isCollapsed = false
            }
            if item.canCollapse {
                item.canCollapse = false
            }
            if item.canCollapseFromWindowResize {
                item.canCollapseFromWindowResize = false
            }
            if item.isSpringLoaded {
                item.isSpringLoaded = false
            }
            if item.minimumThickness < 200 {
                item.minimumThickness = 200
            }

            reserveFooterSpace(below: item.viewController.view)
            if isProfileActive,
               let table = installedSidebarScrollView?.documentView as? NSTableView,
               table.selectedRow >= 0 {
                table.deselectAll(nil)
            }
            syncSidebarState(of: item)
        }

        private func syncSidebarState(of item: NSSplitViewItem) {
            let collapsed = item.isCollapsed
            if isSidebarCollapsed.wrappedValue != collapsed {
                isSidebarCollapsed.wrappedValue = collapsed
            }
            if !collapsed && tracksSidebarFrame {
                reportFrame(of: item)
            }
        }

        private func reserveFooterSpace(below view: NSView) {
            guard let scrollView = firstScrollView(below: view) else { return }

            if installedSidebarScrollView !== scrollView {
                restoreOriginalBottomContentInset()
                installedSidebarScrollView = scrollView
                originalBottomContentInset = scrollView.contentInsets.bottom
            }

            var contentInsets = scrollView.contentInsets
            contentInsets.bottom = (originalBottomContentInset ?? 0)
                + reservedBottomInset
            guard abs(scrollView.contentInsets.bottom - contentInsets.bottom)
                > .ulpOfOne else {
                return
            }
            scrollView.contentInsets = contentInsets
        }

        private func firstScrollView(below view: NSView) -> NSScrollView? {
            if let scrollView = view as? NSScrollView {
                return scrollView
            }

            for subview in view.subviews {
                if let scrollView = firstScrollView(below: subview) {
                    return scrollView
                }
            }
            return nil
        }

        private func restoreOriginalBottomContentInset() {
            guard let scrollView = installedSidebarScrollView,
                  let originalBottomContentInset else {
                return
            }

            var contentInsets = scrollView.contentInsets
            contentInsets.bottom = originalBottomContentInset
            scrollView.contentInsets = contentInsets
        }

        private func reportFrame(of item: NSSplitViewItem) {
            guard let contentView = installedWindow?.contentView else { return }

            let sidebarView = item.viewController.view
            let frame = sidebarView.convert(sidebarView.bounds, to: contentView)
            guard frame.width > 0,
                  frame.height > 0,
                  reportedSidebarFrame != frame else {
                return
            }

            reportedSidebarFrame = frame
            frameReportingTask?.cancel()
            frameReportingTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled,
                      self?.reportedSidebarFrame == frame else {
                    return
                }
                self?.sidebarFrame.wrappedValue = frame
            }
        }
    }
}

final class DesktopSidebarVisibilityProbe: NSView {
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

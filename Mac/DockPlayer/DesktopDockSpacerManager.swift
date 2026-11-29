import AppKit
import CoreFoundation
import Foundation
import Support

/// Safely manages Qipao's pure `spacer-tile` slot inside `com.apple.dock` (`persistent-apps`)
/// across all macOS displays, Retina scales, Dock sizes (`16pt–128pt`), Magnification, Auto-Hide,
/// and Bottom / Left / Right Dock orientations with ZERO running-indicator dot (`•`).
@MainActor
enum DesktopDockSpacerManager {
    private static var dockDomain: CFString { "com.apple.dock" as CFString }
    private static var persistentAppsKey: CFString { "persistent-apps" as CFString }
    private static var recentAppsKey: CFString { "recent-apps" as CFString }
    private static let didAutoPinDefaultsKey = "qipao.dockMiniPlayer.didAutoPin"
    private static let userHadPinnedDefaultsKey = "qipao.dockMiniPlayer.userHadPinned"
    private static let exitRestoredPinDefaultsKey = "qipao.dockMiniPlayer.exitRestoredPin"
    private static let spacerStartIndexDefaultsKey = "qipao.dockMiniPlayer.spacerStartIndex"

    static var currentDockOrientation: String {
        UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") ?? "bottom"
    }

    /// On vertical Left/Right Docks, only `2` compact vertical tiles (or `2` minimum) are needed so the vertical
    /// Dock doesn't stretch unnecessarily tall; on horizontal Bottom Docks, uses the user's chosen `2 / 3 / 4` tiles.
    static func effectiveSlotTiles(for preset: DockMiniPlayerWidthPreset, orientation: String? = nil) -> Int {
        let orient = orientation ?? currentDockOrientation
        if orient == "left" || orient == "right" {
            return 2
        }
        return preset.totalSlotTiles
    }

    static var savedSpacerStartIndex: Int? {
        guard UserDefaults.standard.object(forKey: spacerStartIndexDefaultsKey) != nil else {
            return nil
        }
        return UserDefaults.standard.integer(forKey: spacerStartIndexDefaultsKey)
    }

    /// Ensures exact `totalSlotTiles` pure `spacer-tile` items exist in `persistent-apps` (with zero `气泡音` `file-tile`)
    /// and cleans any `气泡音` tile out of `recent-apps`. Reloads `Dock` ONLY if a change was actually needed.
    @discardableResult
    static func ensureSpacersInstalled(totalSlotTiles: Int) -> Bool {
        CFPreferencesAppSynchronize(dockDomain)
        guard let rawArray = CFPreferencesCopyAppValue(persistentAppsKey, dockDomain) as? [[String: Any]] else {
            return false
        }

        let bundleID = Bundle.main.bundleIdentifier ?? "local.qipao.desktop"
        let appURLString = Bundle.main.bundleURL.absoluteString
        let wasAutoPinned = UserDefaults.standard.bool(forKey: didAutoPinDefaultsKey)
            || UserDefaults.standard.bool(forKey: exitRestoredPinDefaultsKey)
        var needsDockReload = false

        if let result = DockSpacerLayoutPlanner.planInstall(
            existing: rawArray,
            totalSlotTiles: totalSlotTiles,
            knownSpacerStartIndex: savedSpacerStartIndex,
            wasAutoPinnedPreviously: wasAutoPinned,
            bundleID: bundleID,
            appURLString: appURLString
        ) {
            UserDefaults.standard.set(result.spacerStartIndex, forKey: spacerStartIndexDefaultsKey)
            if result.replacedUserPinnedTile {
                UserDefaults.standard.set(true, forKey: userHadPinnedDefaultsKey)
            }
            UserDefaults.standard.set(false, forKey: didAutoPinDefaultsKey)
            UserDefaults.standard.set(false, forKey: exitRestoredPinDefaultsKey)
            CFPreferencesSetAppValue(persistentAppsKey, result.updatedApps as CFArray, dockDomain)
            needsDockReload = true
        } else if savedSpacerStartIndex == nil,
                  let lastIdx = rawArray.indices.last,
                  DockSpacerLayoutPlanner.isAnySpacerTile(rawArray[lastIdx]) {
            var runStart = lastIdx
            while runStart > 0 && DockSpacerLayoutPlanner.isAnySpacerTile(rawArray[runStart - 1]) {
                runStart -= 1
            }
            UserDefaults.standard.set(runStart, forKey: spacerStartIndexDefaultsKey)
        }

        if let rawRecents = CFPreferencesCopyAppValue(recentAppsKey, dockDomain) as? [[String: Any]],
           let cleanedRecents = DockSpacerLayoutPlanner.planCleanedRecents(
               existingRecents: rawRecents,
               bundleID: bundleID,
               appURLString: appURLString
           ) {
            CFPreferencesSetAppValue(recentAppsKey, cleanedRecents as CFArray, dockDomain)
            needsDockReload = true
        }

        guard needsDockReload else { return false }
        CFPreferencesAppSynchronize(dockDomain)
        reloadDockProcess()
        return true
    }

    /// Removes Qipao's pure `spacer-tile` block (and restores `气泡音`'s `file-tile` if user had manually pinned it).
    @discardableResult
    static func removeAllQipaoSpacers() -> Bool {
        CFPreferencesAppSynchronize(dockDomain)
        guard let rawArray = CFPreferencesCopyAppValue(persistentAppsKey, dockDomain) as? [[String: Any]] else {
            return false
        }

        let bundleID = Bundle.main.bundleIdentifier ?? "local.qipao.desktop"
        let appURLString = Bundle.main.bundleURL.absoluteString
        let restoreUserPin = UserDefaults.standard.bool(forKey: userHadPinnedDefaultsKey)

        guard let cleaned = DockSpacerLayoutPlanner.planRemoval(
            existing: rawArray,
            knownSpacerStartIndex: savedSpacerStartIndex,
            restorePinnedQipaoTile: restoreUserPin,
            bundleID: bundleID,
            appURLString: appURLString
        ) else {
            return false
        }

        UserDefaults.standard.removeObject(forKey: spacerStartIndexDefaultsKey)
        UserDefaults.standard.set(false, forKey: userHadPinnedDefaultsKey)
        UserDefaults.standard.set(false, forKey: didAutoPinDefaultsKey)
        UserDefaults.standard.set(false, forKey: exitRestoredPinDefaultsKey)
        CFPreferencesSetAppValue(persistentAppsKey, cleaned as CFArray, dockDomain)
        CFPreferencesAppSynchronize(dockDomain)
        reloadDockProcess()
        return true
    }

    /// Collapses Qipao's `spacer-tile` cavity back into a single normal `气泡音` app icon upon app exit (`⌘Q` / `SIGTERM`),
    /// eliminating any empty Dock gap while keeping `气泡音` ready in the Dock for the next launch.
    @discardableResult
    static func restoreNormalAppIconOnAppExit() -> Bool {
        CFPreferencesAppSynchronize(dockDomain)
        guard let rawArray = CFPreferencesCopyAppValue(persistentAppsKey, dockDomain) as? [[String: Any]] else {
            return false
        }

        let bundleID = Bundle.main.bundleIdentifier ?? "local.qipao.desktop"
        let preferredURL: URL = {
            let currentBundle = Bundle.main.bundleURL
            if FileManager.default.fileExists(atPath: currentBundle.path) {
                return currentBundle
            }
            return URL(fileURLWithPath: "/Applications/气泡音.app")
        }()

        guard let restored = DockSpacerLayoutPlanner.planExitRestoreIcon(
            existing: rawArray,
            knownSpacerStartIndex: savedSpacerStartIndex,
            bundleID: bundleID,
            appURLString: preferredURL.absoluteString
        ) else {
            return false
        }

        if !UserDefaults.standard.bool(forKey: userHadPinnedDefaultsKey) {
            UserDefaults.standard.set(true, forKey: exitRestoredPinDefaultsKey)
        }
        UserDefaults.standard.removeObject(forKey: spacerStartIndexDefaultsKey)
        CFPreferencesSetAppValue(persistentAppsKey, restored as CFArray, dockDomain)
        CFPreferencesAppSynchronize(dockDomain)
        reloadDockProcess()
        return true
    }

    /// Resolves the `persistent-apps` start index of Qipao's contiguous `spacer-tile` run.
    static func resolvedSpacerStartIndex(in apps: [[String: Any]], totalSlotTiles: Int) -> Int {
        if let saved = savedSpacerStartIndex,
           saved >= 0, saved < apps.count,
           DockSpacerLayoutPlanner.isAnySpacerTile(apps[saved]) {
            return saved
        }
        if let lastIdx = apps.indices.last, DockSpacerLayoutPlanner.isAnySpacerTile(apps[lastIdx]) {
            var runStart = lastIdx
            while runStart > 0 && DockSpacerLayoutPlanner.isAnySpacerTile(apps[runStart - 1]) {
                runStart -= 1
            }
            return runStart
        }
        return max(0, apps.count - totalSlotTiles)
    }

    /// Identifies which connected `NSScreen` currently hosts the macOS Dock (even on multi-monitor setups
    /// where `NSScreen.main` is a secondary display without the Dock!).
    static func resolveDockHostScreen(orientation: String, autohide: Bool) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        if screens.count == 1 { return screens[0] }

        if !autohide {
            switch orientation {
            case "left":
                if let match = screens.max(by: { ($0.visibleFrame.minX - $0.frame.minX) < ($1.visibleFrame.minX - $1.frame.minX) }),
                   (match.visibleFrame.minX - match.frame.minX) > 8 {
                    return match
                }
            case "right":
                if let match = screens.max(by: { ($0.frame.maxX - $0.visibleFrame.maxX) < ($1.frame.maxX - $1.visibleFrame.maxX) }),
                   (match.frame.maxX - match.visibleFrame.maxX) > 8 {
                    return match
                }
            default:
                if let match = screens.max(by: { ($0.visibleFrame.minY - $0.frame.minY) < ($1.visibleFrame.minY - $1.frame.minY) }),
                   (match.visibleFrame.minY - match.frame.minY) > 8 {
                    return match
                }
            }
        }

        // When auto-hide is ON, macOS Dock can summon onto whichever bottom display the cursor dwells on
        let mouse = NSEvent.mouseLocation
        if let cursorScreen = screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(mouse) }) {
            return cursorScreen
        }
        return screens.first
    }

    /// Exact fallback Dock Card rect (in AppKit screen coordinates) computed from `com.apple.dock` + `NSWorkspace`
    /// when Accessibility (`AXIsProcessTrusted`) has not been granted yet. Supports all `tilesize` (`16pt–128pt`),
    /// multi-monitor coordinates, and Bottom / Left / Right orientations.
    static func fallbackAppKitSlotRect(totalSlotTiles: Int, preferredPreset: DockMiniPlayerWidthPreset = .compact) -> NSRect? {
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let orientation = dockDefaults?.string(forKey: "orientation") ?? "bottom"
        let autohide = dockDefaults?.bool(forKey: "autohide") ?? false
        guard let screen = resolveDockHostScreen(orientation: orientation, autohide: autohide) else { return nil }

        let rawTileSize = dockDefaults?.object(forKey: "tilesize") != nil
            ? dockDefaults!.double(forKey: "tilesize")
            : 48.0
        let tileSize = CGFloat(max(16.0, min(rawTileSize, 128.0)))
        let apps = (dockDefaults?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        let recents = (dockDefaults?.array(forKey: "recent-apps") as? [[String: Any]]) ?? []
        let others = (dockDefaults?.array(forKey: "persistent-others") as? [[String: Any]]) ?? []
        let showRecents = (dockDefaults?.object(forKey: "show-recents") as? Bool) ?? true

        let slotStartIdx = resolvedSpacerStartIndex(in: apps, totalSlotTiles: totalSlotTiles)

        var remainingPinnedPaths: [String] = ["/System/Library/CoreServices/Finder.app"]
        var remainingPinnedBundleIDs: [String] = ["com.apple.finder"]
        for item in apps {
            guard let td = item["tile-data"] as? [String: Any] else { continue }
            if let fd = td["file-data"] as? [String: Any],
               let rawURL = fd["_CFURLString"] as? String,
               let parsed = URL(string: rawURL) {
                remainingPinnedPaths.append(parsed.standardizedFileURL.path)
            }
            if let bid = td["bundle-identifier"] as? String, !bid.isEmpty {
                remainingPinnedBundleIDs.append(bid)
            }
        }

        var middleSectionKeys: [String] = []
        let runningRegular = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        for app in runningRegular {
            let path = app.bundleURL?.standardizedFileURL.path ?? ""
            let bid = app.bundleIdentifier ?? ""
            if !path.isEmpty, let pIdx = remainingPinnedPaths.firstIndex(of: path) {
                remainingPinnedPaths.remove(at: pIdx)
                if let bIdx = remainingPinnedBundleIDs.firstIndex(of: bid) {
                    remainingPinnedBundleIDs.remove(at: bIdx)
                }
                continue
            }
            if !bid.isEmpty, let bIdx = remainingPinnedBundleIDs.firstIndex(of: bid) {
                remainingPinnedBundleIDs.remove(at: bIdx)
                continue
            }
            let uniqueToken = !path.isEmpty ? path : "\(app.processIdentifier)"
            if !middleSectionKeys.contains(uniqueToken) {
                middleSectionKeys.append(uniqueToken)
            }
        }

        if showRecents {
            var allPinnedPaths = Set<String>(["/System/Library/CoreServices/Finder.app"])
            var allPinnedBids = Set<String>(["com.apple.finder", "local.qipao.desktop"])
            for item in apps {
                guard let td = item["tile-data"] as? [String: Any] else { continue }
                if let bid = td["bundle-identifier"] as? String { allPinnedBids.insert(bid) }
                if let fd = td["file-data"] as? [String: Any],
                   let s = fd["_CFURLString"] as? String,
                   let u = URL(string: s) {
                    allPinnedPaths.insert(u.standardizedFileURL.path)
                }
            }
            for item in recents {
                guard let td = item["tile-data"] as? [String: Any] else { continue }
                let bid = td["bundle-identifier"] as? String ?? ""
                let path = ((td["file-data"] as? [String: Any])?["_CFURLString"] as? String)
                    .flatMap(URL.init(string:))?.standardizedFileURL.path ?? ""
                if bid == "local.qipao.desktop" || path.contains("气泡音.app") {
                    continue
                }
                let isAlreadyPinned = !path.isEmpty
                    ? allPinnedPaths.contains(path)
                    : (!bid.isEmpty && allPinnedBids.contains(bid))
                if isAlreadyPinned {
                    continue
                }
                let token = !path.isEmpty ? path : bid
                if !token.isEmpty && !middleSectionKeys.contains(token) {
                    middleSectionKeys.append(token)
                }
            }
        }

        let middleCount = middleSectionKeys.count
        let totalTiles = CGFloat(1 + apps.count + middleCount + others.count + 1)
        let pitch = tileSize + 2.0
        let separatorCount: CGFloat = middleCount > 0 ? 2.0 : 1.0
        let separatorWidth = tileSize * 0.4725
        let dockEndCapPadding: CGFloat = 6.2
        let rawBarLength = totalTiles * pitch + separatorCount * separatorWidth + dockEndCapPadding

        if orientation == "bottom" {
            // If Dock has so many icons it fills the screen width, macOS scales pitch down proportionally to fit
            let maxBarWidth = screen.frame.width - 16.0
            let scaleFactor = rawBarLength > maxBarWidth ? (maxBarWidth / rawBarLength) : 1.0
            let effectivePitch = pitch * scaleFactor
            let effectiveTileSize = tileSize * scaleFactor
            let effectiveBarWidth = min(rawBarLength, maxBarWidth)

            let barStartX = screen.frame.midX - effectiveBarWidth / 2.0
            let slotX = barStartX + 3.1 * scaleFactor + CGFloat(slotStartIdx + 1) * effectivePitch
            let outerTileInset = max(2.5, (effectivePitch - effectiveTileSize * 0.85) / 2.0)
            let cardWidth = max(56.0, CGFloat(totalSlotTiles) * effectivePitch - outerTileInset * 2.0)
            let glassHeight = effectiveTileSize + max(9.0, effectiveTileSize * 0.325)
            let glassCenterY = screen.frame.minY + 5.5 + glassHeight / 2.0
            let cardHeight = max(26.0, (glassHeight * 0.717).rounded(.toNearestOrEven))
            let cardY = glassCenterY - cardHeight / 2.0
            let clampedX = min(max(screen.frame.minX + 6.0, slotX + outerTileInset), screen.frame.maxX - cardWidth - 6.0)
            return NSRect(
                x: clampedX.rounded(.toNearestOrEven),
                y: cardY.rounded(.toNearestOrEven),
                width: cardWidth.rounded(.toNearestOrEven),
                height: cardHeight
            )
        } else {
            // Vertical Left or Right Dock: compute exact vertical Y of the reserved slot & dock sleek card right beside it
            let maxBarHeight = screen.frame.height - 48.0
            let scaleFactor = rawBarLength > maxBarHeight ? (maxBarHeight / rawBarLength) : 1.0
            let effectivePitch = pitch * scaleFactor
            let barTopY = screen.frame.midY + min(rawBarLength, maxBarHeight) / 2.0
            let slotCenterY = barTopY - 3.1 * scaleFactor - (CGFloat(slotStartIdx + 1) + CGFloat(totalSlotTiles) * 0.5) * effectivePitch

            let cardHeight: CGFloat = max(36.0, min(tileSize * 0.95, 44.0))
            let cardWidth: CGFloat = {
                switch preferredPreset {
                case .compact: return cardHeight * 2.0
                case .standard: return cardHeight * 3.1
                case .wide: return cardHeight * 4.2
                }
            }()
            let dockThickness = max(tileSize + 16.0, orientation == "left"
                ? (screen.visibleFrame.minX - screen.frame.minX)
                : (screen.frame.maxX - screen.visibleFrame.maxX))
            let cardX = orientation == "left"
                ? (screen.frame.minX + dockThickness + 6.0)
                : (screen.frame.maxX - dockThickness - cardWidth - 6.0)
            let clampedY = min(max(screen.frame.minY + 12.0, slotCenterY - cardHeight / 2.0), screen.frame.maxY - cardHeight - 36.0)
            return NSRect(
                x: cardX.rounded(.toNearestOrEven),
                y: clampedY.rounded(.toNearestOrEven),
                width: cardWidth.rounded(.toNearestOrEven),
                height: cardHeight.rounded(.toNearestOrEven)
            )
        }
    }

    private static func reloadDockProcess() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        proc.arguments = ["Dock"]
        try? proc.run()
    }
}

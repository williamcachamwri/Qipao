import AppKit
import CoreFoundation
import Foundation
import Support

/// Safely manages Qipao's pure `spacer-tile` slot inside `com.apple.dock` (`persistent-apps`)
/// so `Dock.app` reserves exact horizontal space with ZERO running-indicator dot (`•`).
@MainActor
enum DesktopDockSpacerManager {
    private static var dockDomain: CFString { "com.apple.dock" as CFString }
    private static var persistentAppsKey: CFString { "persistent-apps" as CFString }
    private static var recentAppsKey: CFString { "recent-apps" as CFString }
    private static let didAutoPinDefaultsKey = "qipao.dockMiniPlayer.didAutoPin"
    private static let userHadPinnedDefaultsKey = "qipao.dockMiniPlayer.userHadPinned"
    private static let spacerStartIndexDefaultsKey = "qipao.dockMiniPlayer.spacerStartIndex"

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
        CFPreferencesSetAppValue(persistentAppsKey, cleaned as CFArray, dockDomain)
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

    /// Exact fallback Dock Card rect (in AppKit screen coordinates) computed from `com.apple.dock` + `NSWorkspace`
    /// when Accessibility (`AXIsProcessTrusted`) has not been granted yet.
    static func fallbackAppKitSlotRect(totalSlotTiles: Int) -> NSRect? {
        guard let screen = NSScreen.main else { return nil }
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let orientation = dockDefaults?.string(forKey: "orientation") ?? "bottom"
        let tileSize = CGFloat(max(32.0, min(dockDefaults?.double(forKey: "tilesize") ?? 48.0, 96.0)))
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
        let totalBarWidth = totalTiles * pitch + separatorCount * separatorWidth + dockEndCapPadding

        if orientation == "bottom" {
            let barStartX = screen.frame.midX - totalBarWidth / 2.0
            let slotX = barStartX + 3.1 + CGFloat(slotStartIdx + 1) * pitch
            let outerTileInset = max(3.5, (pitch - tileSize * 0.85) / 2.0)
            let cardWidth = CGFloat(totalSlotTiles) * pitch - outerTileInset * 2.0
            let glassHeight = tileSize + 13.0
            let glassCenterY = screen.frame.minY + 5.5 + glassHeight / 2.0
            let cardHeight = (glassHeight * 0.717).rounded(.toNearestOrEven)
            let cardY = glassCenterY - cardHeight / 2.0
            return NSRect(
                x: (slotX + outerTileInset).rounded(.toNearestOrEven),
                y: cardY.rounded(.toNearestOrEven),
                width: cardWidth.rounded(.toNearestOrEven),
                height: cardHeight
            )
        } else if orientation == "left" {
            let barX = max(68.0, screen.visibleFrame.minX - screen.frame.minX + 8.0)
            return NSRect(x: screen.frame.minX + barX, y: screen.frame.midY - 20.0, width: 84.0, height: 42.0)
        } else {
            let rightInset = max(68.0, screen.frame.maxX - screen.visibleFrame.maxX + 8.0)
            return NSRect(x: screen.frame.maxX - rightInset - 84.0, y: screen.frame.midY - 20.0, width: 84.0, height: 42.0)
        }
    }

    private static func reloadDockProcess() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        proc.arguments = ["Dock"]
        try? proc.run()
    }
}

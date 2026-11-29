import Foundation

/// Pure, lossless plist array planner for `com.apple.dock` (`persistent-apps`).
/// Reserves pure `spacer-tile` slots (with `NSApp.activationPolicy == .accessory` while Dock Mini-Player is active)
/// so macOS `Dock.app` NEVER draws a running-indicator dot (`•`) underneath the embedded Mini-Player card.
public enum DockSpacerLayoutPlanner {
    public struct InstallResult {
        public let updatedApps: [[String: Any]]
        public let spacerStartIndex: Int
        public let replacedUserPinnedTile: Bool
    }

    /// Computes the updated `persistent-apps` array with exact `totalSlotTiles` (`2`, `3`, or `4`) `spacer-tile` items
    /// and zero `气泡音` `file-tile` (eliminating the `•` running indicator dot).
    /// Returns `nil` when `existing` already has exact `totalSlotTiles` spacers at `knownSpacerStartIndex` and no `气泡音` tile.
    public static func planInstall(
        existing: [[String: Any]],
        totalSlotTiles: Int,
        knownSpacerStartIndex: Int?,
        wasAutoPinnedPreviously: Bool,
        bundleID: String,
        appURLString: String
    ) -> InstallResult? {
        let targetTiles = max(2, min(totalSlotTiles, 5))

        // Case 1: `气泡音` `file-tile` is currently in `persistent-apps` -> replace it (+ any adjacent spacers) with `targetTiles` pure spacers
        if let qipaoIdx = findQipaoIndex(in: existing, bundleID: bundleID, appURLString: appURLString) {
            let userHadPinned = !wasAutoPinnedPreviously
            let trailingSpacers = countContiguousSpacers(in: existing, startingAt: qipaoIdx + 1)
            var updated = existing
            updated.removeSubrange(qipaoIdx..<(qipaoIdx + 1 + trailingSpacers))
            let spacers = (0..<targetTiles).map { _ in makeSpacerTile() }
            updated.insert(contentsOf: spacers, at: qipaoIdx)
            return InstallResult(
                updatedApps: updated,
                spacerStartIndex: qipaoIdx,
                replacedUserPinnedTile: userHadPinned
            )
        }

        // Case 2: Already in pure-spacer mode at `knownSpacerStartIndex`
        if let startIdx = knownSpacerStartIndex,
           startIdx >= 0, startIdx < existing.count,
           isAnySpacerTile(existing[startIdx]) {
            let currentRun = countContiguousSpacers(in: existing, startingAt: startIdx)
            if currentRun == targetTiles {
                return nil // Already exact — zero Dock restart needed!
            }
            var updated = existing
            updated.removeSubrange(startIdx..<(startIdx + currentRun))
            let spacers = (0..<targetTiles).map { _ in makeSpacerTile() }
            updated.insert(contentsOf: spacers, at: startIdx)
            return InstallResult(
                updatedApps: updated,
                spacerStartIndex: startIdx,
                replacedUserPinnedTile: false
            )
        }

        // Fallback scan: check if trailing end of `persistent-apps` already has contiguous spacers from an earlier session
        if let lastIdx = existing.indices.last, isAnySpacerTile(existing[lastIdx]) {
            var runStart = lastIdx
            while runStart > 0 && isAnySpacerTile(existing[runStart - 1]) {
                runStart -= 1
            }
            let currentRun = existing.count - runStart
            if currentRun == targetTiles {
                return nil
            }
            var updated = existing
            updated.removeSubrange(runStart..<existing.count)
            let spacers = (0..<targetTiles).map { _ in makeSpacerTile() }
            updated.insert(contentsOf: spacers, at: runStart)
            return InstallResult(
                updatedApps: updated,
                spacerStartIndex: runStart,
                replacedUserPinnedTile: false
            )
        }

        // Case 3: Brand-new install when `气泡音` was never pinned in `persistent-apps`
        var updated = existing
        let insertIdx = updated.count
        let spacers = (0..<targetTiles).map { _ in makeSpacerTile() }
        updated.append(contentsOf: spacers)
        return InstallResult(
            updatedApps: updated,
            spacerStartIndex: insertIdx,
            replacedUserPinnedTile: false
        )
    }

    /// Removes Qipao's contiguous `spacer-tile` block at `knownSpacerStartIndex` (or trailing end)
    /// and restores `气泡音`'s `file-tile` if the user had pinned `气泡音` manually prior to enabling Dock Mode.
    public static func planRemoval(
        existing: [[String: Any]],
        knownSpacerStartIndex: Int?,
        restorePinnedQipaoTile: Bool,
        bundleID: String,
        appURLString: String
    ) -> [[String: Any]]? {
        var cleaned = existing
        var targetIndex: Int?

        if let qIdx = findQipaoIndex(in: cleaned, bundleID: bundleID, appURLString: appURLString) {
            let trailing = countContiguousSpacers(in: cleaned, startingAt: qIdx + 1)
            if trailing > 0 {
                cleaned.removeSubrange((qIdx + 1)..<(qIdx + 1 + trailing))
            }
            if !restorePinnedQipaoTile {
                cleaned.remove(at: qIdx)
            }
            return cleaned.count == existing.count ? nil : cleaned
        }

        if let startIdx = knownSpacerStartIndex,
           startIdx >= 0, startIdx < cleaned.count,
           isAnySpacerTile(cleaned[startIdx]) {
            let run = countContiguousSpacers(in: cleaned, startingAt: startIdx)
            cleaned.removeSubrange(startIdx..<(startIdx + run))
            targetIndex = startIdx
        } else if let lastIdx = cleaned.indices.last, isAnySpacerTile(cleaned[lastIdx]) {
            var runStart = lastIdx
            while runStart > 0 && isAnySpacerTile(cleaned[runStart - 1]) {
                runStart -= 1
            }
            cleaned.removeSubrange(runStart..<cleaned.count)
            targetIndex = runStart
        }

        guard let removedAt = targetIndex else {
            return nil
        }

        if restorePinnedQipaoTile {
            let pinEntry = makeQipaoFileTile(bundleID: bundleID, appURLString: appURLString)
            cleaned.insert(pinEntry, at: min(removedAt, cleaned.count))
        }

        return cleaned
    }

    /// Used when Qipao terminates while Dock Mini-Player is enabled:
    /// Atomically collapses all Qipao `spacer-tile` items back into a single normal `气泡音` `file-tile`
    /// so the Dock NEVER shows an empty hole while the app is closed and always keeps `气泡音`'s normal icon ready to click!
    public static func planExitRestoreIcon(
        existing: [[String: Any]],
        knownSpacerStartIndex: Int?,
        bundleID: String,
        appURLString: String
    ) -> [[String: Any]]? {
        return planRemoval(
            existing: existing,
            knownSpacerStartIndex: knownSpacerStartIndex,
            restorePinnedQipaoTile: true,
            bundleID: bundleID,
            appURLString: appURLString
        )
    }

    private static func makeQipaoFileTile(bundleID: String, appURLString: String) -> [String: Any] {
        [
            "tile-type": "file-tile",
            "tile-data": [
                "bundle-identifier": bundleID,
                "file-label": "气泡音",
                "file-type": 41,
                "file-data": [
                    "_CFURLString": appURLString,
                    "_CFURLStringType": 15
                ]
            ] as [String: Any]
        ]
    }

    /// Strips any duplicate `气泡音` entries from `recent-apps` while Dock Mini-Player is active.
    public static func planCleanedRecents(
        existingRecents: [[String: Any]],
        bundleID: String,
        appURLString: String
    ) -> [[String: Any]]? {
        var filtered = existingRecents
        var removedAny = false
        while let idx = findQipaoIndex(in: filtered, bundleID: bundleID, appURLString: appURLString) {
            filtered.remove(at: idx)
            removedAny = true
        }
        return removedAny ? filtered : nil
    }

    public static func isAnySpacerTile(_ item: [String: Any]) -> Bool {
        guard let tileType = item["tile-type"] as? String else { return false }
        return tileType == "spacer-tile" || tileType == "small-spacer-tile" || tileType == "flex-spacer-tile"
    }

    public static func countContiguousSpacers(in array: [[String: Any]], startingAt startIndex: Int) -> Int {
        guard startIndex >= 0, startIndex < array.count else { return 0 }
        var idx = startIndex
        while idx < array.count, isAnySpacerTile(array[idx]) {
            idx += 1
        }
        return idx - startIndex
    }

    public static func findQipaoIndex(
        in array: [[String: Any]],
        bundleID: String,
        appURLString: String
    ) -> Int? {
        for (idx, item) in array.enumerated() {
            guard let tileData = item["tile-data"] as? [String: Any] else { continue }
            if let bid = tileData["bundle-identifier"] as? String, bid == bundleID {
                return idx
            }
            if let label = tileData["file-label"] as? String, label == "气泡音" {
                return idx
            }
            if let fileData = tileData["file-data"] as? [String: Any],
               let urlStr = fileData["_CFURLString"] as? String,
               (urlStr == appURLString || urlStr.contains("%E6%B0%94%E6%B3%A1%E9%9F%B3.app") || urlStr.contains("气泡音.app")) {
                return idx
            }
        }
        return nil
    }

    private static func makeSpacerTile() -> [String: Any] {
        [
            "tile-type": "spacer-tile",
            "tile-data": ["file-label": ""] as [String: Any]
        ]
    }
}

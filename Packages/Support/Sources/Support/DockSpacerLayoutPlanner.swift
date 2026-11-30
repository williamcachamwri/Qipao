import Foundation

/// 无损规划系统程序坞持久应用数组中空白占位格与主图标的布局工具
public enum DockSpacerLayoutPlanner {
    public struct InstallResult {
        public let updatedApps: [[String: Any]]
        public let spacerStartIndex: Int
        public let replacedUserPinnedTile: Bool
    }

    /// 计算写入指定数量纯空白占位格并隐藏原驻留图标后的程序坞数组
    public static func planInstall(
        existing: [[String: Any]],
        totalSlotTiles: Int,
        knownSpacerStartIndex: Int?,
        wasAutoPinnedPreviously: Bool,
        bundleID: String,
        appURLString: String
    ) -> InstallResult? {
        let targetTiles = max(2, min(totalSlotTiles, 5))

        // 情形一：程序坞已固定本应用图标时原地替换为目标数量的空白占位格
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

        // 情形二：已知起始下标处已处于空白占位模式时按目标宽度增删对齐
        if let startIdx = knownSpacerStartIndex,
           startIdx >= 0, startIdx < existing.count,
           isAnySpacerTile(existing[startIdx]) {
            let currentRun = countContiguousSpacers(in: existing, startingAt: startIdx)
            if currentRun == targetTiles {
                return nil // 当前占位格数量已完全匹配，无需改动或重启程序坞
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

        // 兜底检查数组末尾是否残留上一次会话写入的连续空白占位格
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

        // 情形三：应用此前未固定在程序坞时在末尾追加指定数量的空白占位格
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

    /// 移除连续空白占位格并在用户原本固定过图标时原位恢复应用图标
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

    /// 应用退出时将所有空白占位格原子折叠回单个标准气泡音程序坞图标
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

    /// 在程序坞迷你播放器启用期间清理最近运行栏中的重复应用条目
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

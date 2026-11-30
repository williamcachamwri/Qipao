import Foundation
import Support
import Testing

@Suite("Embedded macOS Dock Mini-Player Spacer Planner & Localization")
struct QipaoDockMiniPlayerTests {
    private let bundleID = "local.qipao.desktop"
    private let appURL = "file:///Applications/%E6%B0%94%E6%B3%A1%E9%9F%B3.app/"

    @Test("Reserves exact 2 pure spacer-tiles (zero running-indicator dot), never accumulates spacers, and restores 100% cleanly")
    func verifyPureTwoSpacerSlotAndCleanRestore() {
        let safariBookmark = Data([0x62, 0x6F, 0x6F, 0x6B, 0xAA, 0xBB, 0xCC, 0xDD])
        let originalDock: [[String: Any]] = [
            [
                "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": "com.apple.Safari",
                    "file-label": "Safari",
                    "book": safariBookmark
                ] as [String: Any]
            ]
        ]

        // 未固定图标时验证首次安装精确插入两个纯空白占位格
        guard let first = DockSpacerLayoutPlanner.planInstall(
            existing: originalDock,
            totalSlotTiles: 2,
            knownSpacerStartIndex: nil,
            wasAutoPinnedPreviously: false,
            bundleID: bundleID,
            appURLString: appURL
        ) else {
            Issue.record("Expected planInstall to produce 2 pure spacer-tiles")
            return
        }
        #expect(first.spacerStartIndex == 1)
        #expect(first.replacedUserPinnedTile == false)
        #expect(first.updatedApps.count == 3)
        #expect(DockSpacerLayoutPlanner.findQipaoIndex(in: first.updatedApps, bundleID: bundleID, appURLString: appURL) == nil)
        #expect(((first.updatedApps[0]["tile-data"] as? [String: Any])?["book"] as? Data) == safariBookmark)

        // 槽位数未变时二次调用返回空值以避免无谓重启程序坞
        let second = DockSpacerLayoutPlanner.planInstall(
            existing: first.updatedApps,
            totalSlotTiles: 2,
            knownSpacerStartIndex: first.spacerStartIndex,
            wasAutoPinnedPreviously: false,
            bundleID: bundleID,
            appURLString: appURL
        )
        #expect(second == nil)

        // 移除占位格后精确恢复单图标原始程序坞布局
        guard let restored = DockSpacerLayoutPlanner.planRemoval(
            existing: first.updatedApps,
            knownSpacerStartIndex: first.spacerStartIndex,
            restorePinnedQipaoTile: false,
            bundleID: bundleID,
            appURLString: appURL
        ) else {
            Issue.record("Expected planRemoval to clean 2 spacers")
            return
        }
        #expect(restored.count == 1)
        #expect(((restored[0]["tile-data"] as? [String: Any])?["book"] as? Data) == safariBookmark)
    }

    @Test("Replaces user-pinned Qipao tile with 2 pure spacers at its exact index while active, and restores Qipao back on disable")
    func verifyUserPinnedQipaoReplacedAndRestoredAtExactIndex() {
        let existingWithUserPinnedQipao: [[String: Any]] = [
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": "com.apple.Photos"] as [String: Any]],
            [
                "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": bundleID,
                    "file-label": "气泡音",
                    "file-data": ["_CFURLString": appURL, "_CFURLStringType": 15] as [String: Any]
                ] as [String: Any]
            ],
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": "com.apple.reminders"] as [String: Any]]
        ]

        guard let installed = DockSpacerLayoutPlanner.planInstall(
            existing: existingWithUserPinnedQipao,
            totalSlotTiles: 2,
            knownSpacerStartIndex: nil,
            wasAutoPinnedPreviously: false,
            bundleID: bundleID,
            appURLString: appURL
        ) else {
            Issue.record("Expected Qipao tile at index 1 replaced by 2 pure spacers")
            return
        }
        #expect(installed.spacerStartIndex == 1)
        #expect(installed.replacedUserPinnedTile == true)
        #expect(installed.updatedApps.count == 4) // 验证应用与两个空白占位格的目标槽位排列顺序

        guard let restored = DockSpacerLayoutPlanner.planRemoval(
            existing: installed.updatedApps,
            knownSpacerStartIndex: installed.spacerStartIndex,
            restorePinnedQipaoTile: true,
            bundleID: bundleID,
            appURLString: appURL
        ) else {
            Issue.record("Expected 2 spacers replaced back with Qipao file-tile at index 1")
            return
        }
        #expect(restored.count == 3)
        #expect(DockSpacerLayoutPlanner.findQipaoIndex(in: restored, bundleID: bundleID, appURLString: appURL) == 1)
    }

    @Test("Collapses pure Dock spacers back into a single normal Qipao app icon upon app exit with zero empty gap")
    func verifyExitRestoresNormalAppIconWithoutEmptyGap() {
        let dockWithSpacers: [[String: Any]] = [
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": "com.apple.Safari"] as [String: Any]],
            ["tile-type": "spacer-tile", "tile-data": ["file-label": ""] as [String: Any]],
            ["tile-type": "spacer-tile", "tile-data": ["file-label": ""] as [String: Any]],
            ["tile-type": "spacer-tile", "tile-data": ["file-label": ""] as [String: Any]]
        ]

        guard let exitRestored = DockSpacerLayoutPlanner.planExitRestoreIcon(
            existing: dockWithSpacers,
            knownSpacerStartIndex: 1,
            bundleID: bundleID,
            appURLString: appURL
        ) else {
            Issue.record("Expected 3 spacers to collapse into 1 normal Qipao file-tile on app exit")
            return
        }

        // 验证退出恢复后仅保留两个标准图标且零残留空白格
        #expect(exitRestored.count == 2)
        #expect(DockSpacerLayoutPlanner.findQipaoIndex(in: exitRestored, bundleID: bundleID, appURLString: appURL) == 1)
        #expect(exitRestored.contains(where: { DockSpacerLayoutPlanner.isAnySpacerTile($0) }) == false)
    }
}

// 移动端歌词行级联位移规划器（桌面端使用独立副本）
#if os(iOS)
import Foundation

/// 遍历当前与目标视口并集内的已挂载歌词行，按滚动方向规划错峰级联延迟。
public enum AppleMusicLyricsLinePositionPlanner {
    public nonisolated struct PlannedLine<ID: Hashable>: Hashable {
        let id: ID
        let order: Int
        let delay: TimeInterval
    }

    public static func plan<ID: Hashable>(
        mountedIDsInLyricOrder: [ID],
        currentViewportIDs: Set<ID>,
        targetViewportIDs: Set<ID>,
        contentOffsetDelta: Double
    ) -> [PlannedLine<ID>] {
        let viewportUnion = currentViewportIDs.union(targetViewportIDs)
        guard let firstIndex = mountedIDsInLyricOrder.firstIndex(
            where: viewportUnion.contains
        ),
            let lastIndex = mountedIDsInLyricOrder.lastIndex(
                where: viewportUnion.contains
            ),
            firstIndex <= lastIndex else {
            return []
        }

        let participatingIDs = mountedIDsInLyricOrder[
            firstIndex...lastIndex
        ]
        let normalizedDelta = abs(contentOffsetDelta) < 1
            ? 0
            : contentOffsetDelta
        let isReverse = normalizedDelta < 0
        let delayStep: TimeInterval = isReverse ? 0.025 : 0.05
        let lastOrder = participatingIDs.count - 1

        return participatingIDs.enumerated().map { index, id in
            let order = isReverse ? lastOrder - index : index
            return PlannedLine(
                id: id,
                order: order,
                delay: TimeInterval(max(order - 1, 0)) * delayStep
            )
        }
    }
}
#endif

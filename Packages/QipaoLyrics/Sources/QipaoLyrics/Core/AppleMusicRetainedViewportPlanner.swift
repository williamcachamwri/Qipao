import CoreGraphics

/// 在跨行远距滚动重定位期间保留源视口行的渲染快照以平滑过渡。
public enum AppleMusicRetainedViewportPlanner {
    public nonisolated struct RetainedLyric<ID: Hashable>:
        Identifiable,
        Equatable
    {
        public let id: ID
        public let frame: CGRect
        public let movementDistance: CGFloat
    }

    public static func retainedLyrics<ID: Hashable>(
        isNonAdjacentTransition: Bool,
        initialVisibleIDs: [ID],
        framesByID: [ID: CGRect],
        movementDistance: CGFloat,
        destinationOffsetsByID: [ID: CGFloat],
        viewportHeight: CGFloat
    ) -> [RetainedLyric<ID>] {
        guard isNonAdjacentTransition,
              movementDistance.isFinite,
              movementDistance != 0,
              viewportHeight.isFinite,
              viewportHeight > 0 else {
            return []
        }

        return initialVisibleIDs.compactMap { id in
            guard let frame = framesByID[id],
                  isValid(frame),
                  destinationOffsetsByID[id, default: 0].isFinite else {
                return nil
            }

            let destinationOffset =
                -movementDistance
                + destinationOffsetsByID[id, default: 0]
            let leavesDestinationViewport = movementDistance > 0
                ? frame.maxY + destinationOffset <= 0
                : frame.minY + destinationOffset >= viewportHeight
            guard leavesDestinationViewport else { return nil }

            return RetainedLyric(
                id: id,
                frame: frame,
                movementDistance: movementDistance
            )
        }
    }

    private static func isValid(_ frame: CGRect) -> Bool {
        !frame.isNull
            && !frame.isInfinite
            && !frame.isEmpty
            && frame.minY.isFinite
            && frame.maxY.isFinite
    }
}

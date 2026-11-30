import QipaoLyrics
import CoreGraphics

/// 在观察图外部维护歌词行瞬态几何帧与曲目派生索引，避免滚动测量触发整树重绘。
@MainActor
final class DesktopLyricsGeometryCache {
    struct FrameUpdate {
        let frameChanged: Bool
        let layoutHeightChanged: Bool
    }

    struct DerivedSongSnapshot {
        let key: DerivedSongKey
        let interludes: [LyricInterlude]
        let interludeByID: [LyricInterlude.ID: LyricInterlude]
        let interludeByDisplayLyricID: [LyricLine.ID: LyricInterlude]
        let lyricIndexByID: [LyricLine.ID: Int]
        let hasSyllableSyncedLyrics: Bool
    }

    struct DerivedSongKey: Equatable {
        let songID: String?
        let count: Int
        let firstID: LyricLine.ID?
        let lastID: LyricLine.ID?
        let firstTime: Double?
        let interludeEnabled: Bool
    }

    private(set) var frameByID: [LyricLine.ID: CGRect] = [:]
    private(set) var interludeFrameByID: [LyricInterlude.ID: CGRect] = [:]
    private(set) var layoutHeightByID: [LyricLine.ID: CGFloat] = [:]
    private(set) var annotationHeightByID: [LyricLine.ID: CGFloat] = [:]
    private(set) var viewportSize: CGSize = .zero
    private var lastNotifiedViewportSize: CGSize = .zero
    private var pendingLayoutSynchronization: Task<Void, Never>?
    private var pendingViewportSettlement: Task<Void, Never>?
    private var cachedDerivedSnapshot: DerivedSongSnapshot?

    /// 按曲目签名与间奏开关缓存派生字典与音节标志，消除每次滚动焦点刷新的重复构建。
    func derivedSnapshot(
        songID: String?,
        lyrics: [LyricLine],
        interludeEnabled: Bool
    ) -> DerivedSongSnapshot {
        let key = DerivedSongKey(
            songID: songID,
            count: lyrics.count,
            firstID: lyrics.first?.id,
            lastID: lyrics.last?.id,
            firstTime: lyrics.first?.time,
            interludeEnabled: interludeEnabled
        )
        if let existing = cachedDerivedSnapshot, existing.key == key {
            return existing
        }

        let interludes = interludeEnabled
            ? LyricInterludeTimeline.interludes(in: lyrics)
            : []
        var interludeByID: [LyricInterlude.ID: LyricInterlude] = [:]
        interludeByID.reserveCapacity(interludes.count)
        var interludeByDisplayLyricID: [LyricLine.ID: LyricInterlude] = [:]
        interludeByDisplayLyricID.reserveCapacity(interludes.count)
        for interlude in interludes {
            interludeByID[interlude.id] = interlude
            interludeByDisplayLyricID[interlude.displayBeforeLyricID] = interlude
        }

        var lyricIndexByID: [LyricLine.ID: Int] = [:]
        lyricIndexByID.reserveCapacity(lyrics.count)
        var hasSyllableSynced = false
        for (idx, line) in lyrics.enumerated() {
            if lyricIndexByID[line.id] == nil {
                lyricIndexByID[line.id] = idx
            }
            if !hasSyllableSynced && line.isSyllableSynced {
                hasSyllableSynced = true
            }
        }

        let snapshot = DerivedSongSnapshot(
            key: key,
            interludes: interludes,
            interludeByID: interludeByID,
            interludeByDisplayLyricID: interludeByDisplayLyricID,
            lyricIndexByID: lyricIndexByID,
            hasSyllableSyncedLyrics: hasSyllableSynced
        )
        cachedDerivedSnapshot = snapshot
        return snapshot
    }

    /// 仅在初始测量完成后视口尺寸发生有意义变化时返回真，用于窗口缩放防抖对齐。
    @discardableResult
    func recordViewportSize(_ size: CGSize) -> Bool {
        guard size.width.isFinite,
              size.height.isFinite,
              size.width > 0,
              size.height > 0 else { return false }
        let previousSize = viewportSize
        viewportSize = size
        guard previousSize.width > 0, previousSize.height > 0 else {
            lastNotifiedViewportSize = size
            return false
        }
        let notificationSize = lastNotifiedViewportSize.width > 0
            && lastNotifiedViewportSize.height > 0
            ? lastNotifiedViewportSize
            : previousSize
        let hasMeaningfulChange =
            abs(notificationSize.width - size.width) >= 0.5
            || abs(notificationSize.height - size.height) >= 0.5
        guard hasMeaningfulChange else { return false }
        lastNotifiedViewportSize = size
        return true
    }

    func recordFrame(
        _ frame: CGRect,
        for id: LyricLine.ID
    ) -> FrameUpdate? {
        guard frame.minY.isFinite,
              frame.maxY.isFinite,
              frame.height.isFinite,
              frame.height > 0 else { return nil }

        let previousFrame = frameByID[id]
        let previousHeight = layoutHeightByID[id]
        let frameChanged = previousFrame == nil
            || !Self.isApproximatelyEqual(previousFrame ?? .zero, frame)
        let layoutHeightChanged = previousHeight == nil
            || abs((previousHeight ?? 0) - frame.height) > 0.5
        guard frameChanged || layoutHeightChanged else { return nil }

        frameByID[id] = frame
        layoutHeightByID[id] = frame.height
        return FrameUpdate(
            frameChanged: frameChanged,
            layoutHeightChanged: layoutHeightChanged
        )
    }

    func recordAnnotationHeight(
        _ height: CGFloat,
        for id: LyricLine.ID
    ) -> Bool {
        guard height.isFinite, height > 0 else { return false }
        let previousHeight = annotationHeightByID[id]
        guard previousHeight == nil
                || abs((previousHeight ?? 0) - height) > 0.5 else {
            return false
        }

        annotationHeightByID[id] = height
        return true
    }

    func recordInterludeFrame(
        _ frame: CGRect,
        for id: LyricInterlude.ID
    ) {
        guard frame.minY.isFinite,
              frame.maxY.isFinite,
              frame.height.isFinite,
              frame.height > 0 else {
            interludeFrameByID.removeValue(forKey: id)
            return
        }
        let previousFrame = interludeFrameByID[id]
        guard previousFrame == nil
                || !Self.isApproximatelyEqual(previousFrame ?? .zero, frame)
        else {
            return
        }
        interludeFrameByID[id] = frame
    }

    func removeMeasurements(for id: LyricLine.ID) {
        frameByID.removeValue(forKey: id)
        layoutHeightByID.removeValue(forKey: id)
        annotationHeightByID.removeValue(forKey: id)
    }

    func removeInterludeMeasurements(for id: LyricInterlude.ID) {
        interludeFrameByID.removeValue(forKey: id)
    }

    func removeAllMeasurements() {
        cancelPendingLayoutSynchronization()
        cancelPendingViewportSettlement()
        frameByID.removeAll(keepingCapacity: true)
        interludeFrameByID.removeAll(keepingCapacity: true)
        layoutHeightByID.removeAll(keepingCapacity: true)
        annotationHeightByID.removeAll(keepingCapacity: true)
        cachedDerivedSnapshot = nil
    }

    func cancelPendingLayoutSynchronization() {
        pendingLayoutSynchronization?.cancel()
        pendingLayoutSynchronization = nil
    }

    func cancelPendingViewportSettlement() {
        pendingViewportSettlement?.cancel()
        pendingViewportSettlement = nil
    }

    /// 对实时窗口缩放事件做延迟合并，仅在缩放停止后执行一次焦点重对齐。
    func scheduleViewportSettlement(
        after delay: Duration,
        _ action: @escaping @MainActor () -> Void
    ) {
        pendingViewportSettlement?.cancel()
        pendingViewportSettlement = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            action()
            self?.pendingViewportSettlement = nil
        }
    }

    /// 将几何回调触发的状态同步推迟到下一主线程轮次，避免嵌套触发布局传递。
    func scheduleLayoutSynchronization(
        _ action: @escaping @MainActor () -> Void
    ) {
        pendingLayoutSynchronization?.cancel()
        pendingLayoutSynchronization = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            action()
            self?.pendingLayoutSynchronization = nil
        }
    }

    private static func isApproximatelyEqual(
        _ lhs: CGRect,
        _ rhs: CGRect
    ) -> Bool {
        let tolerance: CGFloat = 0.5
        return abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }
}

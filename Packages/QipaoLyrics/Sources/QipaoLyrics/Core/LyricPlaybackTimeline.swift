import Foundation

public struct LyricPlaybackPosition: Equatable {
    public let highlightedLyricID: LyricLine.ID?
    public let activeLyricIDs: Set<LyricLine.ID>
    public let nextTransitionTime: TimeInterval?
}

public struct LyricFocusCascadeLineTiming: Equatable {
    public let delay: TimeInterval
    public let duration: TimeInterval
}

public struct LyricFocusCascadeTiming: Equatable {
    public let lineTimingsByLineOrder: [LyricFocusCascadeLineTiming]
    public let usesBounce: Bool

    public func lineTiming(for lineOrder: Int) -> LyricFocusCascadeLineTiming {
        guard !lineTimingsByLineOrder.isEmpty else {
            return LyricFocusCascadeLineTiming(delay: 0, duration: 0)
        }
        let index = min(
            max(lineOrder, lineTimingsByLineOrder.startIndex),
            lineTimingsByLineOrder.index(
                before: lineTimingsByLineOrder.endIndex
            )
        )
        return lineTimingsByLineOrder[index]
    }
}

/// 歌词播放时间轴求解器，通过二分检索与单趟扫描零冗余分配定位活跃歌词行。
public enum LyricPlaybackTimeline {
    public static func position(
        at playbackTime: TimeInterval,
        in lyrics: [LyricLine]
    ) -> LyricPlaybackPosition {
        guard !lyrics.isEmpty else {
            return LyricPlaybackPosition(
                highlightedLyricID: nil,
                activeLyricIDs: [],
                nextTransitionTime: nil
            )
        }

        var lowerBound = lyrics.startIndex
        var upperBound = lyrics.endIndex
        while lowerBound < upperBound {
            let middleIndex = lowerBound + (upperBound - lowerBound) / 2
            if lyrics[middleIndex].time <= playbackTime {
                lowerBound = middleIndex + 1
            } else {
                upperBound = middleIndex
            }
        }

        let latestStartedIndex = lowerBound > lyrics.startIndex
            ? lyrics.index(before: lowerBound)
            : nil
        let latestStartedLyricID = latestStartedIndex.map { lyrics[$0].id }

        var activeLyricIDs: Set<LyricLine.ID> = []
        var lastPrimaryActiveID: LyricLine.ID?
        var lastAnyActiveLine: LyricLine?
        var nextEndTime: TimeInterval?

        if lowerBound > lyrics.startIndex {
            for idx in lyrics.startIndex..<lowerBound {
                let line = lyrics[idx]
                guard line.time <= playbackTime else { continue }
                let isActive: Bool
                switch line.timingKind {
                case .precise:
                    if let duration = line.duration, duration > 0 {
                        let end = line.time + duration
                        isActive = playbackTime < end
                        if isActive {
                            if let cur = nextEndTime {
                                if end < cur { nextEndTime = end }
                            } else {
                                nextEndTime = end
                            }
                        }
                    } else {
                        isActive = (line.id == latestStartedLyricID)
                    }
                case .lineSynchronized:
                    isActive = (line.id == latestStartedLyricID)
                }

                if isActive {
                    activeLyricIDs.insert(line.id)
                    lastAnyActiveLine = line
                    if line.agent?.alignment != .flipped {
                        lastPrimaryActiveID = line.id
                    }
                }
            }
        }

        if activeLyricIDs.isEmpty,
           let latestIdx = latestStartedIndex {
            let fallbackLine = lyrics[latestIdx]
            activeLyricIDs.insert(fallbackLine.id)
            lastAnyActiveLine = fallbackLine
            if fallbackLine.agent?.alignment != .flipped {
                lastPrimaryActiveID = fallbackLine.id
            }
        }

        let highlightedLyricID = lastPrimaryActiveID
            ?? lastAnyActiveLine.map {
                inheritedFocusLyricID(
                    for: $0,
                    in: lyrics[..<lowerBound]
                )
            }
            ?? latestStartedLyricID

        let nextStartTime = lowerBound < lyrics.endIndex
            ? lyrics[lowerBound].time
            : nil
        let nextTransitionTime: TimeInterval?
        switch (nextStartTime, nextEndTime) {
        case let (s?, e?):
            nextTransitionTime = min(s, e)
        case let (s?, nil):
            nextTransitionTime = s
        case let (nil, e?):
            nextTransitionTime = e
        case (nil, nil):
            nextTransitionTime = nil
        }

        return LyricPlaybackPosition(
            highlightedLyricID: highlightedLyricID,
            activeLyricIDs: activeLyricIDs,
            nextTransitionTime: nextTransitionTime
        )
    }

    /// 对唱副声部与主声部重叠时继承当前焦点行标识，避免主句结束时发生跳焦。
    private static func inheritedFocusLyricID(
        for target: LyricLine,
        in startedLyrics: ArraySlice<LyricLine>
    ) -> LyricLine.ID {
        typealias FocusEntry = (
            endTime: TimeInterval,
            ownerID: LyricLine.ID,
            isPrimary: Bool
        )
        var overlappingEntries: [FocusEntry] = []

        for line in startedLyrics {
            overlappingEntries.removeAll {
                $0.endTime <= line.time
            }

            let isPrimary = line.agent?.alignment != .flipped
            let ownerID: LyricLine.ID
            if isPrimary {
                ownerID = line.id
            } else if let primaryEntry = overlappingEntries.last(where: {
                $0.isPrimary
            }) {
                ownerID = primaryEntry.ownerID
            } else {
                ownerID = overlappingEntries.last?.ownerID ?? line.id
            }

            if line.id == target.id {
                return ownerID
            }

            guard line.timingKind == .precise,
                  let duration = line.duration,
                  duration > 0 else {
                continue
            }
            overlappingEntries.append(
                (
                    endTime: line.time + duration,
                    ownerID: ownerID,
                    isPrimary: isPrimary
                )
            )
        }

        return target.id
    }

    public static func focusAnimationDuration(
        for highlightedLyricID: LyricLine.ID?,
        in lyrics: [LyricLine]
    ) -> TimeInterval {
        guard let availableDuration = availableFocusDuration(
            for: highlightedLyricID,
            in: lyrics
        ) else {
            return 0.3
        }

        return min(max(availableDuration * 0.35, 0.05), 0.3)
    }

    public static func focusCascadeAnimationDuration(
        baseDuration: TimeInterval,
        preferredDuration: TimeInterval
    ) -> TimeInterval {
        let duration = baseDuration.isFinite
            ? max(baseDuration, 0)
            : 0
        let configuredDuration = preferredDuration.isFinite
            ? max(preferredDuration, 0)
            : 0
        return max(duration, configuredDuration)
    }

    public static func focusCascadeTiming(
        maximumLineOrder: Int,
        preferredDelayPerLine: TimeInterval,
        preferredDelayIncreasePerLine: TimeInterval,
        followingLineBaseDelay: TimeInterval,
        preferredCatchUpCompletionRatio: Double,
        focusColorLeadTime: TimeInterval,
        baseAnimationDuration: TimeInterval,
        preferredAnimationDuration: TimeInterval,
        prefersBounce: Bool,
        snapThreshold: TimeInterval,
        remainingDuration: TimeInterval?
    ) -> LyricFocusCascadeTiming? {
        guard maximumLineOrder >= 0,
              preferredDelayPerLine.isFinite,
              preferredDelayPerLine >= 0,
              preferredDelayIncreasePerLine.isFinite,
              preferredDelayIncreasePerLine >= 0,
              followingLineBaseDelay.isFinite,
              followingLineBaseDelay >= 0,
              preferredCatchUpCompletionRatio.isFinite,
              focusColorLeadTime.isFinite,
              baseAnimationDuration.isFinite,
              baseAnimationDuration > 0 else {
            return nil
        }
        let delayPerLine = max(preferredDelayPerLine, 0)
        let delayIncreasePerLine = max(preferredDelayIncreasePerLine, 0)
        let baseDelayForFollowingLines = max(followingLineBaseDelay, 0)
        let catchUpCompletionRatio = min(
            max(preferredCatchUpCompletionRatio, 0),
            1
        )
        let fullAnimationDuration = focusCascadeAnimationDuration(
            baseDuration: baseAnimationDuration,
            preferredDuration: preferredAnimationDuration
        )
        guard let fullLineTimings = LyricFocusCascadePlanner.lineTimings(
            maximumLineOrder: maximumLineOrder,
            delayPerLine: delayPerLine,
            delayIncreasePerLine: delayIncreasePerLine,
            followingLineBaseDelay: baseDelayForFollowingLines,
            catchUpCompletionRatio: catchUpCompletionRatio,
            availableDuration: fullAnimationDuration
        ) else {
            return nil
        }
        let fullTiming = LyricFocusCascadeTiming(
            lineTimingsByLineOrder: fullLineTimings,
            usesBounce: prefersBounce
        )
        guard let remainingDuration, remainingDuration.isFinite else {
            return fullTiming
        }

        let availableDuration = remainingDuration
            - max(focusColorLeadTime, 0)
        let effectiveSnapThreshold = snapThreshold.isFinite
            ? max(snapThreshold, 0)
            : 0
        guard availableDuration.isFinite,
              availableDuration > 0,
              availableDuration >= effectiveSnapThreshold else {
            return nil
        }
        // 在下一行接管焦点前收敛当前级联动画，防止快节奏歌词持续积压。
        let availableAnimationDuration = min(
            fullAnimationDuration,
            availableDuration
        )
        guard let availableLineTimings = LyricFocusCascadePlanner.lineTimings(
            maximumLineOrder: maximumLineOrder,
            delayPerLine: delayPerLine,
            delayIncreasePerLine: delayIncreasePerLine,
            followingLineBaseDelay: baseDelayForFollowingLines,
            catchUpCompletionRatio: catchUpCompletionRatio,
            availableDuration: availableAnimationDuration
        ) else {
            return nil
        }
        return LyricFocusCascadeTiming(
            lineTimingsByLineOrder: availableLineTimings,
            usesBounce:
                prefersBounce
                    && availableAnimationDuration >= fullAnimationDuration
        )
    }

    public static func remainingFocusDuration(
        for highlightedLyricID: LyricLine.ID?,
        at playbackTime: TimeInterval,
        in lyrics: [LyricLine]
    ) -> TimeInterval? {
        guard let highlightedLyricID,
              playbackTime.isFinite,
              let index = lyrics.firstIndex(where: { $0.id == highlightedLyricID }) else {
            return nil
        }
        let followingIndex = lyrics.index(after: index)
        guard followingIndex < lyrics.endIndex else { return nil }

        let remainingDuration = lyrics[followingIndex].time - playbackTime
        guard remainingDuration.isFinite else { return nil }
        return max(remainingDuration, 0)
    }

    private static func availableFocusDuration(
        for highlightedLyricID: LyricLine.ID?,
        in lyrics: [LyricLine]
    ) -> TimeInterval? {
        guard let highlightedLyricID,
              let index = lyrics.firstIndex(where: { $0.id == highlightedLyricID }) else {
            return nil
        }

        let followingIndex = lyrics.index(after: index)
        let availableDuration = followingIndex < lyrics.endIndex
            ? lyrics[followingIndex].time - lyrics[index].time
            : lyrics[index].duration
        guard let availableDuration,
              availableDuration.isFinite,
              availableDuration > 0 else {
            return nil
        }
        return availableDuration
    }
}

import Foundation

public nonisolated enum LyricInterludeTimingSource: Hashable, Sendable {
    /// 逐字歌词提供精确的行或音节结束时间戳。
    case precise

    /// 普通逐行歌词仅含起始时间，唱词尾部时长由估算器保守推导。
    case lineSynchronized
}

public nonisolated enum LyricInterludeDetectionPolicy: Hashable, Sendable {
    /// 仅采信精确逐字时间轴合成间奏，忽略普通逐行歌词推导间隙。
    case preciseTiming

    /// 同时采信精确时间轴与达到最短静音阈值的推导间隙。
    case automatic(minimumInferredGapDuration: TimeInterval)
}

public struct LyricInterlude: Identifiable, Hashable {
    public let startTime: TimeInterval
    public let countdownEndTime: TimeInterval
    public let precedingLyricID: LyricLine.ID?
    public let followingLyricID: LyricLine.ID
    public let displayBeforeLyricID: LyricLine.ID
    public let timingSource: LyricInterludeTimingSource

    public var id: String {
        "lyric-interlude-\(startTime)-\(displayBeforeLyricID)-\(followingLyricID)"
    }

    public var isPrelude: Bool {
        precedingLyricID == nil
    }

    /// 间奏圆点在下一句歌词正式唱响前提前启动退场动画。
    public var cueOutTime: TimeInterval {
        max(
            startTime,
            countdownEndTime
                - AppleMusicInterludeMotionProfile.iOS26_6.cueOutLeadTime
        )
    }

    public var gapDuration: TimeInterval {
        max(countdownEndTime - startTime, 0)
    }
}

public struct LyricInterludePlaybackPosition: Equatable {
    public init(visibleInterludeID: LyricInterlude.ID?, focusedInterludeID: LyricInterlude.ID?, promotedLyricID: LyricLine.ID?, nextTransitionTime: TimeInterval?) {
        self.visibleInterludeID = visibleInterludeID
        self.focusedInterludeID = focusedInterludeID
        self.promotedLyricID = promotedLyricID
        self.nextTransitionTime = nextTransitionTime
    }

    /// 固定高度驻留行承载间奏指示器生命周期，临近边界时圆点可提前透明。
    public let visibleInterludeID: LyricInterlude.ID?

    /// 在圆点退场动画彻底结束前由间奏插槽持续持有滚动焦点。
    public let focusedInterludeID: LyricInterlude.ID?

    /// 圆点消失后至下一句起始时间戳前提前接管焦点的目标歌词行。
    public let promotedLyricID: LyricLine.ID?

    public let nextTransitionTime: TimeInterval?
}

public enum LyricInterludeTimeline {
    /// 间奏动画至少需要前导停顿与退场收尾之和的间隙时长方可完整呈现。
    public static let minimumAnimatedGapDuration: TimeInterval =
        AppleMusicInterludeMotionProfile.iOS26_6.fillLeadInDuration
        + AppleMusicInterludeMotionProfile.iOS26_6.cueOutLeadTime

    /// 预先一次性提取间奏候选区间，切换显示策略时无需逐帧重解析歌词。
    public static func candidates(in lyrics: [LyricLine]) -> [LyricInterlude] {
        guard let firstLyric = lyrics.first else { return [] }

        var result: [LyricInterlude] = []
        // 跳过时间零点的演职员表无时序行，将前奏圆点置于首句正式唱词之前。
        let firstMusicalLyric = lyrics.first {
            contentEndTime(for: $0) != nil
        } ?? firstLyric
        if let prelude = makeInterlude(
            startTime: 0,
            precedingLyricID: nil,
            followingLyric: firstMusicalLyric,
            displayBeforeLyricID: firstMusicalLyric.id,
            timingSource: firstMusicalLyric.timingKind.interludeTimingSource
        ) {
            result.append(prelude)
        }

        guard lyrics.count > 1 else { return result }
        for followingIndex in lyrics.indices.dropFirst() {
            let precedingIndex = lyrics.index(before: followingIndex)
            let precedingLyric = lyrics[precedingIndex]
            let followingLyric = lyrics[followingIndex]
            guard let precedingEndTime = contentEndTime(
                for: precedingLyric
            ), let interlude = makeInterlude(
                startTime: precedingEndTime,
                precedingLyricID: precedingLyric.id,
                followingLyric: followingLyric,
                displayBeforeLyricID: followingLyric.id,
                timingSource: precedingLyric.timingKind.interludeTimingSource
            ) else {
                continue
            }
            result.append(interlude)
        }
        return result
    }

    /// 桌面歌词列仅对精确逐字时间轴且满足最小时长的间隙挂载驻留间奏行。
    public static func interludes(in lyrics: [LyricLine]) -> [LyricInterlude] {
        candidates(in: lyrics).filter { interlude in
            guard interlude.gapDuration >= minimumAnimatedGapDuration else {
                return false
            }
            return interlude.isPrelude || interlude.timingSource == .precise
        }
    }

    public static func interludes(
        in lyrics: [LyricLine],
        detectionPolicy: LyricInterludeDetectionPolicy
    ) -> [LyricInterlude] {
        interludes(
            from: candidates(in: lyrics),
            detectionPolicy: detectionPolicy
        )
    }

    public static func interludes(
        from candidates: [LyricInterlude],
        detectionPolicy: LyricInterludeDetectionPolicy
    ) -> [LyricInterlude] {
        candidates.filter { interlude in
            switch (detectionPolicy, interlude.timingSource) {
            case (.preciseTiming, .precise):
                interlude.gapDuration >= minimumAnimatedGapDuration
            case (.preciseTiming, .lineSynchronized):
                false
            case (.automatic, .precise):
                interlude.gapDuration >= minimumAnimatedGapDuration
            case let (
                .automatic(minimumInferredGapDuration),
                .lineSynchronized
            ):
                interlude.gapDuration >= normalizedInferredThreshold(
                    minimumInferredGapDuration
                )
            }
        }
    }

    public static func position(
        at playbackTime: TimeInterval,
        in interludes: [LyricInterlude]
    ) -> LyricInterludePlaybackPosition {
        guard playbackTime.isFinite else {
            return inactivePosition(nextTransitionTime: nil)
        }

        for interlude in interludes {
            let motionTiming =
                AppleMusicInterludeMotionProfile.iOS26_6.timing(
                    for: interlude
                )
            if playbackTime < interlude.startTime {
                return inactivePosition(
                    nextTransitionTime: interlude.startTime
                )
            }

            if playbackTime < motionTiming.visualEndTime {
                return LyricInterludePlaybackPosition(
                    visibleInterludeID: interlude.id,
                    focusedInterludeID: interlude.id,
                    promotedLyricID: nil,
                    nextTransitionTime: motionTiming.visualEndTime
                )
            }

            if playbackTime < interlude.countdownEndTime {
                return LyricInterludePlaybackPosition(
                    // 在下一句起始边界前保留驻留插槽标识，确保平滑完成间奏到歌词的交接。
                    visibleInterludeID: interlude.id,
                    focusedInterludeID: nil,
                    promotedLyricID: interlude.followingLyricID,
                    nextTransitionTime: interlude.countdownEndTime
                )
            }
        }

        return inactivePosition(nextTransitionTime: nil)
    }

    private static func inactivePosition(
        nextTransitionTime: TimeInterval?
    ) -> LyricInterludePlaybackPosition {
        LyricInterludePlaybackPosition(
            visibleInterludeID: nil,
            focusedInterludeID: nil,
            promotedLyricID: nil,
            nextTransitionTime: nextTransitionTime
        )
    }

    private static func makeInterlude(
        startTime: TimeInterval,
        precedingLyricID: LyricLine.ID?,
        followingLyric: LyricLine,
        displayBeforeLyricID: LyricLine.ID,
        timingSource: LyricInterludeTimingSource
    ) -> LyricInterlude? {
        guard startTime.isFinite,
              followingLyric.time.isFinite else {
            return nil
        }

        let countdownEndTime = max(startTime, followingLyric.time)
        guard countdownEndTime > startTime else { return nil }

        return LyricInterlude(
            startTime: startTime,
            countdownEndTime: countdownEndTime,
            precedingLyricID: precedingLyricID,
            followingLyricID: followingLyric.id,
            displayBeforeLyricID: displayBeforeLyricID,
            timingSource: timingSource
        )
    }

    private static func contentEndTime(
        for lyric: LyricLine
    ) -> TimeInterval? {
        if lyric.timingKind == .lineSynchronized {
            let estimatedDuration =
                LyricVocalDurationEstimator.estimatedDuration(
                    for: lyric.text
                )
            let displayDuration = lyric.duration.flatMap {
                duration -> TimeInterval? in
                guard duration.isFinite, duration > 0 else { return nil }
                return duration
            }
            let contentDuration = min(
                estimatedDuration,
                displayDuration ?? estimatedDuration
            )
            return lyric.time + contentDuration
        }

        let durationEndTime: TimeInterval? = lyric.duration.flatMap {
            duration -> TimeInterval? in
            guard duration.isFinite, duration > 0 else { return nil }
            return lyric.time + duration
        }
        var syllableEndTime: TimeInterval?
        for syllable in lyric.syllables where syllable.endTime.isFinite {
            if let cur = syllableEndTime {
                if syllable.endTime > cur { syllableEndTime = syllable.endTime }
            } else {
                syllableEndTime = syllable.endTime
            }
        }

        switch (durationEndTime, syllableEndTime) {
        case let (d?, s?): return max(d, s)
        case let (d?, nil): return d
        case let (nil, s?): return s
        case (nil, nil): return nil
        }
    }

    private static func normalizedInferredThreshold(
        _ value: TimeInterval
    ) -> TimeInterval {
        value.isFinite
            ? max(value, minimumAnimatedGapDuration)
            : minimumAnimatedGapDuration
    }
}

private extension LyricLineTimingKind {
    var interludeTimingSource: LyricInterludeTimingSource {
        switch self {
        case .precise:
            .precise
        case .lineSynchronized:
            .lineSynchronized
        }
    }
}

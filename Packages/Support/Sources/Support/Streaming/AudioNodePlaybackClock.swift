import Foundation

/// 保障音频节点暂停、恢复、倍速与声卡重配期间进度单调精确的采样时钟
public struct AudioNodePlaybackClock: Sendable, Equatable {
    public let fileDuration: TimeInterval
    public let sampleRate: Double

    public private(set) var scheduleStartSeconds: TimeInterval = 0
    public private(set) var lastKnownPositionSeconds: TimeInterval = 0
    public private(set) var pausedPositionSeconds: TimeInterval? = 0
    public private(set) var isPlayingDesired: Bool = false
    public private(set) var needsRescheduleOnPlay: Bool = false

    public init(fileDuration: TimeInterval, sampleRate: Double) {
        self.fileDuration = max(0, fileDuration)
        self.sampleRate = max(1, sampleRate)
    }

    /// 无副作用读取当前播放秒数，暂停状态下严格返回冻结位置
    public mutating func currentTime(
        sampleTime: Int64?,
        isNodePlaying: Bool,
        hostDeltaSeconds: TimeInterval?,
        playbackRate: Float
    ) -> TimeInterval {
        if !isPlayingDesired {
            let frozen = pausedPositionSeconds ?? lastKnownPositionSeconds
            return clamp(frozen)
        }
        return sampleLivePosition(
            sampleTime: sampleTime,
            isNodePlaying: isNodePlaying,
            hostDeltaSeconds: hostDeltaSeconds,
            playbackRate: playbackRate
        )
    }

    /// 记录音频节点停止并从新起点重新调度缓冲区的基准秒数
    public mutating func recordSchedule(from seconds: TimeInterval) {
        let clamped = clamp(seconds)
        scheduleStartSeconds = clamped
        lastKnownPositionSeconds = clamped
        if !isPlayingDesired {
            pausedPositionSeconds = clamped
        }
        needsRescheduleOnPlay = false
    }

    /// 切换至播放状态并在引擎停止或声卡变更后返回需重调度的目标秒数
    public mutating func beginPlay(engineIsRunning: Bool) -> TimeInterval? {
        let resumeTarget = pausedPositionSeconds ?? lastKnownPositionSeconds
        isPlayingDesired = true
        pausedPositionSeconds = nil
        if !engineIsRunning || needsRescheduleOnPlay {
            needsRescheduleOnPlay = false
            return clamp(resumeTarget)
        }
        return nil
    }

    /// 幂等冻结暂停瞬间的精确播放秒数且不篡改调度起点
    public mutating func pause(
        sampleTime: Int64?,
        isNodePlaying: Bool,
        hostDeltaSeconds: TimeInterval?,
        playbackRate: Float
    ) {
        guard isPlayingDesired else {
            if pausedPositionSeconds == nil {
                pausedPositionSeconds = lastKnownPositionSeconds
            }
            return
        }
        let frozen = sampleLivePosition(
            sampleTime: sampleTime,
            isNodePlaying: isNodePlaying,
            hostDeltaSeconds: hostDeltaSeconds,
            playbackRate: playbackRate
        )
        isPlayingDesired = false
        pausedPositionSeconds = frozen
        lastKnownPositionSeconds = frozen
    }

    public mutating func stop() {
        isPlayingDesired = false
        pausedPositionSeconds = lastKnownPositionSeconds
    }

    /// 标记声卡拓扑发生重配并在播放中返回立即重调度的恢复秒数
    public mutating func noteConfigurationChanged() -> TimeInterval? {
        if isPlayingDesired {
            return clamp(lastKnownPositionSeconds)
        }
        needsRescheduleOnPlay = true
        return nil
    }

    private mutating func sampleLivePosition(
        sampleTime: Int64?,
        isNodePlaying: Bool,
        hostDeltaSeconds: TimeInterval?,
        playbackRate: Float
    ) -> TimeInterval {
        guard let sampleTime, sampleTime >= 0 else {
            return clamp(lastKnownPositionSeconds)
        }
        var played = Double(sampleTime) / sampleRate
        if isPlayingDesired, isNodePlaying, let hostDeltaSeconds, hostDeltaSeconds > 0, hostDeltaSeconds < 0.12 {
            played += hostDeltaSeconds * Double(max(0.5, min(playbackRate, 2.5)))
        }
        let live = clamp(scheduleStartSeconds + max(0, played))
        let monotonic = max(lastKnownPositionSeconds, live)
        lastKnownPositionSeconds = monotonic
        return monotonic
    }

    private func clamp(_ value: TimeInterval) -> TimeInterval {
        min(max(0, value), fileDuration)
    }
}

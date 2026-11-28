import Foundation

/// Deterministic, pause-safe sample clock for `AVAudioPlayerNode` + `AVAudioUnitTimePitch`.
///
/// `AVAudioPlayerNode.pause()` preserves `playerTime.sampleTime` (only `stop()` resets `sampleTime` to `0`).
/// Mutating `scheduleStartSeconds` inside `pause()` would therefore double-count `played` (`2x`, `3x`, ...)
/// on subsequent reads or rapid play/pause toggles. This clock keeps `scheduleStartSeconds` strictly anchored
/// to the last `stop()+schedule` frame while freezing `pausedPositionSeconds` across pause intervals.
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

    /// Reads the current playback timestamp without mutating state when paused.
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

    /// Called when `playerNode.stop()` + buffer rescheduling occurs at `seconds`.
    public mutating func recordSchedule(from seconds: TimeInterval) {
        let clamped = clamp(seconds)
        scheduleStartSeconds = clamped
        lastKnownPositionSeconds = clamped
        if !isPlayingDesired {
            pausedPositionSeconds = clamped
        }
        needsRescheduleOnPlay = false
    }

    /// Transitions to playing. Returns a non-nil target timestamp if the caller must reschedule buffers first
    /// (for example after an `AVAudioEngineConfigurationChange` or stopped engine while paused).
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

    /// Freezes the exact playback position on pause without touching `scheduleStartSeconds`.
    /// Idempotent: redundant `pause()` calls while already paused never alter the frozen timestamp.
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

    /// Marks that CoreAudio reconfigured the graph (`AVAudioEngineConfigurationChange`).
    /// Returns a non-nil timestamp if currently playing and immediate reschedule is needed.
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

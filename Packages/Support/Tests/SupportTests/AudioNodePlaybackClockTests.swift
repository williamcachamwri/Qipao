import Foundation
import Testing
@testable import Support

@Suite("AudioNodePlaybackClock Pause & Rapid Toggle Regression")
struct AudioNodePlaybackClockTests {
    @Test("Pausing at ~11.5s and waiting 30s with redundant pause events never jumps to 20-25s")
    func pauseForThirtySecondsNeverDoublesElapsed() {
        let sampleRate = 48_000.0
        var clock = AudioNodePlaybackClock(fileDuration: 240, sampleRate: sampleRate)
        clock.recordSchedule(from: 0)
        #expect(clock.beginPlay(engineIsRunning: true) == nil)

        // Play to 11.5s (552,000 samples)
        let tPlaying = clock.currentTime(
            sampleTime: 552_000,
            isNodePlaying: true,
            hostDeltaSeconds: 0.01,
            playbackRate: 1.0
        )
        #expect(abs(tPlaying - 11.51) < 0.001)

        // User presses Pause in Now Playing view; AVAudioPlayerNode preserves sampleTime = 552,000!
        clock.pause(
            sampleTime: 552_000,
            isNodePlaying: true,
            hostDeltaSeconds: 0.01,
            playbackRate: 1.0
        )
        let pausedAt = clock.currentTime(
            sampleTime: 552_000,
            isNodePlaying: false,
            hostDeltaSeconds: 30.0,
            playbackRate: 1.0
        )
        #expect(abs(pausedAt - 11.51) < 0.001)

        // Simulate 30s idle Bluetooth/macOS redundant pauseCommand + repeated reads while paused
        for waitSec in [5.0, 15.0, 30.0, 45.0] {
            clock.pause(
                sampleTime: 552_000,
                isNodePlaying: false,
                hostDeltaSeconds: waitSec,
                playbackRate: 1.0
            )
            let readBack = clock.currentTime(
                sampleTime: 552_000,
                isNodePlaying: false,
                hostDeltaSeconds: waitSec,
                playbackRate: 1.0
            )
            #expect(readBack == pausedAt)
        }
    }

    @Test("Rapidly toggling Play/Pause 50 times never compounds elapsed ahead of actual audio samples")
    func rapidPlayPauseSpamStaysLockedToSampleTime() {
        let sampleRate = 48_000.0
        var clock = AudioNodePlaybackClock(fileDuration: 240, sampleRate: sampleRate)
        clock.recordSchedule(from: 0)
        _ = clock.beginPlay(engineIsRunning: true)

        // Advance to 12.0s first
        var currentSamples: Int64 = 12 * 48_000
        _ = clock.currentTime(
            sampleTime: currentSamples,
            isNodePlaying: true,
            hostDeltaSeconds: 0,
            playbackRate: 1.0
        )

        // Spam Pause -> Play 50 times, advancing only 20ms (960 samples) of real audio per toggle
        for _ in 0..<50 {
            clock.pause(
                sampleTime: currentSamples,
                isNodePlaying: false,
                hostDeltaSeconds: 0,
                playbackRate: 1.0
            )
            let reschedule = clock.beginPlay(engineIsRunning: true)
            #expect(reschedule == nil)
            currentSamples += 960 // +0.02s of real audio
            let reported = clock.currentTime(
                sampleTime: currentSamples,
                isNodePlaying: true,
                hostDeltaSeconds: 0,
                playbackRate: 1.0
            )
            let expected = Double(currentSamples) / sampleRate
            #expect(abs(reported - expected) < 0.0001)
        }

        // Total audio played = 12.0s + 50 * 0.02s = 13.0s (NOT 12.0s * 51 = 612s!)
        let finalTime = clock.currentTime(
            sampleTime: currentSamples,
            isNodePlaying: true,
            hostDeltaSeconds: 0,
            playbackRate: 1.0
        )
        #expect(abs(finalTime - 13.0) < 0.0001)
    }

    @Test("Seeking while paused and recovering from AVAudioEngineConfigurationChange preserve exact position")
    func seekWhilePausedAndConfigChangeRecovery() {
        var clock = AudioNodePlaybackClock(fileDuration: 200, sampleRate: 44_100)
        clock.recordSchedule(from: 0)
        _ = clock.beginPlay(engineIsRunning: true)
        _ = clock.currentTime(sampleTime: 441_000, isNodePlaying: true, hostDeltaSeconds: 0, playbackRate: 1.0)
        clock.pause(sampleTime: 441_000, isNodePlaying: false, hostDeltaSeconds: 0, playbackRate: 1.0)

        // Seek to 65.5s while paused
        clock.recordSchedule(from: 65.5)
        #expect(clock.currentTime(sampleTime: nil, isNodePlaying: false, hostDeltaSeconds: nil, playbackRate: 1.0) == 65.5)

        // CoreAudio device configuration changes while paused -> play() requests reschedule from 65.5s
        #expect(clock.noteConfigurationChanged() == nil)
        let rescheduleTarget = clock.beginPlay(engineIsRunning: false)
        #expect(rescheduleTarget == 65.5)
        clock.recordSchedule(from: 65.5)

        // 2 seconds of new audio after reschedule -> 67.5s
        let afterResume = clock.currentTime(
            sampleTime: 88_200,
            isNodePlaying: true,
            hostDeltaSeconds: 0,
            playbackRate: 1.0
        )
        #expect(abs(afterResume - 67.5) < 0.0001)
    }
}

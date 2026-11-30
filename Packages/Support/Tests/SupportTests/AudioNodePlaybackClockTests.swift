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

        // 模拟正常播放推进至十一点五秒采样位置
        let tPlaying = clock.currentTime(
            sampleTime: 552_000,
            isNodePlaying: true,
            hostDeltaSeconds: 0.01,
            playbackRate: 1.0
        )
        #expect(abs(tPlaying - 11.51) < 0.001)

        // 触发暂停并验证音频节点保留当前采样帧计数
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

        // 模拟蓝牙空闲期间多次重复暂停命令与轮询读取均不产生时钟漂移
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

        // 先推进播放位置至十二秒整
        var currentSamples: Int64 = 12 * 48_000
        _ = clock.currentTime(
            sampleTime: currentSamples,
            isNodePlaying: true,
            hostDeltaSeconds: 0,
            playbackRate: 1.0
        )

        // 连续快速切换暂停与播放五十次且每次仅真实推进二十毫秒音频
        for _ in 0..<50 {
            clock.pause(
                sampleTime: currentSamples,
                isNodePlaying: false,
                hostDeltaSeconds: 0,
                playbackRate: 1.0
            )
            let reschedule = clock.beginPlay(engineIsRunning: true)
            #expect(reschedule == nil)
            currentSamples += 960 // 每次循环仅推进二十毫秒真实采样帧
            let reported = clock.currentTime(
                sampleTime: currentSamples,
                isNodePlaying: true,
                hostDeltaSeconds: 0,
                playbackRate: 1.0
            )
            let expected = Double(currentSamples) / sampleRate
            #expect(abs(reported - expected) < 0.0001)
        }

        // 验证累计播放时间精确等于十三秒而非错误累加调度起点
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

        // 在暂停状态下拖拽进度条至六十五点五秒
        clock.recordSchedule(from: 65.5)
        #expect(clock.currentTime(sampleTime: nil, isNodePlaying: false, hostDeltaSeconds: nil, playbackRate: 1.0) == 65.5)

        // 暂停期间发生声卡重配时不立即触发重调度，留待恢复播放时重排
        #expect(clock.noteConfigurationChanged() == nil)
        let rescheduleTarget = clock.beginPlay(engineIsRunning: false)
        #expect(rescheduleTarget == 65.5)
        clock.recordSchedule(from: 65.5)

        // 验证重调度恢复播放两秒后精确推进至六十七点五秒
        let afterResume = clock.currentTime(
            sampleTime: 88_200,
            isNodePlaying: true,
            hostDeltaSeconds: 0,
            playbackRate: 1.0
        )
        #expect(abs(afterResume - 67.5) < 0.0001)
    }
}

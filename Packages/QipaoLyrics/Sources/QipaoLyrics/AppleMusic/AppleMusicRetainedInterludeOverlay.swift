// 移动端间奏打断过渡叠层视图（桌面端使用独立副本）
#if os(iOS)
import SwiftUI

struct AppleMusicRetainedInterludePresentation: Identifiable, Equatable {
    let id = UUID()
    let interlude: LyricInterlude
    let frame: CGRect
}

/// 在间奏被打断强制切行时将三圆点固定于原视口坐标，配合下方歌词列表平滑上移。
struct AppleMusicRetainedInterludeOverlay: View {
    private let motionProfile = AppleMusicInterludeMotionProfile.iOS26_6

    @Environment(PlayerStore.self) private var player

    let presentation: AppleMusicRetainedInterludePresentation
    let isAnimationActive: Bool
    let advanceTime: TimeInterval
    let onFinished: (AppleMusicRetainedInterludePresentation.ID) -> Void

    var body: some View {
        AppleMusicLyricInterludeView(
            interlude: presentation.interlude,
            isVisible: true,
            isAnimationActive: isAnimationActive,
            advanceTime: advanceTime,
            onInterfaceInteraction: nil
        )
        .frame(
            width: max(presentation.frame.width, 0),
            height: motionProfile.viewHeight,
            alignment: .leading
        )
        .offset(
            x: presentation.frame.minX,
            y: presentation.frame.minY
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: lifecycleTrigger) {
            await finishAtAbsoluteVisualEnd()
        }
    }

    private var lifecycleTrigger: LifecycleTrigger {
        LifecycleTrigger(
            presentationID: presentation.id,
            songID: player.currentSong?.id,
            seekRevision: player.seekRevision,
            isPlaying: player.isPlaying,
            isAnimationActive: isAnimationActive,
            advanceTime: advanceTime
        )
    }

    private func finishAtAbsoluteVisualEnd() async {
        guard isAnimationActive else { return }
        let timing = motionProfile.timing(for: presentation.interlude)

        while !Task.isCancelled {
            let playbackTime = player.estimatedProgress() + advanceTime
            guard playbackTime >= timing.cueOutTime,
                  playbackTime < timing.visualEndTime else {
                onFinished(presentation.id)
                return
            }
            guard player.isPlaying else { return }

            do {
                try await Task.sleep(
                    for: .seconds(timing.visualEndTime - playbackTime)
                )
            } catch {
                return
            }
        }
    }
}

private struct LifecycleTrigger: Hashable {
    let presentationID: AppleMusicRetainedInterludePresentation.ID
    let songID: String?
    let seekRevision: Int
    let isPlaying: Bool
    let isAnimationActive: Bool
    let advanceTime: TimeInterval
}
#endif

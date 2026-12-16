import QipaoCore
import SwiftUI
import QipaoDesignSystem

enum DesktopBottomProgressMetrics {
    static let idleTrackHeight: CGFloat = 3
    static let expandedTrackHeight: CGFloat = 10
    static let interactionStripHeight: CGFloat = 14
    static let collapsedProgressHorizontalScale: CGFloat = 0.985
}

/// 底部迷你播放栏进度条容器，将高频时钟读取收敛至叶子视图。
struct DesktopBottomSeekBar: View {
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let activeChorus: (start: TimeInterval, duration: TimeInterval)?
    let isExpanded: Bool
    let isPressed: Bool
    let isVisible: Bool
    let onSeek: (TimeInterval) -> Void

    @State private var scrubbedElapsed: TimeInterval?

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            DesktopBottomSeekTrackLeaf(
                clock: clock,
                width: width,
                duration: duration,
                scrubbedElapsed: scrubbedElapsed,
                activeChorus: activeChorus,
                isExpanded: isExpanded,
                isPressed: isPressed,
                isVisible: isVisible
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(max(value.location.x / width, 0), 1)
                        scrubbedElapsed = Double(fraction) * max(duration, 0)
                    }
                    .onEnded { value in
                        let fraction = min(max(value.location.x / width, 0), 1)
                        let target = Double(fraction) * max(duration, 0)
                        scrubbedElapsed = nil
                        onSeek(target)
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel(Text(tr("播放进度")))
    }
}

/// 隔离 5Hz 播放进度刷新的底部进度轨道叶子视图。
private struct DesktopBottomSeekTrackLeaf: View {
    let clock: PlayerProgressClock
    let width: CGFloat
    let duration: TimeInterval
    let scrubbedElapsed: TimeInterval?
    let activeChorus: (start: TimeInterval, duration: TimeInterval)?
    let isExpanded: Bool
    let isPressed: Bool
    let isVisible: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.primary.opacity(trackOpacity))

            if let chorus = activeChorus, duration > 0 {
                let startFrac = CGFloat(min(max(chorus.start / duration, 0), 1))
                let lenFrac = CGFloat(min(max(chorus.duration / duration, 0.015), 1 - Double(startFrac)))
                Capsule()
                    .fill(Color.primary.opacity(isExpanded ? 0.45 : 0.30))
                    .frame(width: max(4, width * lenFrac), height: trackHeight)
                    .offset(x: width * startFrac)
            }

            Rectangle()
                .fill(.primary.opacity(fillOpacity))
                .frame(width: ((width * progressFraction) * 2).rounded() / 2)
        }
        .clipShape(.capsule)
        .frame(width: width, height: trackHeight)
        .scaleEffect(
            x: isExpanded ? 1 : 1 / DesktopBottomProgressMetrics.collapsedProgressHorizontalScale,
            y: isPressed ? 1.14 : 1
        )
    }

    private var progressFraction: CGFloat {
        guard isVisible else { return 0 }
        let safeDuration = max(duration, 0)
        guard safeDuration > 0 else { return 0 }
        let activeElapsed = scrubbedElapsed ?? clock.elapsed
        return CGFloat(min(max(activeElapsed / safeDuration, 0), 1))
    }

    private var trackHeight: CGFloat {
        isExpanded
            ? DesktopBottomProgressMetrics.expandedTrackHeight
            : DesktopBottomProgressMetrics.idleTrackHeight
    }

    private var trackOpacity: Double { isExpanded ? 0.28 : 0.20 }
    private var fillOpacity: Double { isExpanded ? 0.88 : 0.72 }
}

/// 隔离 1Hz 秒级时间戳刷新的底部展开时间栏叶子视图。
private struct DesktopBottomTimestampsRowLeaf: View {
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let hasActiveChorus: Bool
    let onSeekToChorus: () -> Void

    var body: some View {
        let elapsedSec = Double(clock.elapsedSecond)
        HStack {
            Text(Self.formatClock(elapsedSec))
            if hasActiveChorus {
                Button(action: onSeekToChorus) {
                    Text(tr("跳至副歌"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.95, hoverScale: 1.02))
            }
            Spacer()
            Text("−" + Self.formatClock(max(duration - elapsedSec, 0)))
        }
        .font(.system(size: 12).monospacedDigit())
        .foregroundStyle(.primary)
        .frame(height: 15)
    }

    private static func formatClock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(Int(time), 0)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct DesktopBottomMetadataSlot: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: any Playable

    @State private var isProgressExpanded = false
    @State private var isArtworkHovered = false
    @GestureState private var isProgressPressed = false

    var body: some View {
        ZStack(alignment: .bottom) {
            metadataContent
                .blur(radius: isProgressExpanded ? 7 : 0)
                .allowsHitTesting(!isProgressExpanded)

            progressOverlay
        }
        .frame(height: DesktopBottomPlayerMetrics.outerHeight)
        .contentShape(.rect)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($isProgressPressed) { _, pressed, _ in
                    guard isProgressExpanded else { return }
                    pressed = true
                }
        )
        .animation(reduceMotion ? nil : DesktopPlayerMotion.progressPress, value: isProgressPressed)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                if isProgressExpanded || (!isArtworkHovered && location.y >= 38) {
                    setProgressExpanded(true)
                }
            case .ended:
                setProgressExpanded(false)
            }
        }
        .task(id: track.uniqueId) {
            await model.artwork.load(track: track, side: 36)
        }
    }

    private var metadataContent: some View {
        HStack(spacing: 4) {
            Button {
                model.ui.inspector = nil
                withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                    model.ui.isNowPlayingPresented = true
                }
            } label: {
                HStack(spacing: 9) {
                    artwork

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(track.displayTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)

                            if player.isFetchingFile {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                        }
                        Text(track.displayPerformer)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.99, hoverScale: 1.0))
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            playerMenu
                .padding(.bottom, 6)
        }
    }

    private var artwork: some View {
        ZStack {
            DesktopArtworkView(track: track, side: 36, cornerRadius: 6)
                .frame(width: 36, height: 36)

            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(.black.opacity(isArtworkHovered ? 0.34 : 0))
                .frame(width: 36, height: 36)

            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.36), radius: 2, y: 1)
                .opacity(isArtworkHovered ? 1 : 0)
                .scaleEffect(isArtworkHovered ? 1 : 0.68)
        }
        .frame(width: 36, height: 36)
        .scaleEffect(isArtworkHovered && !reduceMotion ? 1.12 : 1)
        .shadow(
            color: .black.opacity(isArtworkHovered ? 0.24 : 0),
            radius: isArtworkHovered ? 7 : 0,
            y: isArtworkHovered ? 3 : 0
        )
        .zIndex(2)
        .onHover(perform: setArtworkHovered)
    }

    private var progressOverlay: some View {
        VStack(spacing: 4) {
            if isProgressExpanded {
                DesktopBottomTimestampsRowLeaf(
                    clock: player.clock,
                    duration: player.duration,
                    hasActiveChorus: player.activeChorus != nil,
                    onSeekToChorus: { player.seekToChorus() }
                )
                .transition(.blurReplace.combined(with: .scale(0.94, anchor: .bottom)))
            }

            DesktopBottomSeekBar(
                clock: player.clock,
                duration: player.duration,
                activeChorus: player.activeChorus,
                isExpanded: isProgressExpanded,
                isPressed: isProgressPressed,
                isVisible: !model.ui.isNowPlayingPresented && !model.ui.isMainWindowOccluded,
                onSeek: { player.seek(to: $0) }
            )
            .frame(height: DesktopBottomProgressMetrics.interactionStripHeight)
            .contentShape(.rect)
        }
        .padding(.bottom, 1)
        .scaleEffect(
            x: isProgressPressed
                ? 1.022
                : isProgressExpanded
                    ? 1
                    : DesktopBottomProgressMetrics.collapsedProgressHorizontalScale,
            y: isProgressPressed ? 1.06 : 1,
            anchor: .bottom
        )
    }

    private var playerMenu: some View {
        let isKept = library.isFavorite(track.uniqueId)
        return Menu {
            Button(isKept ? tr("取消喜欢") : tr("喜欢"),
                   systemImage: isKept ? "heart.slash" : "heart") {
                library.toggleFavorite(track)
            }
            if player.activeChorus != nil {
                Button(tr("跳至副歌高潮"), systemImage: "bolt.horizontal") {
                    player.seekToChorus()
                }
            }
            Menu(tr("音质选择"), systemImage: "waveform") {
                ForEach(QipaoAudioQuality.allCases) { quality in
                    Button {
                        player.preferredQuality = quality
                    } label: {
                        HStack {
                            Text(quality.displayTitle)
                            if player.preferredQuality == quality {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            if !track.uniqueId.hasPrefix("local:") {
                Button(tr("开启相似歌曲漫游"), systemImage: "waveform.path.ecg") {
                    let held = track
                    Task {
                        await model.catalog.startRelatedRadio(seedTrack: held, player: player, library: library)
                    }
                }
            }
            Menu {
                ForEach(QipaoSleepTimerOption.allCases) { opt in
                    Button {
                        player.setSleepTimer(opt)
                    } label: {
                        HStack {
                            Text(opt.displayTitle)
                            if player.sleepTimerOption == opt {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                if let badge = player.sleepTimerStatusLabel {
                    Label(tr("睡眠定时（\(badge)）"), systemImage: "moon.zzz.fill")
                } else {
                    Label(tr("睡眠定时"), systemImage: "moon.zzz")
                }
            }
            Button(tr("不喜欢此内容"), systemImage: "hand.thumbsdown") {
                Task { await model.catalog.dislike(track, player: player) }
            }
            if !track.isDownloaded && !track.uniqueId.hasPrefix("local:") {
                Button(tr("下载到本地"), systemImage: "arrow.down.circle") {
                    let sound = player, held = track
                    Task { await sound.download(held) }
                }
            }
            Button(tr("查看歌曲评论"), systemImage: "bubble.left.and.bubble.right") {
                model.ui.toggleInspector(.comments)
            }

            Divider()
            DesktopPlaylistMenuItems(track: track)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(.circle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func setArtworkHovered(_ hovered: Bool) {
        guard isArtworkHovered != hovered else { return }
        withAnimation(reduceMotion ? nil
            : hovered ? DesktopPlayerMotion.artworkHover : DesktopPlayerMotion.artworkRest) {
            isArtworkHovered = hovered
        }
    }

    private func setProgressExpanded(_ expanded: Bool) {
        guard isProgressExpanded != expanded else { return }
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.progress(expanded: expanded)) {
            isProgressExpanded = expanded
        }
    }
}

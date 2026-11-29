import SwiftUI
import TelegramDesignSystem

enum DesktopBottomProgressMetrics {
    static let collapsedProgressHorizontalScale: CGFloat = 0.985
    static let expandedTrackHeight: CGFloat = 8
    static let idleTrackHeight: CGFloat = 2
    static let interactionStripHeight: CGFloat = 14
}

struct DesktopBottomSeekBar: View {
    @EnvironmentObject private var player: Player
    let isExpanded: Bool
    let isPressed: Bool
    let isVisible: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            progressTrack(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard isExpanded else { return }
                            let fraction = min(max(value.location.x / width, 0), 1)
                            player.seek(to: Double(fraction) * max(player.duration, 0))
                        }
                )
        }
        .allowsHitTesting(isExpanded)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(Text(tr("播放进度")))
    }

    private func progressTrack(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.primary.opacity(trackOpacity))

            if let chorus = player.activeChorus, player.duration > 0 {
                let startFrac = CGFloat(min(max(chorus.start / player.duration, 0), 1))
                let lenFrac = CGFloat(min(max(chorus.duration / player.duration, 0.015), 1 - Double(startFrac)))
                Capsule()
                    .fill(MusicTint.accent.opacity(isExpanded ? 0.52 : 0.38))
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
        let duration = max(player.duration, 0)
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(player.clock.elapsed / duration, 0), 1))
    }

    private var trackHeight: CGFloat {
        isExpanded
            ? DesktopBottomProgressMetrics.expandedTrackHeight
            : DesktopBottomProgressMetrics.idleTrackHeight
    }

    private var trackOpacity: Double { isExpanded ? 0.30 : 0.24 }
    private var fillOpacity: Double { isExpanded ? 0.86 : 0.70 }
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
                if isProgressExpanded || location.y >= 38 {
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

                            if track.isVIPTrack {
                                QipaoTrackVIPBadge()
                            }

                            if track.isAITrack {
                                QipaoTrackAIBadge()
                            }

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
            .buttonStyle(.plain)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            playerMenu
        }
    }

    private var artwork: some View {
        ZStack {
            DesktopArtworkView(track: track, side: 36, cornerRadius: 6)

            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(isArtworkHovered ? 0.32 : 0))

            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.36), radius: 2, y: 1)
                .opacity(isArtworkHovered ? 1 : 0)
                .blur(radius: isArtworkHovered ? 0 : 1.8)
                .scaleEffect(isArtworkHovered ? 1 : 0.62)
        }
        .frame(width: 36, height: 36)
        .scaleEffect(isArtworkHovered ? 1.18 : 1)
        .shadow(color: .black.opacity(isArtworkHovered ? 0.26 : 0),
                radius: isArtworkHovered ? 8 : 0, y: isArtworkHovered ? 4 : 0)
        .zIndex(2)
        .onHover(perform: setArtworkHovered)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            if let coverURL = track.highResCoverURL {
                Button(tr("查看高清封面"), systemImage: "magnifyingglass") {
                    DesktopCommentImagePreviewController.shared.presentCover(
                        url: coverURL,
                        title: track.displayTitle
                    )
                }
                Button(tr("复制封面图片"), systemImage: "doc.on.doc") {
                    Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: coverURL) }
                }
                Button(tr("保存封面图片…"), systemImage: "arrow.down.to.line") {
                    Task { await DesktopCommentImagePreviewController.saveRemoteImage(from: coverURL, suggestedName: track.displayTitle) }
                }
            }
        }
    }

    private var progressOverlay: some View {
        VStack(spacing: 4) {
            if isProgressExpanded {
                HStack(spacing: 6) {
                    Text(clock(Double(player.clock.elapsedSecond)))
                    if player.activeChorus != nil {
                        Button(tr("跳至副歌")) {
                            player.seekToChorus()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)
                    }
                    Spacer()
                    Text("−" + clock(max(player.duration - Double(player.clock.elapsedSecond), 0)))
                }
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(height: 15)
                .transition(.blurReplace.combined(with: .scale(0.94, anchor: .bottom)))
            }

            DesktopBottomSeekBar(
                isExpanded: isProgressExpanded,
                isPressed: isProgressPressed,
                isVisible: !model.ui.isNowPlayingPresented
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
            if !track.uniqueId.hasPrefix("local:") {
                Button(tr("开启相似歌曲漫游"), systemImage: "sparkles") {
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
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 26, height: 26)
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

    private func clock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(Int(time), 0)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

import AppKit
import AVFoundation
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Layer-backed `AVPlayerLayer` surface for rendering decrypted Qishui MV / Douyin `ugc_video` streams inside Now Playing and Stream Feed.
struct DesktopInlineVideoSurface: NSViewRepresentable {
    let avPlayer: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    func makeNSView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.videoGravity = videoGravity
        view.playerLayer.player = avPlayer
        return view
    }

    func updateNSView(_ nsView: PlayerLayerView, context: Context) {
        if nsView.playerLayer.videoGravity != videoGravity {
            nsView.playerLayer.videoGravity = videoGravity
        }
        if nsView.playerLayer.player !== avPlayer {
            nsView.playerLayer.player = avPlayer
        }
    }

    final class PlayerLayerView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspect
            playerLayer.backgroundColor = NSColor.black.cgColor
            layer = playerLayer
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError()
        }
    }
}

struct DesktopNowPlayingArtwork: View {
    private static let pausedArtworkScale: CGFloat = 0.74

    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: (any Playable)?
    let pausedSize: CGFloat
    let isPlaying: Bool

    @State private var bounceScale: CGFloat = 1

    private var showsVideo: Bool {
        player.activeVideoPlayer != nil && player.prefersVideoDisplay
    }

    private var videoAspect: CGFloat {
        player.activeVideoAspectRatio ?? (16.0 / 9.0)
    }

    var body: some View {
        Group {
            if showsVideo, let avPlayer = player.activeVideoPlayer {
                let targetWidth = pausedSize / Self.pausedArtworkScale
                let fittedHeight = min(targetWidth, targetWidth / max(videoAspect, 0.56))
                let fittedWidth = fittedHeight * videoAspect
                DesktopInlineVideoSurface(avPlayer: avPlayer, videoGravity: .resizeAspect)
                    .frame(width: min(fittedWidth, targetWidth), height: fittedHeight)
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.36), radius: 22, y: 12)
                    .onTapGesture {
                        player.toggle()
                    }
            } else if player.isVinylTurntableMode {
                let stageSide = pausedSize * 1.28
                DesktopVinylTurntableView(
                    track: track,
                    stageSide: stageSide,
                    isPlaying: isPlaying
                )
                .frame(width: pausedSize, height: pausedSize)
            } else {
                Group {
                    if let track {
                        DesktopArtworkView(track: track, side: pausedSize, cornerRadius: 11)
                    } else {
                        Color.secondary.opacity(MusicArtworkMetrics.placeholderFill)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(width: pausedSize, height: pausedSize)
                .scaleEffect(expansionScale * bounceScale)
                .shadow(
                    color: .black.opacity(isPlaying ? 0.34 : 0.18),
                    radius: isPlaying ? 26 : 14,
                    y: isPlaying ? 15 : 8
                )
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.48), value: isPlaying)
        .task(id: isPlaying) {
            await animateBounce(whenPlaying: isPlaying)
        }
        .contextMenu {
            if let coverURL = track?.highResCoverURL {
                Button(tr("查看高清封面"), systemImage: "magnifyingglass") {
                    DesktopCommentImagePreviewController.shared.presentCover(
                        url: coverURL,
                        title: track?.displayTitle ?? tr("歌曲封面")
                    )
                }
                Button(tr("复制封面图片"), systemImage: "doc.on.doc") {
                    Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: coverURL) }
                }
                Button(tr("保存封面图片…"), systemImage: "arrow.down.to.line") {
                    Task {
                        await DesktopCommentImagePreviewController.saveRemoteImage(
                            from: coverURL,
                            suggestedName: track?.displayTitle
                        )
                    }
                }
            }
        }
    }

    private var expansionScale: CGFloat {
        isPlaying ? 1 / Self.pausedArtworkScale : 1
    }

    private func animateBounce(whenPlaying: Bool) async {
        bounceScale = 1
        guard whenPlaying, !reduceMotion else { return }
        await Task.yield()
        withAnimation(.easeOut(duration: 0.17)) {
            bounceScale = 1.055
        }
        do {
            try await Task.sleep(for: .milliseconds(170))
        } catch {
            return
        }
        withAnimation(.spring(duration: 0.42, bounce: 0.24)) {
            bounceScale = 1
        }
    }
}

struct DesktopNowPlayingProgress: View {
    private static let idleTrackHeight: CGFloat = 8
    private static let expandedTrackHeight: CGFloat = 18
    private static let expansionAnimation = Animation.timingCurve(0.25, 0.10, 0.25, 1, duration: 0.32)
    private static let collapseAnimation = Animation.timingCurve(0.20, 0.80, 0.20, 1, duration: 0.40)

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTrackExpanded = false
    @State private var scrubbedProgress: TimeInterval?
    @State private var inactiveProgress: TimeInterval = 0
    @State private var showsQualityPopover = false

    let tint: Color
    let isActive: Bool
    var scale: CGFloat = 1

    private var contentScale: CGFloat { max(scale, 1) }

    var body: some View {
        VStack(spacing: 0) {
            progressSlider

            HStack {
                Text(clock(elapsedSecond))
                    .contentTransition(.numericText(value: Double(elapsedSecond)))

                Spacer()

                if let activeQ = player.activeQuality {
                    Button {
                        showsQualityPopover.toggle()
                    } label: {
                        Text(player.playbackRate != 1.0 ? "\(activeQ.badgeLabel)·\(player.playbackSpeedLabel)" : activeQ.badgeLabel)
                            .font(.system(size: 9.5 * contentScale, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.84))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(.white.opacity(0.15), in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .help(tr("查看音质详情、倍速与输出设备"))
                    .popover(isPresented: $showsQualityPopover, arrowEdge: .top) {
                        QishuiSoundQualityPopover()
                            .environment(model)
                            .environmentObject(player)
                            .environmentObject(lyricsPrefs)
                    }

                    Spacer()
                } else if player.current != nil {
                    Button {
                        showsQualityPopover.toggle()
                    } label: {
                        Text(player.playbackRate != 1.0 ? tr("本地·\(player.playbackSpeedLabel)") : tr("本地原盘"))
                            .font(.system(size: 9.5 * contentScale, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.84))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(.white.opacity(0.15), in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showsQualityPopover, arrowEdge: .top) {
                        QishuiSoundQualityPopover()
                            .environment(model)
                            .environmentObject(player)
                            .environmentObject(lyricsPrefs)
                    }

                    Spacer()
                }

                Text("−" + clock(remainingSecond))
                    .contentTransition(.numericText(value: Double(remainingSecond)))
            }
            .font(.system(size: 10 * contentScale).monospacedDigit())
            .foregroundStyle(tint.opacity(0.82))
            .padding(.top, 3 * contentScale)
        }
        .onChange(of: isActive, initial: true) { _, active in
            guard !active else { return }
            inactiveProgress = player.elapsed
        }
    }

    private var progressSlider: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            progressTrack(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if scrubbedProgress == nil {
                                setTrackExpanded(true)
                            }
                            let fraction = min(max(value.location.x / width, 0), 1)
                            let target = Double(fraction) * maximumProgress
                            scrubbedProgress = target
                            player.seek(to: target)
                        }
                        .onEnded { value in
                            let fraction = min(max(value.location.x / width, 0), 1)
                            let target = Double(fraction) * maximumProgress
                            player.seek(to: target)
                            scrubbedProgress = nil
                            setTrackExpanded(false)
                        }
                )
        }
        .frame(height: Self.expandedTrackHeight * contentScale)
        .contentShape(.rect)
    }

    private func progressTrack(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(tint.opacity(0.22))

            if let chorus = player.effectiveChorus, maximumProgress > 0 {
                let startFrac = CGFloat(min(max(chorus.start / maximumProgress, 0), 1))
                let lenFrac = CGFloat(min(max(chorus.duration / maximumProgress, 0.015), 1 - Double(startFrac)))
                Capsule()
                    .fill(MusicTint.accent.opacity(0.58))
                    .frame(width: max(5, width * lenFrac), height: trackHeight)
                    .offset(x: width * startFrac)
            }

            Rectangle()
                .fill(tint)
                .frame(width: width * progressFraction)
        }
        .clipShape(.capsule)
        .frame(width: width, height: trackHeight)
    }

    private var displayedProgress: TimeInterval {
        min(max(scrubbedProgress ?? (isActive ? player.clock.elapsed : inactiveProgress), 0),
            max(player.duration, 0))
    }

    private var maximumProgress: TimeInterval { max(player.duration, 1) }

    private var progressFraction: CGFloat {
        guard maximumProgress > 0 else { return 0 }
        return CGFloat(min(max(displayedProgress / maximumProgress, 0), 1))
    }

    private var trackHeight: CGFloat {
        (isTrackExpanded ? Self.expandedTrackHeight : Self.idleTrackHeight) * contentScale
    }

    private var elapsedSecond: Int { max(Int(displayedProgress), 0) }
    private var remainingSecond: Int { max(Int(max(player.duration - displayedProgress, 0)), 0) }

    private func setScrubbing(_ scrubbing: Bool) {
        if scrubbing {
            scrubbedProgress = displayedProgress
            setTrackExpanded(true)
        } else {
            if let scrubbedProgress {
                player.seek(to: scrubbedProgress)
            }
            scrubbedProgress = nil
            setTrackExpanded(false)
        }
    }

    private func setTrackExpanded(_ expanded: Bool) {
        guard isTrackExpanded != expanded else { return }
        guard !reduceMotion else {
            isTrackExpanded = expanded
            return
        }
        withAnimation(expanded ? Self.expansionAnimation : Self.collapseAnimation) {
            isTrackExpanded = expanded
        }
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct DesktopNowPlayingColumn: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let layout: DesktopNowPlayingLayout
    let tint: Color
    let isActive: Bool
    @Binding var activePage: DesktopInspector

    @State private var showsListenTogether = false

    private var activeCommentCount: Int {
        guard let id = player.current?.uniqueId else { return 0 }
        return catalog.commentCountCache[id] ?? 0
    }

    var body: some View {
        let elementScale = layout.elementScale

        VStack(alignment: .leading, spacing: 0) {
            DesktopNowPlayingArtwork(
                track: player.current,
                pausedSize: layout.artworkSize,
                isPlaying: player.isPlaying
            )
            .frame(maxWidth: .infinity)
            .padding(.top, layout.artworkTopInset)

            HStack(alignment: .bottom, spacing: 8 * elementScale) {
                metadata(elementScale: elementScale)

                Spacer(minLength: 6 * elementScale)

                if player.activeVideoPlayer != nil || player.current?.isVideoMedia == true {
                    videoDisplayToggleButton(elementScale: elementScale)
                }

                favouriteButton(elementScale: elementScale)
                commentButton(elementScale: elementScale)
                posterButton(elementScale: elementScale)
                rowMenu(elementScale: elementScale)
            }
            .padding(.top, layout.metadataTopInset)

            DesktopNowPlayingProgress(tint: tint, isActive: isActive, scale: elementScale)
                .padding(.top, 23 * elementScale)

            DesktopNowPlayingControls(
                prominentWidth: layout.playerWidth,
                prominentScale: elementScale
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 22 * elementScale)

            Spacer()
        }
    }

    private func metadata(elementScale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5 * elementScale) {
            HStack(spacing: 6 * elementScale) {
                Text(player.current?.displayTitle ?? tr("暂未播放"))
                    .font(.system(size: 18 * elementScale, weight: .bold))
                    .lineLimit(1)

                if player.current?.isVIPTrack == true {
                    QishuiTrackVIPBadge()
                }

                if player.current?.isAITrack == true {
                    QishuiTrackAIBadge(darkBackground: true)
                }
            }
            if let qTrack = player.current as? QishuiTrack,
               let firstArtist = qTrack.artists?.first,
               !firstArtist.id.isEmpty {
                Button {
                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                        model.ui.isNowPlayingPresented = false
                    }
                    model.ui.navigate(to: .artist(firstArtist))
                } label: {
                    Text(player.current?.displayPerformer ?? "")
                        .font(.system(size: 14 * elementScale, weight: .medium))
                        .foregroundStyle(.white.opacity(0.64))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help(tr("查看歌手详情"))
            } else {
                Text(player.current?.displayPerformer ?? "")
                    .font(.system(size: 14 * elementScale, weight: .medium))
                    .foregroundStyle(.white.opacity(0.60))
                    .lineLimit(1)
            }
        }
    }

    private func commentButton(elementScale: CGFloat) -> some View {
        let isShowingComments = activePage == .comments
        let count = activeCommentCount

        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                activePage = isShowingComments ? .lyrics : .comments
            }
        } label: {
            if count > 0 {
                HStack(spacing: 4.5 * elementScale) {
                    Image(systemName: isShowingComments ? "bubble.left.fill" : "bubble.left")
                        .font(.system(size: 12.5 * elementScale, weight: .semibold))
                        .foregroundStyle(isShowingComments ? MusicTint.accent : .white)

                    Text(Self.abbreviateCount(count))
                        .font(.system(size: 11.5 * elementScale, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isShowingComments ? MusicTint.accent : .white.opacity(0.92))
                }
                .padding(.horizontal, 9.5 * elementScale)
                .frame(height: 28 * elementScale)
                .contentShape(.capsule)
                .modifier(DesktopNowPlayingGlassCapsule())
            } else {
                Image(systemName: isShowingComments ? "bubble.left.fill" : "bubble.left")
                    .font(.system(size: 13 * elementScale, weight: .semibold))
                    .foregroundStyle(isShowingComments ? MusicTint.accent : .white)
                    .frame(width: 28 * elementScale, height: 28 * elementScale)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
        }
        .buttonStyle(.plain)
        .help(tr("查看评论"))
    }

    private static func abbreviateCount(_ count: Int) -> String {
        switch QishuiL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 {
                return String(format: "%.1fM", Double(count) / 1_000_000.0)
            }
            if count >= 1_000 {
                return String(format: "%.1fK", Double(count) / 1_000.0)
            }
            return "\(count)"
        case .zhHant:
            if count >= 100_000_000 {
                return String(format: "%.1f億", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1f萬", Double(count) / 10_000.0)
            }
            return "\(count)"
        case .zhHans:
            if count >= 100_000_000 {
                return String(format: "%.1f亿", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1fw", Double(count) / 10_000.0)
            }
            return "\(count)"
        }
    }

    private func favouriteButton(elementScale: CGFloat) -> some View {
        let kept = player.current.map { library.isFavorite($0.uniqueId) } == true

        return Button {
            guard let track = player.current else { return }
            library.toggleFavorite(track)
        } label: {
            Image(systemName: kept ? "heart.fill" : "heart")
                .font(.system(size: 13 * elementScale, weight: .semibold))
                .foregroundStyle(kept ? MusicTint.accent : .white)
                .frame(width: 28 * elementScale, height: 28 * elementScale)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(DesktopNowPlayingCircularGlass())
    }

    fileprivate func videoDisplayToggleButton(elementScale: CGFloat) -> some View {
        let showingVideo = player.prefersVideoDisplay
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.08)) {
                player.prefersVideoDisplay.toggle()
            }
        } label: {
            Image(systemName: showingVideo ? "photo" : "play.rectangle.fill")
                .font(.system(size: 12.5 * elementScale, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28 * elementScale, height: 28 * elementScale)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(DesktopNowPlayingCircularGlass())
        .help(tr(showingVideo ? "切换为封面模式" : "切换为视频画面"))
    }

    fileprivate func posterButton(elementScale: CGFloat) -> some View {
        Button {
            if let track = player.current {
                model.ui.openLyricPoster(for: track)
            }
        } label: {
            Image(systemName: "photo.artframe")
                .font(.system(size: 12.5 * elementScale, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28 * elementScale, height: 28 * elementScale)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(DesktopNowPlayingCircularGlass())
        .help(tr("歌词海报工坊"))
    }

    private func listenTogetherButton(elementScale: CGFloat) -> some View {
        let active = model.listenTogether.isActive
        return Button {
            showsListenTogether.toggle()
        } label: {
            Image(systemName: active ? "person.2.wave.2.fill" : "person.2.wave.2")
                .font(.system(size: 12 * elementScale, weight: .semibold))
                .foregroundStyle(active ? MusicTint.accent : .white)
                .frame(width: 28 * elementScale, height: 28 * elementScale)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(DesktopNowPlayingCircularGlass())
        .help(tr("一起听"))
        .popover(isPresented: $showsListenTogether, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(catalog)
                .environmentObject(library)
        }
    }

    private func rowMenu(elementScale: CGFloat) -> some View {
        DesktopNowPlayingOverflowMenu(elementScale: elementScale, showsListenTogether: $showsListenTogether)
    }
}

struct DesktopNowPlayingOverflowMenu: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    let elementScale: CGFloat
    @Binding var showsListenTogether: Bool

    var body: some View {
        Menu {
            if let track = player.current {
                Section(tr("汽水音效")) {
                    ForEach(QishuiAudioEffect.allCases) { preset in
                        Button {
                            player.audioEffect = preset
                        } label: {
                            HStack {
                                Text(preset.displayTitle)
                                if player.audioEffect == preset {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Section(tr("音质选择")) {
                    ForEach(QishuiAudioQuality.allCases) { q in
                        Button {
                            player.preferredQuality = q
                        } label: {
                            HStack {
                                Text(q.displayTitle)
                                if player.preferredQuality == q {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Section(tr("倍速播放")) {
                    ForEach(QishuiPlaybackSpeed.allCases) { speed in
                        Button {
                            player.playbackRate = speed.rawValue
                        } label: {
                            HStack {
                                Text(speed.menuTitle)
                                if abs(player.playbackRate - speed.rawValue) < 0.02 {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                let outputDevs = OutputDeviceMonitor.availableOutputDevices()
                if !outputDevs.isEmpty {
                    Menu(tr("音频输出设备")) {
                        ForEach(outputDevs) { dev in
                            Button {
                                player.selectAudioOutputDevice(dev.id)
                            } label: {
                                HStack {
                                    Text(dev.name)
                                    if dev.isCurrentDefault {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
                Divider()
                Menu(tr("歌词字号")) {
                    ForEach([18, 22, 26, 30, 34, 40], id: \.self) { pt in
                        Button {
                            Lyrics.settings.lyricsFontSize = Double(pt)
                        } label: {
                            HStack {
                                Text(pt == 26 ? tr("\(pt) pt（标准）") : "\(pt) pt")
                                if Int(Lyrics.settings.lyricsFontSize.rounded()) == pt {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Toggle(tr("黑胶唱机模式"), isOn: Binding(
                    get: { player.isVinylTurntableMode },
                    set: { player.isVinylTurntableMode = $0 }
                ))
                Toggle(tr("气氛弹幕"), isOn: Binding(
                    get: { player.isDanmakuEnabled },
                    set: { player.isDanmakuEnabled = $0 }
                ))
                Toggle(tr("副歌巡航模式"), isOn: Binding(
                    get: { player.isChorusPreviewMode },
                    set: { player.isChorusPreviewMode = $0 }
                ))
                Toggle(tr("无限漫游续播"), isOn: Binding(
                    get: { player.isAutoplayEnabled },
                    set: { player.isAutoplayEnabled = $0 }
                ))
                Menu {
                    ForEach(QishuiSleepTimerOption.allCases) { opt in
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
                Button(tr("开启相似歌曲漫游"), systemImage: "sparkles") {
                    Task { await model.catalog.startRelatedRadio(seedTrack: track, player: player, library: library) }
                }
                Button(tr("不喜欢此内容"), systemImage: "hand.thumbsdown") {
                    Task { await model.catalog.dislike(track, player: player) }
                }
                Divider()
                Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
                    model.ui.openLyricPoster(for: track)
                }
                Button(tr("发起一起听…"), systemImage: "person.2.wave.2") {
                    showsListenTogether = true
                }
                if !track.uniqueId.hasPrefix("local:") {
                    Button(tr("复制分享口令"), systemImage: "square.and.arrow.up") {
                        let held = track
                        Task {
                            await model.catalog.copyShareLink(
                                itemType: "track",
                                itemID: held.uniqueId,
                                title: held.displayTitle,
                                subtitle: held.displayPerformer
                            )
                        }
                    }
                }
                if !track.isDownloaded && !track.uniqueId.hasPrefix("local:") {
                    Button(tr("下载到本地"), systemImage: "arrow.down.circle") {
                        let sound = player, held = track
                        Task { await sound.download(held) }
                    }
                }
                Button(tr("桌面歌词"), systemImage: "captions.bubble") {
                    model.floatingLyrics.toggle()
                }
                Divider()
                DesktopPlaylistMenuItems(track: track)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13 * elementScale, weight: .semibold))
                .frame(width: 28 * elementScale, height: 28 * elementScale)
                .contentShape(.circle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(.white)
        .foregroundStyle(.white)
        .modifier(DesktopNowPlayingCircularGlass())
        .popover(isPresented: $showsListenTogether, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(library)
        }
    }
}

struct DesktopNowPlayingControls: View {
    @EnvironmentObject private var player: Player
    var prominentWidth: CGFloat
    var prominentScale: CGFloat = 1

    private var scale: CGFloat { max(prominentScale, 1) }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                player.setShuffled(!player.isShuffled)
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(player.isShuffled ? MusicTint.accent : .white.opacity(0.62))
                    .frame(width: 28 * scale, height: 28 * scale)
            }

            Spacer()

            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 22 * scale, weight: .semibold))
                    .frame(width: 36 * scale, height: 36 * scale)
            }
            .disabled(!player.hasPrevious)

            Spacer()

            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34 * scale, weight: .bold))
                    .contentTransition(
                        .symbolEffect(.replace, options: .speed(DesktopPlayerMotion.playbackSymbolSpeed))
                    )
                    .frame(width: 48 * scale, height: 48 * scale)
            }

            Spacer()

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 22 * scale, weight: .semibold))
                    .frame(width: 36 * scale, height: 36 * scale)
            }
            .disabled(!player.hasNext)

            Spacer()

            Button {
                player.cycleRepeatMode()
            } label: {
                Image(systemName: player.repeatSystemImage)
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.62) : MusicTint.accent)
                    .frame(width: 28 * scale, height: 28 * scale)
            }
        }
        .frame(width: prominentWidth)
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

/// Centered, true-aspect-ratio Cinema Stage for Qishui MVs & Douyin Music Videos (`16:9`, `21:9`, `4:3`, or `9:16` vertical).
/// Replaces the 2-column lyrics split when playing a video so there is no empty "No Lyrics Available" pane on the right.
struct DesktopNowPlayingVideoCinemaView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewport: CGSize
    let layout: DesktopNowPlayingLayout
    let tint: Color
    let isActive: Bool
    @Binding var activePage: DesktopInspector

    @State private var showsListenTogether = false

    private var videoAspect: CGFloat {
        min(max(player.activeVideoAspectRatio ?? (16.0 / 9.0), 0.45), 2.6)
    }

    private var fittedVideoSize: CGSize {
        let scale = layout.elementScale
        let maxW = max(viewport.width - 112, 320)
        let maxH = max(viewport.height - layout.chromeHeight - (188 * scale), 180)
        if maxW / maxH > videoAspect {
            let h = maxH
            return CGSize(width: h * videoAspect, height: h)
        } else {
            let w = maxW
            return CGSize(width: w, height: w / videoAspect)
        }
    }

    private var activeCommentCount: Int {
        guard let id = player.current?.uniqueId else { return 0 }
        return catalog.commentCountCache[id] ?? 0
    }

    var body: some View {
        let scale = layout.elementScale
        let vSize = fittedVideoSize
        let deckWidth = min(max(vSize.width, 440 * scale), 680 * scale)

        VStack(spacing: 0) {
            Spacer(minLength: 10 * scale)

            // True-Aspect-Ratio Video Surface (Zero Cropping)
            ZStack {
                Color.black

                if let avPlayer = player.activeVideoPlayer {
                    DesktopInlineVideoSurface(avPlayer: avPlayer, videoGravity: .resizeAspect)
                } else if let track = player.current {
                    DesktopArtworkView(track: track, side: max(vSize.width, vSize.height), cornerRadius: 0)
                        .opacity(0.75)

                    if player.isFetchingFile {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(.white)
                    }
                }
            }
            .frame(width: vSize.width, height: vSize.height)
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
            }
            .shadow(color: .black.opacity(0.48), radius: 30, y: 16)
            .contentShape(.rect(cornerRadius: 14))
            .onTapGesture {
                player.toggle()
            }

            Spacer(minLength: 16 * scale)

            // Centered Cinema Control Deck
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 10 * scale) {
                    VStack(alignment: .leading, spacing: 4 * scale) {
                        HStack(spacing: 6 * scale) {
                            Text(player.current?.displayTitle ?? tr("暂未播放"))
                                .font(.system(size: 17.5 * scale, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if let mt = player.current?.qishuiMediaType, (mt == "mv" || mt == "ugc_video") {
                                Text(mt == "mv" ? "MV" : tr("视频"))
                                    .font(.system(size: 9.5 * scale, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.86))
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(.white.opacity(0.14), in: .rect(cornerRadius: 4, style: .continuous))
                            }

                            if player.current?.isVIPTrack == true {
                                QishuiTrackVIPBadge()
                            }
                        }

                        if let qTrack = player.current as? QishuiTrack,
                           let firstArtist = qTrack.artists?.first,
                           !firstArtist.id.isEmpty {
                            Button {
                                withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                    model.ui.isNowPlayingPresented = false
                                }
                                model.ui.navigate(to: .artist(firstArtist))
                            } label: {
                                Text(player.current?.displayPerformer ?? "")
                                    .font(.system(size: 13.5 * scale, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.66))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(player.current?.displayPerformer ?? "")
                                .font(.system(size: 13.5 * scale, weight: .medium))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 12 * scale)

                    // Switch to Square Cover + Lyrics Split if desired
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.08)) {
                            player.prefersVideoDisplay = false
                        }
                    } label: {
                        Image(systemName: "photo")
                            .font(.system(size: 12.5 * scale, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28 * scale, height: 28 * scale)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .modifier(DesktopNowPlayingCircularGlass())
                    .help(tr("切换为封面模式"))

                    cinemaFavouriteButton(scale: scale)
                    cinemaCommentButton(scale: scale)
                    cinemaListenTogetherButton(scale: scale)
                    DesktopNowPlayingOverflowMenu(elementScale: scale, showsListenTogether: $showsListenTogether)
                }

                DesktopNowPlayingProgress(tint: tint, isActive: isActive, scale: scale)
                    .padding(.top, 14 * scale)

                DesktopNowPlayingControls(
                    prominentWidth: min(deckWidth, 360 * scale),
                    prominentScale: scale
                )
                .frame(maxWidth: .infinity)
                .padding(.top, 14 * scale)
            }
            .frame(width: deckWidth)

            Spacer(minLength: 20 * scale)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.06), value: videoAspect)
    }

    private func cinemaFavouriteButton(scale: CGFloat) -> some View {
        let kept = player.current.map { library.isFavorite($0.uniqueId) } == true
        return Button {
            guard let track = player.current else { return }
            library.toggleFavorite(track)
        } label: {
            Image(systemName: kept ? "heart.fill" : "heart")
                .font(.system(size: 13 * scale, weight: .semibold))
                .foregroundStyle(kept ? MusicTint.accent : .white)
                .frame(width: 28 * scale, height: 28 * scale)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(DesktopNowPlayingCircularGlass())
    }

    private func cinemaCommentButton(scale: CGFloat) -> some View {
        let count = activeCommentCount
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                activePage = .comments
            }
        } label: {
            if count > 0 {
                HStack(spacing: 4.5 * scale) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 12.5 * scale, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("\(count)")
                        .font(.system(size: 11.5 * scale, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 9.5 * scale)
                .frame(height: 28 * scale)
                .contentShape(.capsule)
                .modifier(DesktopNowPlayingGlassCapsule())
            } else {
                Image(systemName: "bubble.left")
                    .font(.system(size: 13 * scale, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28 * scale, height: 28 * scale)
                    .contentShape(.circle)
                    .modifier(DesktopNowPlayingCircularGlass())
            }
        }
        .buttonStyle(.plain)
        .help(tr("查看评论"))
    }

    private func cinemaListenTogetherButton(scale: CGFloat) -> some View {
        let active = model.listenTogether.isActive
        return Button {
            showsListenTogether.toggle()
        } label: {
            Image(systemName: active ? "person.2.wave.2.fill" : "person.2.wave.2")
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundStyle(active ? MusicTint.accent : .white)
                .frame(width: 28 * scale, height: 28 * scale)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .modifier(DesktopNowPlayingCircularGlass())
        .help(tr("一起听"))
        .popover(isPresented: $showsListenTogether, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(catalog)
                .environmentObject(library)
        }
    }
}

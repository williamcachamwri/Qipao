import AppKit
import AVFoundation
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Dedicated `听抖音` ("Listen Douyin") sidebar tab matching 100% of Qishui Mobile `20.4.0`:
/// - Inline hardware-decoded Cinema Stage + 1-click **`闭屏纯听` ("Audio-Only Saver")** mode (`isPureAudioVideoMode`)
/// - Strictly at most **1** `AVPlayerLayer` mounted across the entire app (unmounted when occluded, in `闭屏纯听`, or when Now Playing is open)
/// - Official synced Douyin shelves (`我喜欢的` / `我收藏的` / `历史播放` from `GET /luna/v2/feed/listen-video/module?scene=0`)
/// - Dynamic server categories (`精选推荐`, `长视频合集`, `音乐MV`, `有声小说`, `社会`, `影视解说`, `相声`, `历史`, etc.)
/// - Timestamped chapter jump strip (`视频章节`), clickable `#话题` pills, creator profile routing, `0.75x–2.0x` speed control, comments & infinite pagination.
struct DesktopListenDouyinPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var categoryNamespace
    @Namespace private var modeSwitchNamespace

    @State private var selectedModule: QipaoListenVideoModule?
    @State private var modulePlaylist: QipaoPlaylist?
    @State private var moduleTracks: [QipaoTrack] = []
    @State private var isLoadingModule = false
    @State private var focusedTrackID: String?
    @State private var presentedMixInfo: QipaoDouyinMixInfo?

    private static let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 220, maximum: 310), spacing: 20)
    ]

    private var activeFeedTracks: [QipaoTrack] {
        if selectedModule != nil {
            return moduleTracks
        }
        return catalog.displayedListenDouyinTracks()
    }

    private var stageTrack: QipaoTrack? {
        if let currentQ = player.current as? QipaoTrack, currentQ.isVideoEntity {
            return currentQ
        }
        if let focusedTrackID, let found = activeFeedTracks.first(where: { $0.id == focusedTrackID }) {
            return found
        }
        return activeFeedTracks.first
    }

    /// Ensures **at most ONE** `AVPlayerLayer` is mounted in the entire process at any moment.
    private var shouldMountInlineVideoLayer: Bool {
        guard let stageTrack else { return false }
        return player.current?.uniqueId == stageTrack.id
            && player.activeVideoPlayer != nil
            && player.prefersVideoDisplay
            && !player.isPureAudioVideoMode
            && !model.ui.isNowPlayingPresented
            && !model.ui.isMainWindowOccluded
    }

    private var effectiveModules: [QipaoListenVideoModule] {
        if !catalog.listenVideoModules.isEmpty {
            return catalog.listenVideoModules
        }
        return [
            QipaoListenVideoModule(
                type: "listen_video_my_favourite",
                title: "我喜欢的",
                mediaCount: catalog.savedVideoTracks(library: library).count
            ),
            QipaoListenVideoModule(
                type: "listen_video_aweme_collect",
                title: "我收藏的",
                mediaCount: catalog.myPublishedVideos.count
            ),
            QipaoListenVideoModule(
                type: "listen_video_recent_play",
                title: "历史播放",
                mediaCount: catalog.recentVideoTracks(library: library).count
            )
        ]
    }

    var body: some View {
        let _ = AppLocalization.shared.language

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                headerBar

                if let selectedModule {
                    moduleCollectionSection(module: selectedModule)
                } else {
                    if let featured = stageTrack {
                        heroStageCard(track: featured)
                    }

                    douyinModulesShelf

                    categoryFilterBar

                    feedGridSection
                }
            }
            .padding(.horizontal, 34)
            .padding(.top, 24)
            .padding(.bottom, 36)
        }
        .navigationTitle(Text(tr("听抖音")))
        .task {
            await catalog.ensureListenDouyinReady(library: library)
            if let stage = stageTrack {
                await catalog.prefetchCommentCount(for: stage.id, mediaType: stage.effectiveMediaType)
            }
        }
        .task(id: stageTrack?.id ?? "") {
            if let stage = stageTrack {
                async let cmtTask: Void = catalog.prefetchCommentCount(for: stage.id, mediaType: stage.effectiveMediaType)
                async let mixTask: QipaoDouyinMixInfo? = catalog.resolveVideoMixIfNeeded(for: stage)
                _ = await (cmtTask, mixTask)
            }
        }
        .sheet(item: $presentedMixInfo) { mix in
            DesktopVideoEpisodesSheet(mixInfo: mix, currentTrack: stageTrack)
                .environment(model)
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(catalog)
        }
    }

    // MARK: - Editorial Header & Mode Controls

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("听抖音"))
                    .font(.system(size: 28, weight: .bold))

                Text(tr("闭屏也能听抖音 · 同步抖音喜欢与收藏视频"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            listeningModeSwitch

            playbackSpeedMenu

            Button {
                Task {
                    if let mod = selectedModule {
                        await openModule(mod)
                    } else {
                        await catalog.refreshListenDouyin(library: library)
                    }
                }
            } label: {
                Label(
                    tr(catalog.isLoadingListenDouyin ? "刷新中…" : "换一批"),
                    systemImage: "arrow.clockwise"
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(catalog.isLoadingListenDouyin)
        }
    }

    private var listeningModeSwitch: some View {
        let isAudioOnly = player.isPureAudioVideoMode
        return HStack(spacing: 2) {
            modePillButton(
                title: tr("视频画面"),
                symbol: "play.rectangle",
                isSelected: !isAudioOnly
            ) {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    player.isPureAudioVideoMode = false
                    player.prefersVideoDisplay = true
                }
            }

            modePillButton(
                title: tr("闭屏纯听"),
                symbol: "headphones",
                isSelected: isAudioOnly
            ) {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    player.isPureAudioVideoMode = true
                    player.prefersVideoDisplay = false
                }
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: .capsule)
        .overlay {
            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }

    private func modePillButton(
        title: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
                        .matchedGeometryEffect(id: "douyinListenModeBg", in: modeSwitchNamespace)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var playbackSpeedMenu: some View {
        Menu {
            ForEach(QipaoPlaybackSpeed.allCases) { speed in
                Button {
                    player.playbackRate = speed.rawValue
                } label: {
                    HStack {
                        Text(speed.label)
                        if abs(player.playbackRate - speed.rawValue) < 0.01 {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 11.5, weight: .medium))
                Text("\(tr("倍速")) \(player.playbackSpeedLabel)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.055), in: .capsule)
        .overlay {
            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }

    // MARK: - Featured Cinema & Pure-Audio Hero Stage

    private func heroStageCard(track: QipaoTrack) -> some View {
        let isCurrentTrack = (player.current?.uniqueId == track.id)
        let isPlayingThis = isCurrentTrack && player.isPlaying
        let isLiked = library.isFavorite(track.uniqueId)
        let chapters = track.resolvedVideoChapters
        let tags = Array(track.extractedHashtags.prefix(5))
        let commentCount = catalog.commentCountCache[track.id] ?? track.stats?.countComment ?? 0

        return HStack(alignment: .center, spacing: 22) {
            // Left 16:9 Stage Viewport (strictly at most 1 AVPlayerLayer mounted!)
            ZStack(alignment: .bottomLeading) {
                if shouldMountInlineVideoLayer, let avPlayer = player.activeVideoPlayer {
                    DesktopInlineVideoSurface(avPlayer: avPlayer, videoGravity: .resizeAspect)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                } else {
                    ZStack {
                        DesktopArtworkView(
                            url: track.coverURL(sidePixels: 720),
                            side: 360,
                            cornerRadius: 0
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .overlay(Color.black.opacity(player.isPureAudioVideoMode ? 0.42 : 0.18))

                        if player.isPureAudioVideoMode && isCurrentTrack {
                            VStack(spacing: 8) {
                                Image(systemName: "headphones")
                                    .font(.system(size: 24, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                Text(tr("纯听省电模式 · 已关闭视频解码"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.86))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: .capsule)
                        } else if !isPlayingThis {
                            Image(systemName: "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 46, height: 46)
                                .background(.black.opacity(0.55), in: .circle)
                                .overlay {
                                    Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.5)
                                }
                        }
                    }
                }

                // Bottom subtle scrim with duration & expand button
                HStack(spacing: 8) {
                    Text(track.isLongFormVideo ? tr("长视频") : tr("视频"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(.black.opacity(0.52), in: .rect(cornerRadius: 4.5, style: .continuous))

                    if let dur = Self.formatDuration(track.durationSeconds) {
                        Text(dur)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(.black.opacity(0.52), in: .capsule)
                    }

                    Spacer()

                    Button {
                        playOrFocus(track, openCinema: true)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10, weight: .semibold))
                            Text(tr("全屏沉浸播放"))
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.94))
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .frame(minWidth: 300, maxWidth: 440)
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
            }
            .contentShape(.rect)
            .onTapGesture {
                if isCurrentTrack {
                    player.toggle()
                } else {
                    playVideoInFeed(track)
                }
            }

            // Right Editorial Info, Hashtags, Chapters & Transport
            VStack(alignment: .leading, spacing: 12) {
                if let creator = track.artists?.first {
                    Button {
                        catalog.navigateToArtistOrCreator(creator, ui: model.ui)
                    } label: {
                        HStack(spacing: 7) {
                            DesktopArtworkView(url: creator.avatarURL, side: 22, cornerRadius: 11)
                                .frame(width: 22, height: 22)
                                .clipShape(.circle)

                            Text(creator.displayName.isEmpty ? track.artistDisplayName : creator.displayName)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(tr("查看创作者主页"))
                }

                Text(track.name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let mix = catalog.videoMixByID[track.id] {
                    Button {
                        presentedMixInfo = mix
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(MusicTint.accent)

                            Text("\(mix.localizedMixName) · \(tr("第 \(mix.currentEpisode) 集")) / \(tr("共 \(mix.totalEpisodes) 集"))")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(MusicTint.accent.opacity(0.11), in: .capsule)
                        .overlay {
                            Capsule().strokeBorder(MusicTint.accent.opacity(0.24), lineWidth: 0.6)
                        }
                    }
                    .buttonStyle(.plain)
                }

                if !tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                Button {
                                    catalog.openHashtagTopic(tag, ui: model.ui)
                                } label: {
                                    Text("#\(tag)")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(MusicTint.accent)
                                        .padding(.horizontal, 8.5)
                                        .padding(.vertical, 3.5)
                                        .background(MusicTint.accent.opacity(0.10), in: .capsule)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !chapters.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("视频章节"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(chapters) { chapter in
                                    Button {
                                        if player.current?.uniqueId != track.id {
                                            playVideoInFeed(track)
                                        }
                                        player.seek(to: chapter.startSeconds)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(chapter.formattedTimestamp)
                                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(.secondary)
                                            Text(chapter.title)
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4.5)
                                        .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 6, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                // Action Row
                HStack(spacing: 10) {
                    Button {
                        if isCurrentTrack {
                            player.toggle()
                        } else {
                            playVideoInFeed(track)
                        }
                    } label: {
                        Label(
                            isPlayingThis ? tr("暂停") : tr("立即播放视频"),
                            systemImage: isPlayingThis ? "pause.fill" : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
                    .controlSize(.regular)

                    Button {
                        stepFeedVideo(from: track, delta: -1)
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.bordered)
                    .help(tr("上一条视频"))

                    Button {
                        stepFeedVideo(from: track, delta: 1)
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.bordered)
                    .help(tr("下一条视频"))

                    Button {
                        library.toggleFavorite(track)
                    } label: {
                        Image(systemName: isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isLiked ? MusicTint.accent : .primary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.bordered)
                    .help(tr(isLiked ? "取消收藏视频" : "收藏此视频"))

                    Button {
                        if player.current?.uniqueId != track.id {
                            playVideoInFeed(track)
                        }
                        model.ui.toggleInspector(.comments)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bubble.left")
                                .font(.system(size: 12, weight: .medium))
                            if commentCount > 0 {
                                Text(Self.compactCount(commentCount))
                                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            }
                        }
                        .padding(.horizontal, 4)
                        .frame(height: 28)
                    }
                    .buttonStyle(.bordered)
                    .help(tr("评论"))

                    Button {
                        Task { await catalog.dislike(track, player: player) }
                    } label: {
                        Image(systemName: "hand.thumbsdown")
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.bordered)
                    .help(tr("不感兴趣"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background(Color.primary.opacity(0.03), in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.5)
        }
    }

    // MARK: - Official Douyin Synced Quick-Access Shelf (`modules`)

    private var douyinModulesShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("抖音同步片单"))
                .font(.system(size: 15.5, weight: .bold))

            HStack(spacing: 12) {
                ForEach(effectiveModules) { mod in
                    douyinModuleCard(mod)
                }
            }
        }
    }

    private func douyinModuleCard(_ mod: QipaoListenVideoModule) -> some View {
        let countValue: Int? = {
            if mod.type == "listen_video_recent_play" {
                let localCount = catalog.recentVideoTracks(library: library).count
                return localCount > 0 ? localCount : mod.mediaCount
            }
            if let mc = mod.mediaCount, mc > 0 { return mc }
            if mod.type == "listen_video_my_favourite" {
                let c = catalog.savedVideoTracks(library: library).count
                return c > 0 ? c : nil
            }
            return nil
        }()

        let subtitleText: String = {
            if let countValue, countValue > 0 {
                return tr("\(countValue) 个视频")
            }
            switch mod.type {
            case "listen_video_my_favourite":
                return tr("在抖音和汽水音乐喜欢过的长视频")
            case "listen_video_aweme_collect":
                return tr("在抖音收藏过的长视频")
            default:
                return tr("最近看过的抖音与音乐视频")
            }
        }()

        return Button {
            Task { await openModule(mod) }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 40, height: 40)

                    Image(systemName: Self.moduleSymbol(for: mod.type))
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(mod.type == "listen_video_my_favourite" ? MusicTint.accent : .primary.opacity(0.84))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(mod.localizedTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Module Detail Subview (`我喜欢的` / `我收藏的` / `历史播放`)

    private func moduleCollectionSection(module: QipaoListenVideoModule) -> some View {
        let displayTitle = modulePlaylist?.localizedTitle ?? module.localizedTitle
        let displayDesc: String = {
            if let desc = modulePlaylist?.desc, !desc.isEmpty {
                return tr(desc)
            }
            switch module.type {
            case "listen_video_my_favourite":
                return tr("在抖音和汽水音乐喜欢过的长视频")
            case "listen_video_aweme_collect":
                return tr("在抖音收藏过的长视频")
            default:
                return tr("最近看过的抖音与音乐视频")
            }
        }()

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 12) {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        selectedModule = nil
                    }
                } label: {
                    Label(tr("返回推荐视频"), systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(displayTitle)
                            .font(.system(size: 20, weight: .bold))

                        if let cloudCount = modulePlaylist?.countTracks ?? module.mediaCount, cloudCount > 0 {
                            Text(tr("\(cloudCount) 个视频"))
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(displayDesc)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if !moduleTracks.isEmpty {
                    Button {
                        let first = moduleTracks[0]
                        player.play(first, in: moduleTracks)
                    } label: {
                        Label(tr("连播全部"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
                }
            }

            Divider()

            if isLoadingModule && moduleTracks.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 54)
            } else if moduleTracks.isEmpty {
                ContentUnavailableView(
                    tr("暂无同步视频记录"),
                    systemImage: Self.moduleSymbol(for: module.type),
                    description: Text(tr("在「听抖音」或播放页点亮红心的视频会自动保存在这里"))
                )
                .padding(.vertical, 44)
            } else {
                LazyVGrid(columns: Self.gridColumns, alignment: .leading, spacing: 22) {
                    ForEach(moduleTracks) { video in
                        douyinVideoGridItem(video, in: moduleTracks)
                    }
                }
            }
        }
    }

    // MARK: - Category Filter Bar & Adaptive Video Grid

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryFilterChip(title: tr("精选推荐"), categoryID: nil, symbol: "sparkles")
                categoryFilterChip(title: tr("长视频合集"), categoryID: -1, symbol: "film.stack")
                categoryFilterChip(title: tr("音乐MV"), categoryID: -2, symbol: "music.note.tv")

                ForEach(catalog.listenVideoCategories) { cat in
                    categoryFilterChip(
                        title: cat.localizedName,
                        categoryID: cat.id,
                        symbol: Self.categorySymbol(for: cat.symbol)
                    )
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryFilterChip(title: String, categoryID: Int64?, symbol: String) -> some View {
        let isSelected = (catalog.selectedDouyinCategoryID == categoryID)
        return Button {
            guard catalog.selectedDouyinCategoryID != categoryID else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                focusedTrackID = nil
            }
            Task {
                await catalog.selectDouyinCategory(categoryID, library: library)
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.84))
            .padding(.horizontal, 13)
            .padding(.vertical, 6.5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(MusicTint.accent)
                        .matchedGeometryEffect(id: "douyinCategorySelection", in: categoryNamespace)
                } else {
                    Capsule()
                        .fill(Color.primary.opacity(0.055))
                }
            }
            .overlay {
                if !isSelected {
                    Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var feedGridSection: some View {
        let videos = activeFeedTracks

        if catalog.isLoadingListenDouyin && videos.isEmpty {
            ProgressView(tr("正在同步抖音视频推荐…"))
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
        } else if videos.isEmpty {
            ContentUnavailableView(
                tr("暂无该分类视频内容"),
                systemImage: "play.tv"
            )
            .padding(.vertical, 48)
        } else {
            VStack(alignment: .leading, spacing: 22) {
                LazyVGrid(columns: Self.gridColumns, alignment: .leading, spacing: 22) {
                    ForEach(videos) { video in
                        douyinVideoGridItem(video, in: videos)
                    }
                }

                HStack {
                    Spacer()
                    Button {
                        Task { await catalog.loadMoreListenDouyin(library: library) }
                    } label: {
                        if catalog.isLoadingListenDouyin {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(tr("加载更多视频"))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(catalog.isLoadingListenDouyin)
                    Spacer()
                }
                .padding(.top, 6)
            }
        }
    }

    private func douyinVideoGridItem(_ video: QipaoTrack, in queue: [QipaoTrack]) -> some View {
        let isPlayingNow = (player.current?.uniqueId == video.id)
        let firstTag = video.extractedHashtags.first

        return VStack(alignment: .leading, spacing: 6) {
            DesktopVideoCard(track: video) {
                focusedTrackID = video.id
                player.play(video, in: queue)
            }
            .overlay(alignment: .topLeading) {
                if isPlayingNow {
                    Text(tr("正在播放"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(MusicTint.accent, in: .capsule)
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }

            if let firstTag {
                Button {
                    catalog.openHashtagTopic(firstTag, ui: model.ui)
                } label: {
                    Text("#\(firstTag)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MusicTint.accent.opacity(0.92))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Playback & Navigation Helpers

    private func playVideoInFeed(_ track: QipaoTrack) {
        focusedTrackID = track.id
        let queue = activeFeedTracks.isEmpty ? [track] : activeFeedTracks
        player.play(track, in: queue)
    }

    private func playOrFocus(_ track: QipaoTrack, openCinema: Bool) {
        if player.isPureAudioVideoMode && openCinema {
            player.isPureAudioVideoMode = false
        }
        player.prefersVideoDisplay = true
        if player.current?.uniqueId != track.id {
            playVideoInFeed(track)
        }
        if openCinema {
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = true
            }
        }
    }

    private func stepFeedVideo(from current: QipaoTrack, delta: Int) {
        let list = activeFeedTracks
        guard !list.isEmpty else { return }
        if let idx = list.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = (idx + delta + list.count) % list.count
            let target = list[nextIdx]
            focusedTrackID = target.id
            player.play(target, in: list)
        } else if let first = list.first {
            focusedTrackID = first.id
            player.play(first, in: list)
        }
    }

    private func openModule(_ module: QipaoListenVideoModule) async {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            selectedModule = module
        }
        isLoadingModule = true
        defer { isLoadingModule = false }
        let resolved = await catalog.resolveListenDouyinModule(module, library: library)
        modulePlaylist = resolved.playlist
        moduleTracks = resolved.tracks
    }

    private static func moduleSymbol(for type: String) -> String {
        switch type {
        case "listen_video_my_favourite": return "heart.fill"
        case "listen_video_aweme_collect": return "bookmark.fill"
        case "listen_video_recent_play": return "clock.arrow.circlepath"
        default: return "play.square.stack"
        }
    }

    private static func categorySymbol(for rawSymbol: String) -> String {
        switch rawSymbol.lowercased() {
        case "audiobook": return "headphones"
        case "sociopolitics": return "newspaper"
        case "films_and_television": return "film"
        case "cross_talk": return "theatermasks"
        case "history": return "building.columns"
        default: return "play.rectangle"
        }
    }

    private static func formatDuration(_ secs: Int?) -> String? {
        guard let secs, secs > 0 else { return nil }
        if secs >= 3600 {
            return String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
        }
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    private static func compactCount(_ value: Int) -> String {
        if value >= 10_000 {
            let wan = Double(value) / 10_000.0
            return QipaoL10n.currentLanguage() == .en
                ? String(format: "%.1fK", Double(value) / 1_000.0)
                : String(format: "%.1fw", wan)
        }
        return "\(value)"
    }
}

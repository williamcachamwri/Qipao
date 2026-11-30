import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import QipaoLyrics
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// 听抖音沉浸式剧场与闭屏纯听主视图。
struct DesktopListenDouyinPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    @Namespace private var categoryNamespace
    @Namespace private var modeSwitchNamespace

    @State private var selectedModule: QipaoListenVideoModule?
    @State private var modulePlaylist: QipaoPlaylist?
    @State private var moduleTracks: [QipaoTrack] = []
    @State private var isLoadingModule = false
    @State private var focusedTrackID: String?
    @State private var presentedMixInfo: QipaoDouyinMixInfo?
    /// 视频流上下切换动画方向标记。
    @State private var stepDirection: CGFloat = 1.0
    @State private var optimisticUserFollows: [String: Bool] = [:]
    @State private var refreshSpinCount = 0
    @State private var keyMonitor: Any?
    @State private var isPaneMounted = true
    @State private var activePlayerVideoTrack: QipaoTrack?
    @State private var activePlayerUniqueID: String?
    @State private var isPlayerPlaying = false

    private static let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 224, maximum: 312), spacing: 20)
    ]

    private var player: Player { model.player }

    private var isPaneActive: Bool {
        isPaneMounted
            && appearsActive
            && !model.ui.isMainWindowOccluded
            && !model.ui.isNowPlayingPresented
    }

    private var activeFeedTracks: [QipaoTrack] {
        if selectedModule != nil {
            return moduleTracks
        }
        return catalog.displayedListenDouyinTracks()
    }

    private var stageTrack: QipaoTrack? {
        if let activePlayerVideoTrack {
            return activePlayerVideoTrack
        }
        if let initialQ = player.current as? QipaoTrack, initialQ.isVideoEntity {
            return initialQ
        }
        if let focusedTrackID, let found = activeFeedTracks.first(where: { $0.id == focusedTrackID }) {
            return found
        }
        return activeFeedTracks.first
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
        let currentStage = stageTrack
        let currentID = activePlayerUniqueID ?? player.current?.uniqueId
        let isStagePlaying = (currentStage != nil)
            && (currentID == currentStage?.id)
            && isPlayerPlaying

        ZStack(alignment: .top) {
            // 封面四象限流光网格与氛围背景
            DouyinLivingStageBackdrop(
                track: currentStage,
                isPlaying: isStagePlaying,
                isPaneActive: isPaneActive,
                reduceMotion: reduceMotion
            )
            .allowsHitTesting(false)

            // 主滚动舞台与分类内容区
            douyinScrollContainer
        }
        .navigationTitle(Text(tr("听抖音")))
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) {
            guard let stage = stageTrack else { return .ignored }
            stepFeedVideo(from: stage, delta: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard let stage = stageTrack else { return .ignored }
            stepFeedVideo(from: stage, delta: 1)
            return .handled
        }
        .onAppear {
            isPaneMounted = true
            syncPlayerSnapshot(current: player.current, isPlaying: player.isPlaying)
            installArrowKeyMonitor()
        }
        .onDisappear {
            isPaneMounted = false
            removeArrowKeyMonitor()
        }
        .onReceive(player.$current) { nextCurrent in
            syncPlayerSnapshot(current: nextCurrent, isPlaying: player.isPlaying)
        }
        .onReceive(player.$isPlaying.removeDuplicates()) { playing in
            if isPlayerPlaying != playing {
                isPlayerPlaying = playing
            }
        }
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
                if let creator = stage.artists?.first, creator.isPureUserCreator {
                    let uid = creator.userInfo?.id ?? creator.id
                    if !uid.isEmpty, optimisticUserFollows[uid] == nil {
                        if let info = try? await catalog.accountService.getUserInfo(userID: uid),
                           let followed = info.isFollowing {
                            optimisticUserFollows[uid] = followed
                        }
                    }
                }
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

    private func syncPlayerSnapshot(current: (any Playable)?, isPlaying: Bool) {
        let nextID = current?.uniqueId
        if activePlayerUniqueID != nextID {
            activePlayerUniqueID = nextID
        }
        let nextVideo = (current as? QipaoTrack).flatMap { $0.isVideoEntity ? $0 : nil }
        if activePlayerVideoTrack?.id != nextVideo?.id {
            activePlayerVideoTrack = nextVideo
        }
        if isPlayerPlaying != isPlaying {
            isPlayerPlaying = isPlaying
        }
    }

    @ViewBuilder
    private var douyinScrollContainer: some View {
        let scroll = ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                headerBar

                if let selectedModule {
                    moduleCollectionSection(module: selectedModule)
                } else {
                    if let featured = stageTrack {
                        concentricCinemaStageCard(track: featured)
                    }

                    douyinModulesShelf

                    categoryFilterBar

                    feedGridSection
                }
            }
            .padding(.horizontal, 34)
            .padding(.top, 24)
            .padding(.bottom, 42)
        }

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            scroll.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            scroll
        }
        #else
        scroll
        #endif
    }

    // MARK: - 顶部标题与收听模式控制栏

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(tr("听抖音"))
                        .font(.system(size: 28, weight: .bold))
                        .kerning(-0.5)

                    Text("↑↓")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .surfaceLiquidGlass(in: Capsule(), shadowRadius: 2, shadowY: 1)
                        .help(tr("支持键盘上下方向键无缝切换视频流"))
                }

                Text(tr("闭屏也能听抖音 · 同步抖音喜欢与收藏视频"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            SurfaceGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    DouyinListeningModeSwitch(
                        player: player,
                        namespace: modeSwitchNamespace,
                        reduceMotion: reduceMotion
                    )

                    DouyinPlaybackSpeedMenu(player: player)

                    Button {
                        refreshSpinCount += 1
                        Task {
                            if let mod = selectedModule {
                                await openModule(mod)
                            } else {
                                await catalog.refreshListenDouyin(library: library)
                            }
                        }
                    } label: {
                        HStack(spacing: 5.5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                                .symbolEffect(.rotate, options: .speed(1.3), value: refreshSpinCount)
                            Text(tr(catalog.isLoadingListenDouyin ? "刷新中…" : "换一批"))
                                .font(.system(size: 12.5, weight: .medium))
                        }
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 13, verticalPadding: 6, minHeight: 31))
                    .disabled(catalog.isLoadingListenDouyin)
                }
            }
        }
    }

    // MARK: - 同心圆角液态玻璃剧场舞台卡片

    private func concentricCinemaStageCard(track: QipaoTrack) -> some View {
        let currentID = activePlayerUniqueID ?? player.current?.uniqueId
        let isCurrentTrack = (currentID == track.id)
        let isPlayingThis = isCurrentTrack && isPlayerPlaying
        let isLiked = library.isFavorite(track.uniqueId)
        let chapters = track.resolvedVideoChapters
        let tags = Array(track.extractedHashtags.prefix(5))
        let cachedComments = catalog.commentCountCache[track.id]
        let statComments = track.stats?.countComment
        let commentCount = cachedComments ?? (statComments ?? 0)
        let dir = stepDirection

        return VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 22) {
                // 左侧内嵌视频与黑胶封面舞台视口
                DouyinStageMediaViewport(
                    track: track,
                    isCurrentTrack: isCurrentTrack,
                    isPlayingThis: isPlayingThis,
                    isPaneActive: isPaneActive,
                    isNowPlayingPresented: model.ui.isNowPlayingPresented,
                    isMainWindowOccluded: model.ui.isMainWindowOccluded,
                    player: player,
                    reduceMotion: reduceMotion,
                    onTapViewport: {
                        if isCurrentTrack {
                            player.toggle()
                        } else {
                            playVideoInFeed(track)
                        }
                    },
                    onOpenFullscreen: {
                        playOrFocus(track, openCinema: true)
                    }
                )
                .id("viewport-\(track.id)")
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity
                                .combined(with: .offset(y: dir * 30))
                                .combined(with: .scale(scale: 0.96)),
                            removal: .opacity
                                .combined(with: .offset(y: -dir * 26))
                                .combined(with: .scale(scale: 0.96))
                        )
                )

                // 右侧创作者胶囊、同步字幕、章节与操作栏
                VStack(alignment: .leading, spacing: 11) {
                    creatorIdentityAndSwitcherRow(track: track)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(track.name)
                            .font(.system(size: 20, weight: .bold))
                            .kerning(-0.3)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        DouyinSyncedCaptionLineView(
                            track: track,
                            chapters: chapters,
                            isCurrentTrack: isCurrentTrack,
                            isPlaying: isPlayingThis,
                            isPaneActive: isPaneActive,
                            lyrics: model.lyrics,
                            player: player,
                            reduceMotion: reduceMotion
                        )
                    }
                    .id("meta-\(track.id)")
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .offset(y: dir * 20)),
                                removal: .opacity.combined(with: .offset(y: -dir * 18))
                            )
                    )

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
                                    .lineLimit(1)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(
                            SurfaceGlassPillButtonStyle(
                                tint: MusicTint.accent.opacity(0.14),
                                horizontalPadding: 12,
                                verticalPadding: 5,
                                minHeight: 28
                            )
                        )
                    }

                    if !tags.isEmpty {
                        SurfaceGlassContainer(spacing: 6) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(tags, id: \.self) { tag in
                                        Button {
                                            catalog.openHashtagTopic(tag, ui: model.ui)
                                        } label: {
                                            Text("#\(tag)")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(MusicTint.accent)
                                        }
                                        .buttonStyle(
                                            SurfaceGlassChipButtonStyle(
                                                isSelected: false,
                                                tint: MusicTint.accent,
                                                horizontalPadding: 10,
                                                verticalPadding: 4
                                            )
                                        )
                                    }
                                }
                            }
                        }
                    }

                    if !chapters.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("视频章节"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)

                            SurfaceGlassContainer(spacing: 6) {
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
                                                        .foregroundStyle(MusicTint.accent)
                                                    Text(chapter.title)
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .lineLimit(1)
                                                }
                                            }
                                            .buttonStyle(
                                                SurfaceGlassChipButtonStyle(
                                                    isSelected: false,
                                                    horizontalPadding: 9.5,
                                                    verticalPadding: 4.5
                                                )
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    // 剧场底部液态玻璃操作栏
                    stageActionDock(
                        track: track,
                        isCurrentTrack: isCurrentTrack,
                        isPlayingThis: isPlayingThis,
                        isLiked: isLiked,
                        commentCount: commentCount
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // 底部独立进度拖动条叶子视图
            DouyinGlassProgressScrubber(
                track: track,
                isCurrentTrack: isCurrentTrack,
                clock: player.clock,
                player: player,
                chapters: chapters,
                reduceMotion: reduceMotion
            ) { targetSeconds in
                if player.current?.uniqueId != track.id {
                    playVideoInFeed(track)
                }
                player.seek(to: targetSeconds)
            }
        }
        .padding(18)
        .surfaceLiquidGlass(
            in: RoundedRectangle(cornerRadius: 24, style: .continuous),
            shadowRadius: 24,
            shadowY: 12
        )
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.08), value: track.id)
    }

    // MARK: - 创作者身份胶囊与上下切换控制

    private func creatorIdentityAndSwitcherRow(track: QipaoTrack) -> some View {
        HStack(spacing: 8) {
            if let creator = track.artists?.first {
                let handleName = creator.displayName.isEmpty ? track.artistDisplayName : creator.displayName
                let isFollowed = isCreatorFollowed(creator)

                HStack(spacing: 7) {
                    Button {
                        catalog.navigateToArtistOrCreator(creator, ui: model.ui)
                    } label: {
                        HStack(spacing: 7) {
                            DesktopArtworkView(url: creator.avatarURL, side: 24, cornerRadius: 12)
                                .frame(width: 24, height: 24)
                                .clipShape(.circle)
                                .overlay {
                                    Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                                }

                            Text("@\(handleName)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 14, showsHoverSurface: false))
                    .help(tr("查看创作者主页"))

                    if canFollowCreator(creator) {
                        Button {
                            Task { await toggleCreatorFollow(creator) }
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: isFollowed ? "checkmark" : "plus")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                Text(tr(isFollowed ? "已关注" : "关注"))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .buttonStyle(
                            SurfaceGlassChipButtonStyle(
                                isSelected: !isFollowed,
                                tint: MusicTint.accent,
                                horizontalPadding: 9.5,
                                verticalPadding: 3.5
                            )
                        )
                    }
                }
                .padding(.leading, 5)
                .padding(.trailing, 5)
                .padding(.vertical, 4)
                .surfaceLiquidGlass(in: Capsule(), shadowRadius: 4, shadowY: 2)
            }

            Spacer(minLength: 6)

            // 上下切换视频按钮组
            SurfaceGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        stepFeedVideo(from: track, delta: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 30))
                    .help(tr("上一条视频（↑）"))

                    Button {
                        stepFeedVideo(from: track, delta: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 30))
                    .help(tr("下一条视频（↓）"))
                }
            }
        }
    }

    // MARK: - 舞台液态玻璃操作栏

    private func stageActionDock(
        track: QipaoTrack,
        isCurrentTrack: Bool,
        isPlayingThis: Bool,
        isLiked: Bool,
        commentCount: Int
    ) -> some View {
        SurfaceGlassContainer(spacing: 9) {
            HStack(spacing: 9) {
                // 主胶囊播放与暂停按钮
                Button {
                    if isCurrentTrack {
                        player.toggle()
                    } else {
                        playVideoInFeed(track)
                    }
                } label: {
                    HStack(spacing: 6.5) {
                        Image(systemName: isPlayingThis ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp.byLayer))
                        Text(isPlayingThis ? tr("暂停播放") : tr("立即播放"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 124, height: 36))

                // 红心收藏与光环动效按钮
                DouyinHeartBurstButton(
                    isLiked: isLiked,
                    reduceMotion: reduceMotion
                ) {
                    library.toggleFavorite(track)
                }
                .help(tr(isLiked ? "取消收藏视频" : "喜欢并收藏视频"))

                // 收藏到歌单菜单按钮
                Menu {
                    DesktopPlaylistMenuItems(track: track)
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(.circle)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 36)
                .surfaceLiquidGlass(in: Circle(), interactive: true, shadowRadius: 5, shadowY: 2)
                .help(tr("收藏到歌单"))

                // 视频评论抽屉按钮
                Button {
                    if player.current?.uniqueId != track.id {
                        playVideoInFeed(track)
                    }
                    model.ui.toggleInspector(.comments)
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 12, weight: .semibold))
                        if commentCount > 0 {
                            Text(Self.compactCount(commentCount))
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        }
                    }
                }
                .buttonStyle(
                    SurfaceGlassPillButtonStyle(
                        horizontalPadding: 12,
                        verticalPadding: 6,
                        minHeight: 36
                    )
                )
                .help(tr("查看视频热评"))

                // 全屏沉浸播放页按钮
                Button {
                    playOrFocus(track, openCinema: true)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 36))
                .help(tr("全屏沉浸播放"))

                // 不感兴趣并切换下一条按钮
                Button {
                    stepDirection = 1.0
                    Task { await catalog.dislike(track, player: player) }
                } label: {
                    Image(systemName: "hand.thumbsdown")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 36))
                .help(tr("不感兴趣并切换下一条"))
            }
        }
    }

    // MARK: - 抖音同步片单快捷栏

    private var douyinModulesShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("抖音同步片单"))
                .font(.system(size: 16, weight: .bold))

            SurfaceGlassContainer(spacing: 12) {
                HStack(spacing: 12) {
                    ForEach(effectiveModules) { mod in
                        douyinModuleCard(mod)
                    }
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
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            mod.type == "listen_video_my_favourite"
                                ? MusicTint.accent.opacity(0.15)
                                : Color.primary.opacity(0.06)
                        )
                        .frame(width: 42, height: 42)

                    Image(systemName: Self.moduleSymbol(for: mod.type))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(
                            mod.type == "listen_video_my_favourite"
                                ? MusicTint.accent
                                : Color.primary.opacity(0.86)
                        )
                }

                VStack(alignment: .leading, spacing: 2.5) {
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
                    .foregroundStyle(MusicTint.accent.opacity(0.85))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceLiquidGlass(
                in: RoundedRectangle(cornerRadius: 15, style: .continuous),
                interactive: true,
                shadowRadius: 7,
                shadowY: 3
            )
            .contentShape(.rect)
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 15, showsHoverSurface: false))
    }

    // MARK: - 同步片单详情子视图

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
        let cloudCount: Int = {
            if let plc = modulePlaylist?.countTracks { return plc }
            return module.mediaCount ?? 0
        }()

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 14) {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.06)) {
                        selectedModule = nil
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(MusicTint.accent)
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 34))
                .help(tr("返回推荐视频"))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(displayTitle)
                            .font(.system(size: 21, weight: .bold))

                        if cloudCount > 0 {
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
                    .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 122, height: 36))
                }
            }

            Divider().opacity(0.55)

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

    // MARK: - 分类筛选栏与自适应视频网格

    private var categoryFilterBar: some View {
        SurfaceGlassContainer(spacing: 8) {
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
                .padding(.vertical, 3)
            }
        }
    }

    private func categoryFilterChip(title: String, categoryID: Int64?, symbol: String) -> some View {
        let isSelected = (catalog.selectedDouyinCategoryID == categoryID)
        return Button {
            guard catalog.selectedDouyinCategoryID != categoryID else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.08)) {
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
            .matchedGeometryEffect(
                id: "cat-\(categoryID.map(String.init) ?? "featured")",
                in: categoryNamespace,
                isSource: false
            )
        }
        .buttonStyle(
            SurfaceGlassChipButtonStyle(
                isSelected: isSelected,
                tint: MusicTint.accent,
                horizontalPadding: 13.5,
                verticalPadding: 6.5
            )
        )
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
            VStack(alignment: .leading, spacing: 24) {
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
                        HStack(spacing: 6) {
                            if catalog.isLoadingListenDouyin {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            Text(tr(catalog.isLoadingListenDouyin ? "正在加载…" : "加载更多视频"))
                                .font(.system(size: 13, weight: .medium))
                        }
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 18, verticalPadding: 7, minHeight: 34))
                    .disabled(catalog.isLoadingListenDouyin)
                    Spacer()
                }
                .padding(.top, 6)
            }
        }
    }

    private func douyinVideoGridItem(_ video: QipaoTrack, in queue: [QipaoTrack]) -> some View {
        let currentID = activePlayerUniqueID ?? player.current?.uniqueId
        let isPlayingNow = (currentID == video.id)
        let firstTag = video.extractedHashtags.first

        return VStack(alignment: .leading, spacing: 6) {
            DesktopVideoCard(track: video) {
                stepDirection = 1.0
                focusedTrackID = video.id
                player.play(video, in: queue)
            }
            .overlay(alignment: .topLeading) {
                if isPlayingNow {
                    DouyinLiveSpectrumPill(
                        badgeText: tr("正在播放"),
                        isPlaying: isPlayerPlaying,
                        isPaneActive: isPaneActive,
                        reduceMotion: reduceMotion,
                        accentFill: true
                    )
                    .padding(8)
                    .allowsHitTesting(false)
                }
            }

            if let firstTag {
                Button {
                    catalog.openHashtagTopic(firstTag, ui: model.ui)
                } label: {
                    Text("#\(firstTag)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)
                        .lineLimit(1)
                }
                .buttonStyle(
                    SurfaceGlassChipButtonStyle(
                        isSelected: false,
                        tint: MusicTint.accent,
                        horizontalPadding: 8.5,
                        verticalPadding: 2.5
                    )
                )
            }
        }
    }

    // MARK: - 播放控制、创作者关注与方向键监听辅助方法

    private func canFollowCreator(_ creator: QipaoArtist) -> Bool {
        if creator.isPureUserCreator {
            let uid = creator.userInfo?.id ?? creator.id
            return !uid.isEmpty
        }
        return !creator.id.isEmpty
    }

    private func isCreatorFollowed(_ creator: QipaoArtist) -> Bool {
        if creator.isPureUserCreator {
            let uid = creator.userInfo?.id ?? creator.id
            return optimisticUserFollows[uid] ?? false
        }
        return catalog.isArtistCollected(creator.id)
    }

    private func toggleCreatorFollow(_ creator: QipaoArtist) async {
        if creator.isPureUserCreator {
            let uid = creator.userInfo?.id ?? creator.id
            guard !uid.isEmpty else { return }
            let next = !isCreatorFollowed(creator)
            optimisticUserFollows[uid] = next
            do {
                try await catalog.accountService.setUserFollowed(userID: uid, followed: next)
                catalog.showToast(next ? "已关注「\(creator.displayName)」" : "已取消关注「\(creator.displayName)」")
            } catch {
                optimisticUserFollows[uid] = !next
            }
        } else if !creator.id.isEmpty {
            await catalog.toggleArtistCollected(creator)
        }
    }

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
        stepDirection = delta >= 0 ? 1.0 : -1.0
        if let idx = list.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = (idx + delta + list.count) % list.count
            let target = list[nextIdx]
            withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.08)) {
                focusedTrackID = target.id
            }
            player.play(target, in: list)
        } else if let first = list.first {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.08)) {
                focusedTrackID = first.id
            }
            player.play(first, in: list)
        }
    }

    private func installArrowKeyMonitor() {
        removeArrowKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let cleanMods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard cleanMods.isEmpty else { return event }
            guard event.keyCode == UInt16(kVK_UpArrow) || event.keyCode == UInt16(kVK_DownArrow) else {
                return event
            }
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                return event
            }
            guard !model.ui.isNowPlayingPresented,
                  model.ui.selection == .listenDouyin,
                  model.ui.path.isEmpty,
                  presentedMixInfo == nil,
                  let stage = stageTrack else {
                return event
            }
            let delta = event.keyCode == UInt16(kVK_UpArrow) ? -1 : 1
            stepFeedVideo(from: stage, delta: delta)
            return nil
        }
    }

    private func removeArrowKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func openModule(_ module: QipaoListenVideoModule) async {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.06)) {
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

    fileprivate static func formatDuration(_ secs: Int?) -> String? {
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

// MARK: - 独立顶部收听模式与倍速叶子组件

private struct DouyinListeningModeSwitch: View {
    let player: Player
    let namespace: Namespace.ID
    let reduceMotion: Bool

    @State private var isAudioOnly = false

    var body: some View {
        HStack(spacing: 3) {
            modePillButton(
                title: tr("视频画面"),
                symbol: "play.rectangle.fill",
                isSelected: !isAudioOnly
            ) {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
                    player.isPureAudioVideoMode = false
                    player.prefersVideoDisplay = true
                }
            }

            modePillButton(
                title: tr("闭屏纯听"),
                symbol: "headphones",
                isSelected: isAudioOnly
            ) {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
                    player.isPureAudioVideoMode = true
                    player.prefersVideoDisplay = false
                }
            }
        }
        .padding(3)
        .surfaceLiquidGlass(in: Capsule(), shadowRadius: 5, shadowY: 2)
        .onAppear {
            isAudioOnly = player.isPureAudioVideoMode
        }
        .onReceive(player.$isPureAudioVideoMode.removeDuplicates()) { next in
            if isAudioOnly != next {
                isAudioOnly = next
            }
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
            .foregroundStyle(isSelected ? MusicTint.onAccent : Color.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule()
                        .fill(MusicTint.accent)
                        .matchedGeometryEffect(id: "douyinListenModeBg", in: namespace)
                }
            }
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 14, showsHoverSurface: false))
    }
}

private struct DouyinPlaybackSpeedMenu: View {
    let player: Player
    @State private var currentRate: Float = 1.0

    private var speedLabel: String {
        QipaoPlaybackSpeed(rawValue: currentRate)?.label ?? String(format: "%.2gx", currentRate)
    }

    var body: some View {
        Menu {
            ForEach(QipaoPlaybackSpeed.allCases) { speed in
                Button {
                    player.playbackRate = speed.rawValue
                } label: {
                    HStack {
                        Text(speed.menuTitle)
                        if abs(currentRate - speed.rawValue) < 0.01 {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("\(tr("倍速")) \(speedLabel)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 31)
        .surfaceLiquidGlass(in: Capsule(), interactive: true, shadowRadius: 4, shadowY: 2)
        .onAppear {
            currentRate = player.playbackRate
        }
        .onReceive(player.$playbackRate.removeDuplicates()) { next in
            if abs(currentRate - next) > 0.001 {
                currentRate = next
            }
        }
    }
}

// MARK: - 独立舞台视频与黑胶视口叶子组件

private struct DouyinStageMediaViewport: View {
    let track: QipaoTrack
    let isCurrentTrack: Bool
    let isPlayingThis: Bool
    let isPaneActive: Bool
    let isNowPlayingPresented: Bool
    let isMainWindowOccluded: Bool
    let player: Player
    let reduceMotion: Bool
    let onTapViewport: () -> Void
    let onOpenFullscreen: () -> Void

    @State private var activeVideoPlayer: AVPlayer?
    @State private var prefersVideoDisplay = true
    @State private var isPureAudioVideoMode = false

    /// 确保全进程同一时刻最多挂载一个内联视频图层。
    private var shouldMountInlineVideoLayer: Bool {
        isCurrentTrack
            && activeVideoPlayer != nil
            && prefersVideoDisplay
            && !isPureAudioVideoMode
            && !isNowPlayingPresented
            && !isMainWindowOccluded
    }

    var body: some View {
        ZStack {
            if shouldMountInlineVideoLayer, let avPlayer = activeVideoPlayer {
                DesktopInlineVideoSurface(avPlayer: avPlayer, videoGravity: .resizeAspect)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
            } else if isPureAudioVideoMode {
                DouyinVinylArtworkShowcase(
                    track: track,
                    isPlaying: isPlayingThis,
                    isPaneActive: isPaneActive,
                    reduceMotion: reduceMotion
                )
            } else {
                ZStack {
                    DesktopArtworkView(
                        url: track.coverURL(sidePixels: 720),
                        side: 380,
                        cornerRadius: 0
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .scaleEffect(isPlayingThis && !reduceMotion ? 1.03 : 1.0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.50, bounce: 0.12), value: isPlayingThis)
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.22), .clear, .black.opacity(0.46)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    if !isPlayingThis {
                        ZStack {
                            Circle()
                                .fill(.ultraThinMaterial)
                                .frame(width: 54, height: 54)
                                .overlay {
                                    Circle()
                                        .strokeBorder(.white.opacity(0.38), lineWidth: 0.8)
                                }
                                .shadow(color: .black.opacity(0.34), radius: 14, y: 5)

                            Image(systemName: "play.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                    }
                }
            }

            // 视口左上角实时频谱徽标与右上角全屏入口
            VStack {
                HStack(spacing: 8) {
                    DouyinLiveSpectrumPill(
                        badgeText: track.isLongFormVideo ? tr("长视频") : (track.effectiveMediaType == "mv" ? "MV" : tr("视频")),
                        isPlaying: isPlayingThis,
                        isPaneActive: isPaneActive,
                        reduceMotion: reduceMotion
                    )

                    if isPureAudioVideoMode {
                        HStack(spacing: 4) {
                            Image(systemName: "headphones")
                                .font(.system(size: 10, weight: .semibold))
                            Text(tr("纯听省电"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.94))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(.black.opacity(0.46), in: .capsule)
                        .overlay {
                            Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
                        }
                    }

                    Spacer()

                    Button(action: onOpenFullscreen) {
                        HStack(spacing: 4.5) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10, weight: .bold))
                            Text(tr("全屏沉浸"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(
                        SurfaceGlassPillButtonStyle(
                            tint: Color.black.opacity(0.35),
                            horizontalPadding: 10,
                            verticalPadding: 4.5,
                            minHeight: 26
                        )
                    )
                    .help(tr("打开全屏沉浸播放页"))
                }
                .padding(12)

                Spacer()
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(minWidth: 316, maxWidth: 468)
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.26), radius: 16, y: 7)
        .contentShape(.rect)
        .onTapGesture(perform: onTapViewport)
        .onAppear {
            activeVideoPlayer = player.activeVideoPlayer
            prefersVideoDisplay = player.prefersVideoDisplay
            isPureAudioVideoMode = player.isPureAudioVideoMode
        }
        .onReceive(player.$activeVideoPlayer) { nextPlayer in
            if activeVideoPlayer !== nextPlayer {
                activeVideoPlayer = nextPlayer
            }
        }
        .onReceive(player.$prefersVideoDisplay.removeDuplicates()) { nextPref in
            if prefersVideoDisplay != nextPref {
                prefersVideoDisplay = nextPref
            }
        }
        .onReceive(player.$isPureAudioVideoMode.removeDuplicates()) { nextPure in
            if isPureAudioVideoMode != nextPure {
                isPureAudioVideoMode = nextPure
            }
        }
    }
}

// MARK: - 封面四象限取色内存缓存与紧凑离屏光栅化流光背景

@MainActor
private enum DouyinStagePaletteCache {
    private static let maxEntries = 96
    private static var storage: [String: [Color]] = [:]
    private static var order: [String] = []

    static func colors(for url: URL?) -> [Color]? {
        guard let url else { return nil }
        let key = QipaoImageURLBuilder.canonicalCacheKey(for: url)
        return storage[key]
    }

    static func store(_ colors: [Color], for url: URL) {
        let key = QipaoImageURLBuilder.canonicalCacheKey(for: url)
        if storage[key] == nil {
            order.append(key)
            if order.count > maxEntries {
                let evicted = order.removeFirst()
                storage.removeValue(forKey: evicted)
            }
        }
        storage[key] = colors
    }
}

private struct DouyinLivingStageBackdrop: View {
    let track: QipaoTrack?
    let isPlaying: Bool
    let isPaneActive: Bool
    let reduceMotion: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @State private var extractedColors: [Color] = Self.defaultPalette

    private static let canvasWidth: CGFloat = 240
    private static let canvasHeight: CGFloat = 160
    private static let auraHeight: CGFloat = 105
    private static let auraBlurRadius: CGFloat = 20

    private static let defaultPalette: [Color] = [
        Color(red: 0.90, green: 0.25, blue: 0.30),
        Color(red: 0.34, green: 0.20, blue: 0.62),
        Color(red: 0.14, green: 0.46, blue: 0.68),
        Color(red: 0.72, green: 0.30, blue: 0.52)
    ]

    var body: some View {
        let isDark = colorScheme == .dark
        let key = track?.id ?? "empty"
        let shouldAnimate = isPlaying && isPaneActive && appearsActive && !reduceMotion

        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color(nsColor: .windowBackgroundColor)

                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !shouldAnimate)) { context in
                    let t = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate * 0.38
                    let dx = Float(sin(t) * 0.12)
                    let dy = Float(cos(t * 0.82) * 0.10)
                    let c0 = extractedColors[0]
                    let c1 = extractedColors[1]
                    let c2 = extractedColors[2]
                    let c3 = extractedColors[3]
                    let canvasBase = Color(nsColor: .windowBackgroundColor)

                    MeshGradient(
                        width: 3,
                        height: 3,
                        points: [
                            SIMD2(0.0, 0.0), SIMD2(0.5 + dx * 0.5, 0.0), SIMD2(1.0, 0.0),
                            SIMD2(0.0, 0.45 + dy * 0.4), SIMD2(0.5 - dx, 0.42 + dy), SIMD2(1.0, 0.48 - dy * 0.4),
                            SIMD2(0.0, 1.0), SIMD2(0.5, 1.0), SIMD2(1.0, 1.0)
                        ],
                        colors: [
                            c0.opacity(isDark ? 0.34 : 0.20),
                            c1.opacity(isDark ? 0.30 : 0.18),
                            c2.opacity(isDark ? 0.28 : 0.16),
                            c3.opacity(isDark ? 0.22 : 0.13),
                            c0.opacity(isDark ? 0.24 : 0.14),
                            c1.opacity(isDark ? 0.18 : 0.11),
                            canvasBase.opacity(0.0),
                            canvasBase.opacity(0.0),
                            canvasBase.opacity(0.0)
                        ]
                    )
                }
                .id("mesh-\(key)")
                .transition(.opacity)

                if let coverURL = track?.coverURL(sidePixels: 320) {
                    DesktopArtworkView(url: coverURL, side: 96, cornerRadius: 0, showsSpecularRim: false)
                        .frame(width: Self.canvasWidth, height: Self.auraHeight)
                        .scaleEffect(1.32)
                        .saturation(1.35)
                        .blur(radius: Self.auraBlurRadius)
                        .opacity(isDark ? 0.20 : 0.12)
                        .mask {
                            LinearGradient(
                                colors: [.black, .black.opacity(0.45), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .id("aura-\(key)")
                        .transition(.opacity)
                }
            }
            .frame(width: Self.canvasWidth, height: Self.canvasHeight)
            .clipped()
            .drawingGroup(opaque: true)
            .scaleEffect(
                x: max(geo.size.width, 1) / Self.canvasWidth,
                y: max(geo.size.height, 1) / Self.canvasHeight,
                anchor: .topLeading
            )
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .frame(height: 520)
        .animation(reduceMotion ? nil : .timingCurve(0, 0, 0.3, 1, duration: 0.72), value: key)
        .task(id: track?.id ?? "") {
            guard let url = track?.coverURL(sidePixels: 320) else { return }
            if let cached = DouyinStagePaletteCache.colors(for: url) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) {
                    extractedColors = cached
                }
                return
            }
            if let img = await CoverArtwork.shared.load(url: url, side: 96),
               let sampled = Self.sampleQuadrantColors(from: img) {
                guard !Task.isCancelled else { return }
                DouyinStagePaletteCache.store(sampled, for: url)
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) {
                    extractedColors = sampled
                }
            }
        }
    }

    private static func sampleQuadrantColors(from image: NSImage) -> [Color]? {
        var rect = NSRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: side * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        func averageRegion(xRange: Range<Int>, yRange: Range<Int>) -> Color {
            var rSum = 0.0
            var gSum = 0.0
            var bSum = 0.0
            var count = 0.0
            for y in yRange {
                for x in xRange {
                    let offset = (y * side + x) * 4
                    rSum += Double(pixels[offset]) / 255.0
                    gSum += Double(pixels[offset + 1]) / 255.0
                    bSum += Double(pixels[offset + 2]) / 255.0
                    count += 1.0
                }
            }
            guard count > 0 else { return defaultPalette[0] }
            let r = rSum / count
            let g = gSum / count
            let b = bSum / count
            let mean = (r + g + b) / 3.0
            let boost = 1.32
            let sr = min(max(mean + (r - mean) * boost, 0.12), 0.92)
            let sg = min(max(mean + (g - mean) * boost, 0.12), 0.92)
            let sb = min(max(mean + (b - mean) * boost, 0.12), 0.92)
            return Color(red: sr, green: sg, blue: sb)
        }

        let half = side / 2
        return [
            averageRegion(xRange: 0..<half, yRange: 0..<half),
            averageRegion(xRange: half..<side, yRange: 0..<half),
            averageRegion(xRange: 0..<half, yRange: half..<side),
            averageRegion(xRange: half..<side, yRange: half..<side)
        ]
    }
}

// MARK: - 闭屏纯听黑胶封面展示台

private struct DouyinVinylArtworkShowcase: View {
    let track: QipaoTrack
    let isPlaying: Bool
    let isPaneActive: Bool
    let reduceMotion: Bool

    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let shouldSpin = isPlaying && isPaneActive && appearsActive && !reduceMotion

        GeometryReader { geo in
            let discSide = min(geo.size.height * 0.76, geo.size.width * 0.52)

            ZStack {
                DesktopArtworkView(
                    url: track.coverURL(sidePixels: 480),
                    side: 180,
                    cornerRadius: 0,
                    showsSpecularRim: false
                )
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(1.30)
                .saturation(1.30)
                .blur(radius: 32)
                .overlay(Color.black.opacity(0.46))

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldSpin)) { context in
                    let angle = shouldSpin
                        ? (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 14.0) / 14.0) * 360.0
                        : 0.0

                    ZStack {
                        // 黑胶唱片外盘纹理
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color(white: 0.16),
                                        Color(white: 0.07),
                                        Color(white: 0.13),
                                        Color(white: 0.05)
                                    ],
                                    center: .center,
                                    startRadius: discSide * 0.18,
                                    endRadius: discSide * 0.50
                                )
                            )
                            .frame(width: discSide, height: discSide)
                            .overlay {
                                Circle()
                                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
                            }
                            .overlay {
                                Circle()
                                    .strokeBorder(.white.opacity(0.06), lineWidth: 0.5)
                                    .padding(discSide * 0.09)
                            }
                            .shadow(color: .black.opacity(0.48), radius: 18, y: 8)

                        // 唱片中心封面圆标
                        DesktopArtworkView(
                            url: track.coverURL(sidePixels: 480),
                            side: discSide * 0.56,
                            cornerRadius: discSide * 0.28
                        )
                        .frame(width: discSide * 0.56, height: discSide * 0.56)
                        .clipShape(.circle)
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.7)
                        }

                        // 唱片主轴中心轴心
                        Circle()
                            .fill(Color.black.opacity(0.82))
                            .frame(width: 9, height: 9)
                            .overlay {
                                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.6)
                            }
                    }
                    .rotationEffect(.degrees(angle))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - 实时音频频谱状态胶囊

private struct DouyinLiveSpectrumPill: View {
    let badgeText: String
    let isPlaying: Bool
    let isPaneActive: Bool
    let reduceMotion: Bool
    var accentFill: Bool = false

    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let shouldAnimate = isPlaying && isPaneActive && appearsActive && !reduceMotion

        HStack(spacing: 6) {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !shouldAnimate)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(alignment: .center, spacing: 2) {
                    ForEach(0..<4, id: \.self) { idx in
                        let phase = t * (4.8 + Double(idx) * 0.9) + Double(idx) * 1.15
                        let frac: CGFloat = shouldAnimate
                            ? CGFloat(0.32 + 0.68 * abs(sin(phase)))
                            : (isPlaying ? 0.65 : 0.28)
                        Capsule()
                            .fill(accentFill ? MusicTint.onAccent : Color.white)
                            .frame(width: 2.2, height: max(3, 11 * frac))
                    }
                }
                .frame(height: 11)
            }

            Text(badgeText)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(accentFill ? MusicTint.onAccent : .white.opacity(0.95))
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 4)
        .background(accentFill ? MusicTint.accent : Color.black.opacity(0.50), in: .capsule)
        .overlay {
            Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
        }
    }
}

// MARK: - 同步歌词与视频章节字幕叶子视图

private struct DouyinSyncedCaptionLineView: View {
    let track: QipaoTrack
    let chapters: [QipaoVideoChapter]
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let isPaneActive: Bool
    @ObservedObject var lyrics: Lyrics
    let player: Player
    let reduceMotion: Bool

    @Environment(\.appearsActive) private var appearsActive

    private var hasDynamicLines: Bool {
        lyrics.key == track.uniqueId || !lyrics.lines.isEmpty || !chapters.isEmpty
    }

    var body: some View {
        let shouldTick = isPlaying && isCurrentTrack && isPaneActive && appearsActive && hasDynamicLines

        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !shouldTick)) { context in
            let lineText = resolvedLine(at: context.date)
            if let lineText, !lineText.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(MusicTint.accent)

                    Text(lineText)
                        .id(lineText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 9)),
                                    removal: .opacity.combined(with: .offset(y: -9))
                                )
                        )
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.30, bounce: 0.06), value: lineText)
            }
        }
    }

    private func resolvedLine(at date: Date) -> String? {
        if isCurrentTrack, lyrics.key == track.uniqueId || !lyrics.lines.isEmpty {
            let now = player.smoothPlaybackTime(at: date)
            if let active = lyrics.activeSnapshot(at: now).active?.text.trimmingCharacters(in: .whitespacesAndNewlines),
               !active.isEmpty {
                return active
            }
        }
        if isCurrentTrack, !chapters.isEmpty {
            let elapsed = player.clock.elapsed
            if let activeChapter = chapters.last(where: { elapsed >= $0.startSeconds }) {
                return "\(activeChapter.formattedTimestamp) · \(activeChapter.title)"
            }
        }
        if let firstChapter = chapters.first {
            return "\(firstChapter.formattedTimestamp) · \(firstChapter.title)"
        }
        if let albumSub = track.albumSubtitle, !albumSub.isEmpty {
            return albumSub
        }
        return nil
    }
}

// MARK: - 独立播放进度拖动条叶子视图

private struct DouyinGlassProgressScrubber: View {
    let track: QipaoTrack
    let isCurrentTrack: Bool
    let clock: PlayerProgressClock
    let player: Player
    let chapters: [QipaoVideoChapter]
    let reduceMotion: Bool
    let onSeek: (TimeInterval) -> Void

    @State private var isHovered = false
    @State private var dragFraction: CGFloat?
    @State private var liveDuration: TimeInterval = 0

    private var effectiveDuration: TimeInterval {
        if isCurrentTrack, liveDuration > 0.5 {
            return liveDuration
        }
        return TimeInterval(track.durationSeconds ?? 0)
    }

    var body: some View {
        let total = effectiveDuration
        let currentElapsed = isCurrentTrack ? clock.elapsed : 0
        let liveFraction: CGFloat = total > 0.5
            ? CGFloat(min(max(currentElapsed / total, 0.0), 1.0))
            : 0.0
        let shownFraction = dragFraction ?? liveFraction
        let shownSeconds = Int((Double(shownFraction) * total).rounded())
        let totalSeconds = Int(total.rounded())
        let barHeight: CGFloat = (isHovered || dragFraction != nil) ? 7.0 : 4.5

        HStack(spacing: 10) {
            Text(DesktopListenDouyinPane.formatDuration(shownSeconds) ?? "0:00")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, alignment: .leading)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let fillWidth = max(0, min(width, width * shownFraction))

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.09))
                        .frame(height: barHeight)

                    if fillWidth > 0 {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [MusicTint.accent.opacity(0.88), MusicTint.accent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(barHeight, fillWidth), height: barHeight)
                    }

                    // 章节节点刻度标记
                    if total > 1, !chapters.isEmpty {
                        ForEach(chapters) { ch in
                            let chFrac = CGFloat(min(max(ch.startSeconds / total, 0), 1))
                            if chFrac > 0.01 && chFrac < 0.99 {
                                Circle()
                                    .fill(Color.white.opacity(0.75))
                                    .frame(width: 3.5, height: 3.5)
                                    .offset(x: width * chFrac - 1.75)
                            }
                        }
                    }

                    if isHovered || dragFraction != nil {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 12, height: 12)
                            .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                            .offset(x: min(max(0, fillWidth - 6), max(0, width - 12)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard total > 0.5 else { return }
                            let next = min(max(value.location.x / width, 0), 1)
                            dragFraction = next
                        }
                        .onEnded { value in
                            guard total > 0.5 else {
                                dragFraction = nil
                                return
                            }
                            let finalFrac = min(max(value.location.x / width, 0), 1)
                            dragFraction = nil
                            onSeek(Double(finalFrac) * total)
                        }
                )
            }
            .frame(height: 16)
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.0)) {
                    isHovered = hovering
                }
            }

            Text(DesktopListenDouyinPane.formatDuration(totalSeconds) ?? "--:--")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .onAppear {
            liveDuration = player.duration
        }
        .onReceive(player.$duration.removeDuplicates()) { nextDuration in
            if abs(liveDuration - nextDuration) > 0.05 {
                liveDuration = nextDuration
            }
        }
    }
}

// MARK: - 红心收藏回弹与光环扩散按钮

private struct DouyinHeartBurstButton: View {
    let isLiked: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @State private var burstScale: CGFloat = 0.65
    @State private var burstOpacity: Double = 0.0

    var body: some View {
        Button {
            if !isLiked && !reduceMotion {
                burstScale = 0.68
                burstOpacity = 0.78
                withAnimation(.easeOut(duration: 0.46)) {
                    burstScale = 1.65
                    burstOpacity = 0.0
                }
            }
            action()
        } label: {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isLiked ? MusicTint.accent : Color.primary)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .symbolEffect(.bounce.up.byLayer, options: .speed(1.35), value: isLiked)
        }
        .buttonStyle(
            SurfaceGlassCircleButtonStyle(
                size: 36,
                tint: isLiked ? MusicTint.accent.opacity(0.16) : nil
            )
        )
        .overlay {
            if burstOpacity > 0.01 && !reduceMotion {
                Circle()
                    .strokeBorder(MusicTint.accent.opacity(burstOpacity), lineWidth: 1.8)
                    .frame(width: 36, height: 36)
                    .scaleEffect(burstScale)
                    .allowsHitTesting(false)
            }
        }
    }
}

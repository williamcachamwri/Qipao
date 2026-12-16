import AppKit
import Foundation
import QipaoCore
import SwiftUI

// 同步汽水云端货架、无限个性化漫游电台与双向收藏歌单变更的核心目录控制器
@MainActor
final class QipaoCatalogController: ObservableObject {
    @Published private(set) var feedTracks: [QipaoTrack] = [] {
        didSet { feedTracksVersion &+= 1 }
    }
    @Published private(set) var streamTracks: [QipaoTrack] = []
    @Published private(set) var videoFeedTracks: [QipaoTrack] = []
    @Published var feedContentMode: QipaoFeedContentMode = {
        let raw = UserDefaults.standard.string(forKey: "qipao.feed.contentMode") ?? QipaoFeedContentMode.mix.rawValue
        return QipaoFeedContentMode(rawValue: raw) ?? .mix
    }() {
        didSet {
            guard feedContentMode != oldValue else { return }
            UserDefaults.standard.set(feedContentMode.rawValue, forKey: "qipao.feed.contentMode")
        }
    }
    @Published private(set) var isLoadingStream = false
    @Published private(set) var isLoadingVideoFeed = false
    @Published private(set) var sceneModes: [QipaoSceneModeItem] = QipaoSceneModeItem.builtInTopModes
    @Published private(set) var activeSceneModeID: String?
    @Published private(set) var discoverRadios: [QipaoDiscoverRadio] = []
    @Published private(set) var activeRadioID: String?
    @Published private(set) var squareCategories: [QipaoPlaylistSquareCategory] = []
    @Published private(set) var selectedSquareCategoryID: Int = 0
    @Published private(set) var squarePlaylists: [QipaoPlaylist] = []
    @Published private(set) var isLoadingSquare = false

    @Published private(set) var discoverPlaylists: [QipaoPlaylist] = []
    @Published private(set) var chartSections: [QipaoChartSection] = []
    @Published private(set) var cloudPlaylists: [QipaoPlaylist] = [] {
        didSet {
            cloudPlaylistIDs = Set(cloudPlaylists.map(\.id))
            cloudPlaylistsVersion &+= 1
        }
    }
    @Published private(set) var likedPlaylistID: String?
    @Published private(set) var likedTracks: [QipaoTrack] = [] {
        didSet {
            likedTrackIDs = Set(likedTracks.map(\.id))
            likedTracksVersion &+= 1
        }
    }
    @Published private(set) var cloudRecentTracks: [QipaoTrack] = [] {
        didSet { cloudRecentVersion &+= 1 }
    }
    @Published private(set) var mixedCollections: [QipaoMixedCollectionItem] = [] {
        didSet {
            rebuildCollectionIndexSets()
            mixedCollectionsVersion &+= 1
        }
    }
    @Published private(set) var musicWallTracks: [QipaoTrack] = []
    @Published private(set) var musicWallTags: [String] = []
    @Published private(set) var musicWallListenSeconds: Int?
    @Published private(set) var cloudHistoryListenSeconds: Int = 0
    @Published private(set) var commentCountCache: [String: Int] = [:]
    @Published private(set) var danmakuCommentsCache: [String: [QipaoComment]] = [:]
    @Published private(set) var listenVideoCategories: [QipaoListenVideoCategory] = []
    @Published private(set) var listenVideoModules: [QipaoListenVideoModule] = []
    @Published private(set) var listenDouyinTracks: [QipaoTrack] = []
    @Published private(set) var isLoadingListenDouyin = false
    @Published private(set) var selectedDouyinCategoryID: Int64?
    @Published private(set) var douyinCategoryCache: [Int64: [QipaoTrack]] = [:]
    @Published private(set) var douyinModulePlaylists: [String: QipaoPlaylist] = [:]
    @Published private(set) var selectedListenVideoFilter: Int64?
    @Published private(set) var categoryVideoTracks: [Int64: [QipaoTrack]] = [:]
    @Published private(set) var recommendedHashtags: [QipaoHashtagInfo] = []
    @Published private(set) var myPublishedVideos: [QipaoTrack] = []
    @Published private(set) var aiCreations: [QipaoAICreationItem] = []
    @Published private(set) var aiCreationConfig = QipaoAICreationConfig()
    @Published private(set) var isLoadingAICreations = false
    @Published private(set) var blockedEntityIDs: Set<String> = []
    @Published private(set) var videoMixByID: [String: QipaoDouyinMixInfo] = [:]
    @Published private(set) var freeVIPStatus: QipaoFreeVIPStatus?
    @Published private(set) var vipPrivileges: [QipaoVIPPrivilegeItem] = []
    @Published var modeToastMessage: String?

    @Published private(set) var isReading = false
    @Published private(set) var statusLine: String?
    @Published private(set) var failureLine: String?

    // 用于常数时间查询歌单、专辑与歌手收藏状态的内存索引集合
    private var collectedPlaylistIDs: Set<String> = []
    private var collectedAlbumIDs: Set<String> = []
    private var collectedArtistIDs: Set<String> = []
    private var cloudPlaylistIDs: Set<String> = []
    private var likedTrackIDs: Set<String> = []

    // 单调递增版本号，供列表缓存与侧边栏记忆器常数时间判定失效
    private(set) var feedTracksVersion: UInt64 = 0
    private(set) var likedTracksVersion: UInt64 = 0
    private(set) var cloudRecentVersion: UInt64 = 0
    private(set) var cloudPlaylistsVersion: UInt64 = 0
    private(set) var mixedCollectionsVersion: UInt64 = 0

    let feedService: QipaoFeedService
    let playlistService: QipaoPlaylistService
    let catalogService: QipaoCatalogService
    let searchService: QipaoSearchService
    let commentService: QipaoCommentService
    let accountService: QipaoAccountService
    let aiCreationService: QipaoAICreationService

    private var syncTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var streamRequestCount = 0
    private var sessionPlayedMedia: [(id: String, type: String)] = []
    private var lastCloudReportedTrackID: String?
    private var squareCategoryCache: [Int: [QipaoPlaylist]] = [:]

    init(client: QipaoHTTPClient = .shared) {
        self.feedService = QipaoFeedService(client: client)
        self.playlistService = QipaoPlaylistService(client: client)
        self.catalogService = QipaoCatalogService(client: client)
        self.searchService = QipaoSearchService(client: client)
        self.commentService = QipaoCommentService(client: client)
        self.accountService = QipaoAccountService(client: client)
        self.aiCreationService = QipaoAICreationService(client: client)
    }

    private func rebuildCollectionIndexSets() {
        var pSet = Set<String>()
        var aSet = Set<String>()
        var rSet = Set<String>()
        for item in mixedCollections {
            if let pid = item.playlist?.id, !pid.isEmpty { pSet.insert(pid) }
            if let aid = item.album?.id, !aid.isEmpty { aSet.insert(aid) }
            if let rid = item.artist?.id, !rid.isEmpty { rSet.insert(rid) }
        }
        collectedPlaylistIDs = pSet
        collectedAlbumIDs = aSet
        collectedArtistIDs = rSet
    }

    func noteMediaExposed(_ track: any Playable) {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        sessionPlayedMedia.removeAll { $0.id == track.uniqueId }
        sessionPlayedMedia.append((id: track.uniqueId, type: track.qipaoMediaType))
        if sessionPlayedMedia.count > 80 {
            sessionPlayedMedia.removeFirst(sessionPlayedMedia.count - 80)
        }

        // 实时双向同步云端最近播放记录以便手机端立即可见
        if lastCloudReportedTrackID != track.uniqueId {
            lastCloudReportedTrackID = track.uniqueId
            if let qTrack = track as? QipaoTrack {
                cloudRecentTracks.removeAll { $0.id == qTrack.id }
                cloudRecentTracks.insert(qTrack, at: 0)
            }
            let reportedID = track.uniqueId
            let reportedType = track.qipaoMediaType
            let service = accountService
            Task(priority: .utility) {
                await Self.reportRecentPlayOffMain(service: service, trackID: reportedID, mediaType: reportedType)
            }
        }
    }

    private nonisolated static func reportRecentPlayOffMain(
        service: QipaoAccountService,
        trackID: String,
        mediaType: String
    ) async {
        try? await service.appendRecentlyPlayed(trackID: trackID, mediaType: mediaType)
    }

    func bindFavoriteSync(library: Library) {
        library.onCloudFavoriteChanged = { [weak self] playable, liked in
            let trackID = playable.uniqueId
            guard !trackID.isEmpty, !trackID.hasPrefix("local:"), !trackID.hasPrefix("aicreate_") else { return }
            let mediaType = playable.qipaoMediaType
            let asQipaoTrack: QipaoTrack = {
                if let q = playable as? QipaoTrack { return q }
                return QipaoTrack(
                    id: trackID,
                    name: playable.displayTitle,
                    mediaType: mediaType,
                    durationMs: playable.duration.map { $0 * 1000 },
                    artists: [QipaoArtist(id: "", name: playable.displayPerformer)],
                    directCoverURL: playable.coverUniqueId.map { QipaoURLInfo(urls: [$0]) }
                )
            }()
            Task { @MainActor [weak self] in
                guard let self else { return }
                if liked {
                    self.likedTracks.removeAll { $0.id == trackID }
                    self.likedTracks.insert(asQipaoTrack, at: 0)
                    if let idx = self.cloudPlaylists.firstIndex(where: \.isFavoritePlaylist) {
                        self.cloudPlaylists[idx].countTracks = (self.cloudPlaylists[idx].countTracks ?? 0) + 1
                    }
                } else {
                    self.likedTracks.removeAll { $0.id == trackID }
                    if let idx = self.cloudPlaylists.firstIndex(where: \.isFavoritePlaylist) {
                        self.cloudPlaylists[idx].countTracks = max(0, (self.cloudPlaylists[idx].countTracks ?? 1) - 1)
                    }
                }
                do {
                    try await self.catalogService.setTrackLiked(
                        trackID: trackID,
                        mediaType: mediaType,
                        liked: liked
                    )
                } catch {
                    self.showToast(liked ? "红心同步至云端失败，请稍后重试" : "取消红心同步失败，请稍后重试")
                }
            }
        }
    }

    func syncAll(into library: Library, player: Player? = nil, authorName: String = "汽水 AI 创作") {
        syncTask?.cancel()
        bindFavoriteSync(library: library)

        syncTask = Task { [weak self] in
            guard let self else { return }
            if !isReading { isReading = true }
            if failureLine != nil { failureLine = nil }
            let syncingText = tr("正在同步汽水音乐资料库…")
            if statusLine != syncingText { statusLine = syncingText }
            defer {
                if isReading { isReading = false }
                if statusLine != nil { statusLine = nil }
            }

            async let feedTask = try? feedService.fetchFeedSongTab(
                count: 24,
                isFirstRequest: true,
                feedMode: feedContentMode,
                playedMedia: sessionPlayedMedia,
                totalRequestCount: 1
            )
            async let modesTask = try? feedService.fetchFeedModes()
            async let discoverTask = try? feedService.fetchDiscover(firstRequest: true)
            async let squareTask = try? feedService.fetchPlaylistSquare(categoryID: 0, includeCategories: true)
            async let playlistsTask = try? playlistService.getMyPlaylists(count: 60)
            async let recentTask = try? accountService.getRecentlyPlayed(count: 300)
            async let mixedTask = try? accountService.getMyMixedCollections(count: 200)
            async let musicWallTask = try? accountService.getMusicWall()
            async let videoFeedTask = try? feedService.fetchListenVideoFeed(count: 16, playedMedia: sessionPlayedMedia)

            let (fetchedFeed, fetchedModes, fetchedDiscover, fetchedSquare, fetchedPlaylists, fetchedRecent, fetchedMixed, fetchedWall, fetchedVideos) =
                await (feedTask, modesTask, discoverTask, squareTask, playlistsTask, recentTask, mixedTask, musicWallTask, videoFeedTask)
            guard !Task.isCancelled else { return }

            var stage1TracksToPersist: [QipaoTrack] = []

            if let fetchedVideos, !fetchedVideos.isEmpty {
                if videoFeedTracks != fetchedVideos { videoFeedTracks = fetchedVideos }
                stage1TracksToPersist.append(contentsOf: fetchedVideos)
                prefetchVideoThumbnails(fetchedVideos, includeHero: true)
            }

            if let fetchedModes, !fetchedModes.isEmpty, sceneModes != fetchedModes {
                sceneModes = fetchedModes
            }
            if let fetchedFeed, !fetchedFeed.isEmpty {
                streamRequestCount = 1
                if feedTracks != fetchedFeed { feedTracks = fetchedFeed }
                if streamTracks.isEmpty {
                    streamTracks = fetchedFeed
                }
                stage1TracksToPersist.append(contentsOf: fetchedFeed)
                prefetchVideoThumbnails(fetchedFeed)
                if let player, !player.isPlaying, activeRadioID == nil {
                    player.replaceUpcomingQueue(with: fetchedFeed)
                }
            }
            if let fetchedDiscover {
                if discoverPlaylists != fetchedDiscover.featuredPlaylists {
                    discoverPlaylists = fetchedDiscover.featuredPlaylists
                }
                if chartSections != fetchedDiscover.chartSections {
                    chartSections = fetchedDiscover.chartSections
                }
                if discoverRadios != fetchedDiscover.discoverRadios {
                    discoverRadios = fetchedDiscover.discoverRadios
                }
            }
            if let fetchedSquare {
                if let cats = fetchedSquare.categories, !cats.isEmpty, squareCategories != cats {
                    squareCategories = cats
                }
                if !fetchedSquare.playlists.isEmpty {
                    if squarePlaylists != fetchedSquare.playlists {
                        squarePlaylists = fetchedSquare.playlists
                    }
                    squareCategoryCache[0] = fetchedSquare.playlists
                }
            }
            if let fetchedMixed {
                let nextMixed = fetchedMixed.mixedCollections ?? []
                if mixedCollections != nextMixed { mixedCollections = nextMixed }
            }
            if let fetchedWall {
                if musicWallTracks != fetchedWall.tracks { musicWallTracks = fetchedWall.tracks }
                if musicWallTags != fetchedWall.tags { musicWallTags = fetchedWall.tags }
                if let wallSecs = fetchedWall.listenDurationSeconds, wallSecs > 0, musicWallListenSeconds != wallSecs {
                    musicWallListenSeconds = wallSecs
                }
                if !fetchedWall.tracks.isEmpty {
                    stage1TracksToPersist.append(contentsOf: fetchedWall.tracks)
                }
            }
            if let fetchedPlaylists {
                if cloudPlaylists != fetchedPlaylists { cloudPlaylists = fetchedPlaylists }
                if let favList = fetchedPlaylists.first(where: \.isFavoritePlaylist) ?? fetchedPlaylists.first {
                    if likedPlaylistID != favList.id { likedPlaylistID = favList.id }
                    if let firstPage = try? await playlistService.getPlaylistDetail(playlistID: favList.id, cursor: "0", count: 100) {
                        var allLiked = firstPage.tracks
                        var seen = Set(allLiked.map(\.id))
                        var hasMore = (firstPage.hasMore == true)
                        var cursor = firstPage.nextCursor ?? ""
                        var pageGuard = 0
                        while hasMore, !cursor.isEmpty, pageGuard < 25 {
                            pageGuard += 1
                            guard let nextPage = try? await playlistService.getPlaylistDetail(
                                playlistID: favList.id,
                                cursor: cursor,
                                count: 100
                            ) else { break }
                            for item in nextPage.tracks where seen.insert(item.id).inserted {
                                allLiked.append(item)
                            }
                            let nextCur = nextPage.nextCursor ?? ""
                            hasMore = (nextPage.hasMore == true) && !nextCur.isEmpty && nextCur != cursor
                            cursor = nextCur
                        }
                        let likedChanged = likedTracks.count != allLiked.count
                            || zip(likedTracks, allLiked).contains { $0.id != $1.id || $0.name != $1.name }
                        if likedChanged { likedTracks = allLiked }
                        if let idx = cloudPlaylists.firstIndex(where: { $0.id == favList.id }) {
                            let currentCount = cloudPlaylists[idx].countTracks ?? 0
                            if allLiked.count > currentCount {
                                cloudPlaylists[idx].countTracks = allLiked.count
                            }
                        }
                        library.reconcileCloudFavorites(allLiked)
                    }
                }
            }
            if let recent = fetchedRecent?.tracks, !recent.isEmpty {
                let recentChanged = cloudRecentTracks.count != recent.count
                    || zip(cloudRecentTracks, recent).contains { $0.id != $1.id }
                if recentChanged { cloudRecentTracks = recent }
                stage1TracksToPersist.append(contentsOf: recent)
            }
            if !stage1TracksToPersist.isEmpty {
                library.upsertQipaoTracks(stage1TracksToPersist)
            }

            var uniqueDurations: [String: Int] = [:]
            for track in cloudRecentTracks {
                uniqueDurations[track.id] = track.durationSeconds ?? 210
            }
            for track in likedTracks where uniqueDurations[track.id] == nil {
                uniqueDurations[track.id] = track.durationSeconds ?? 210
            }
            for track in musicWallTracks where uniqueDurations[track.id] == nil {
                uniqueDurations[track.id] = track.durationSeconds ?? 210
            }
            let playlistTrackTotal = cloudPlaylists.reduce(0) { acc, pl in
                acc + max(0, pl.countTracks ?? 0)
            }
            let estimatedFromPlaylists = playlistTrackTotal * 215
            let nextCloudListen = max(uniqueDurations.values.reduce(0, +), estimatedFromPlaylists)
            if cloudHistoryListenSeconds != nextCloudListen {
                cloudHistoryListenSeconds = nextCloudListen
            }

            if feedTracks.isEmpty && discoverPlaylists.isEmpty && cloudPlaylists.isEmpty {
                failureLine = tr("无法加载汽水音乐数据，请检查网络连接")
            }

            // 第二阶段非阻塞并发拉取听抖音分类、推荐话题、创作工坊、黑名单与会员权益
            async let lvModulesTask = try? feedService.fetchListenVideoModules()
            async let listenDouyinTask = try? feedService.fetchListenDouyinFeed(count: 18, playedMedia: sessionPlayedMedia)
            async let hashtagsTask = try? feedService.fetchRecommendedHashtags()
            async let aiConfigTask = try? aiCreationService.getConfig()
            async let aiListTask = try? aiCreationService.listCreations(count: 20, authorName: authorName)
            async let myVideosTask = try? accountService.getMyVideoList(count: 30)
            async let blockTask = try? accountService.getBlockUserList(cursor: "", count: 50)
            async let vipStatusTask = try? accountService.fetchFreeVIPStatus()
            async let vipPrivTask = try? accountService.fetchVIPPrivileges()

            let (lvMod, initialDouyin, recTags, aiCfg, aiList, myVids, blkResp, vipStat, vipPrivs) =
                await (lvModulesTask, listenDouyinTask, hashtagsTask, aiConfigTask, aiListTask, myVideosTask, blockTask, vipStatusTask, vipPrivTask)
            guard !Task.isCancelled else { return }

            if let lvMod {
                if !lvMod.categories.isEmpty, listenVideoCategories != lvMod.categories {
                    listenVideoCategories = lvMod.categories
                }
                if !lvMod.modules.isEmpty, listenVideoModules != lvMod.modules {
                    listenVideoModules = lvMod.modules
                }
            }
            var stage2TracksToPersist: [QipaoTrack] = []
            if let initialDouyin, !initialDouyin.isEmpty, listenDouyinTracks.isEmpty {
                let clean = filterUnblockedTracks(initialDouyin)
                listenDouyinTracks = clean
                stage2TracksToPersist.append(contentsOf: clean)
                prefetchVideoThumbnails(clean, includeHero: true)
            }
            if let recTags, !recTags.isEmpty, recommendedHashtags != recTags {
                recommendedHashtags = recTags
            }
            if let aiCfg, aiCreationConfig != aiCfg {
                aiCreationConfig = aiCfg
            }
            if let aiList, aiCreations != aiList.items {
                aiCreations = aiList.items
            }
            if let myVids, !myVids.tracks.isEmpty {
                if myPublishedVideos != myVids.tracks { myPublishedVideos = myVids.tracks }
                stage2TracksToPersist.append(contentsOf: myVids.tracks)
                prefetchVideoThumbnails(myVids.tracks)
            }
            if !stage2TracksToPersist.isEmpty {
                library.upsertQipaoTracks(stage2TracksToPersist)
            }
            if let blkResp {
                let nextBlocked = Set(blkResp.items.map(\.targetID).filter { !$0.isEmpty })
                if blockedEntityIDs != nextBlocked { blockedEntityIDs = nextBlocked }
                if !blockedEntityIDs.isEmpty {
                    let filteredFeed = filterUnblockedTracks(feedTracks)
                    if feedTracks != filteredFeed { feedTracks = filteredFeed }
                    let filteredStream = filterUnblockedTracks(streamTracks)
                    if streamTracks != filteredStream { streamTracks = filteredStream }
                }
            }
            if let vipStat, freeVIPStatus != vipStat {
                freeVIPStatus = vipStat
            }
            if let vipPrivs, !vipPrivs.isEmpty, vipPrivileges != vipPrivs {
                vipPrivileges = vipPrivs
            }
        }
    }

    // MARK: - 个性化沉浸漫游与无限电台

    func ensureStreamReady(player: Player, library: Library, autoStartIfIdle: Bool = true) async {
        if streamTracks.isEmpty {
            if !feedTracks.isEmpty {
                streamTracks = feedTracks
            } else {
                _ = await loadMoreStreamTracks(library: library)
            }
        }
        guard !streamTracks.isEmpty else { return }

        // 已有曲目在播时绝不打断播放，仅按当前混排模式补齐待播队列
        if let current = player.current {
            if let qCurrent = current as? QipaoTrack,
               !streamTracks.contains(where: { $0.id == qCurrent.id }) {
                streamTracks.insert(qCurrent, at: 0)
            }
            let currentMode = sceneModes.first { $0.id == activeSceneModeID }
            let expectsVideos = (feedContentMode == .mix) && QipaoFeedService.supportsVideoMixing(sceneMode: currentMode)
            if activeRadioID == nil,
               (player.upcomingIndices.count < 3 || (expectsVideos && !player.upcomingContainsVideoMedia)) {
                player.replaceUpcomingQueue(with: streamTracks)
            }
            return
        }

        if autoStartIfIdle, let first = streamTracks.first {
            player.play(first, in: streamTracks)
        }
    }

    func refreshStreamFeed(player: Player, library: Library) async {
        let currentMode = sceneModes.first { $0.id == activeSceneModeID }
        let fetched = await loadMoreStreamTracks(
            library: library,
            player: player,
            resetForMode: .some(currentMode)
        )
        if !fetched.isEmpty {
            showToast("已为你换一批漫游推荐")
        }
    }

    @discardableResult
    func loadMoreStreamTracks(
        library: Library,
        player: Player? = nil,
        resetForMode mode: QipaoSceneModeItem?? = nil
    ) async -> [QipaoTrack] {
        guard !isLoadingStream else { return [] }
        isLoadingStream = true
        defer { if isLoadingStream { isLoadingStream = false } }

        if let explicitMode = mode {
            if activeSceneModeID != explicitMode?.id { activeSceneModeID = explicitMode?.id }
            if activeRadioID != nil { activeRadioID = nil }
        }
        let activeMode = sceneModes.first { $0.id == activeSceneModeID }
        streamRequestCount += 1

        let fetched = (try? await feedService.fetchFeedSongTab(
            count: 18,
            isFirstRequest: streamRequestCount == 1,
            sceneMode: activeMode,
            feedMode: feedContentMode,
            playedMedia: sessionPlayedMedia,
            totalRequestCount: streamRequestCount
        )) ?? []

        guard !fetched.isEmpty else { return [] }
        library.upsertQipaoTracks(fetched)

        if mode != nil {
            streamTracks = fetched
            feedTracks = fetched
            if let player, let first = fetched.first {
                player.play(first, in: fetched)
            }
            return fetched
        }

        let existingIDs = Set(streamTracks.map(\.id))
        let fresh = fetched.filter { !existingIDs.contains($0.id) }
        let appended = fresh.isEmpty ? fetched : fresh
        streamTracks.append(contentsOf: appended)
        if let player {
            player.appendTracksToQueue(appended)
        }
        return appended
    }

    func fetchAutoplayContinuation(
        after seed: any Playable,
        existingQueue: [any Playable],
        library: Library
    ) async -> [any Playable] {
        let existingIDs = Set(existingQueue.map(\.uniqueId))
        let activeMode = sceneModes.first { $0.id == activeSceneModeID }
        let shouldMixVideos = (feedContentMode == .mix)
            && activeRadioID == nil
            && QipaoFeedService.supportsVideoMixing(sceneMode: activeMode)
        let seedID = seed.uniqueId
        let seedMediaType = seed.qipaoMediaType
        let playedSnapshot = sessionPlayedMedia
        let service = feedService

        async let relatedTask = try? service.fetchRelatedTracks(
            seedTrackID: seedID,
            seedMediaType: seedMediaType,
            playedMedia: playedSnapshot,
            sceneName: "autoplay_continuation"
        )
        async let videosTask: [QipaoTrack] = shouldMixVideos
            ? ((try? await service.fetchVideoPlaylistFeed(count: 6, playedMedia: playedSnapshot)) ?? [])
            : []

        let related = await relatedTask ?? []
        let fetchedVideos = await videosTask

        var candidates = related.filter { !existingIDs.contains($0.id) }
        if shouldMixVideos, !candidates.isEmpty, !fetchedVideos.isEmpty {
            let unseenVideos = fetchedVideos
                .filter { !existingIDs.contains($0.id) && ($0.durationMs ?? 0) <= 660_000 }
            candidates = QipaoFeedService.interleaveMixedFeed(
                tracks: candidates,
                videos: Array(unseenVideos.prefix(max(2, candidates.count / 2))),
                stride: 2
            )
        }

        if candidates.isEmpty {
            streamRequestCount += 1
            let fallback = (try? await feedService.fetchFeedSongTab(
                count: 18,
                isFirstRequest: false,
                sceneMode: activeMode,
                feedMode: feedContentMode,
                playedMedia: sessionPlayedMedia,
                totalRequestCount: streamRequestCount
            )) ?? []
            candidates = fallback.filter { !existingIDs.contains($0.id) }
        }

        if !candidates.isEmpty {
            library.upsertQipaoTracks(candidates)
            let streamExisting = Set(streamTracks.map(\.id))
            streamTracks.append(contentsOf: candidates.filter { !streamExisting.contains($0.id) })
        }
        return candidates
    }

    func startRelatedRadio(seedTrack: any Playable, player: Player, library: Library) async {
        guard !seedTrack.uniqueId.hasPrefix("local:") else { return }
        showToast("正在开启《\(seedTrack.displayTitle)》相似歌曲漫游…")
        let related = (try? await feedService.fetchRelatedTracks(
            seedTrackID: seedTrack.uniqueId,
            seedMediaType: seedTrack.qipaoMediaType,
            playedMedia: sessionPlayedMedia,
            sceneName: "track_radio"
        )) ?? []
        let filtered = related.filter { $0.id != seedTrack.uniqueId }
        if !filtered.isEmpty {
            library.upsertQipaoTracks(filtered)
        }
        var queueList: [any Playable] = [seedTrack]
        queueList.append(contentsOf: filtered)
        if let qSeed = seedTrack as? QipaoTrack {
            streamTracks = [qSeed] + filtered
        } else if !filtered.isEmpty {
            streamTracks = filtered
        }
        player.play(seedTrack, in: queueList)
        showToast("已开启《\(seedTrack.displayTitle)》相似歌曲漫游")
    }

    func startArtistRadio(
        artist: QipaoArtist,
        seedTracks: [QipaoTrack] = [],
        player: Player,
        library: Library
    ) async {
        guard !artist.id.isEmpty else { return }
        showToast("正在开启「\(artist.name)」歌手电台…")
        let related = (try? await feedService.fetchRelatedTracks(
            seedTrackID: seedTracks.first?.id,
            seedMediaType: seedTracks.first?.qipaoMediaType ?? "track",
            artistIDs: [artist.id],
            playedMedia: sessionPlayedMedia,
            sceneName: "artist_radio"
        )) ?? []
        var merged: [QipaoTrack] = []
        var seen = Set<String>()
        for item in related + seedTracks where seen.insert(item.id).inserted {
            merged.append(item)
        }
        guard let first = merged.first else {
            showToast("暂无可用电台曲目")
            return
        }
        library.upsertQipaoTracks(merged)
        streamTracks = merged
        player.play(first, in: merged)
        showToast("已开启「\(artist.name)」歌手电台")
    }

    func prefetchCommentCount(for trackID: String, mediaType: String = "track") async {
        guard !trackID.isEmpty,
              !trackID.hasPrefix("local:") else { return }
        if commentCountCache[trackID] != nil, !(danmakuCommentsCache[trackID]?.isEmpty ?? true) {
            return
        }
        let groupType = QipaoCommentService.groupType(forMediaType: mediaType)
        if let resp = try? await commentService.listComments(
            trackID: trackID,
            groupType: groupType,
            cursor: "",
            count: 24,
            sortType: 0
        ) {
            let list = resp.comments ?? []
            let nextCount = resp.count ?? list.count
            if commentCountCache[trackID] != nextCount {
                commentCountCache[trackID] = nextCount
            }
            storeDanmakuComments(list, for: trackID)
        }
    }

    func storeDanmakuComments(_ incoming: [QipaoComment], for trackID: String) {
        guard !trackID.isEmpty, !incoming.isEmpty else { return }
        var seen = Set<String>()
        var valid: [QipaoComment] = []
        for item in incoming {
            let trimmed = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if (!trimmed.isEmpty || !(item.imageList ?? []).isEmpty), seen.insert(item.id).inserted {
                valid.append(item)
            }
            for reply in item.replyComments ?? [] {
                let rTrimmed = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rTrimmed.isEmpty, seen.insert(reply.id).inserted {
                    valid.append(reply)
                }
            }
        }
        guard !valid.isEmpty else { return }
        let avatarURLs = valid.prefix(24).compactMap(\.authorAvatarURL)
        if !avatarURLs.isEmpty {
            CoverArtwork.shared.prefetchURLs(avatarURLs, side: 24)
        }
        let clipped = Array(valid.prefix(28))
        if danmakuCommentsCache[trackID] != clipped {
            danmakuCommentsCache[trackID] = clipped
        }
    }

    func loadDanmakuCommentsIfNeeded(for track: any Playable) async {
        let trackID = track.uniqueId
        guard !trackID.isEmpty, !trackID.hasPrefix("local:") else { return }
        if let existing = danmakuCommentsCache[trackID], existing.count >= 4 {
            return
        }
        let groupType = QipaoCommentService.groupType(forMediaType: track.qipaoMediaType)
        var combined: [QipaoComment] = danmakuCommentsCache[trackID] ?? []
        if let hotResp = try? await commentService.listComments(
            trackID: trackID,
            groupType: groupType,
            cursor: "",
            count: 24,
            sortType: 0
        ) {
            if let total = hotResp.count, commentCountCache[trackID] != total {
                commentCountCache[trackID] = total
            }
            combined.append(contentsOf: hotResp.comments ?? [])
        }
        if combined.count < 6,
           let latestResp = try? await commentService.listComments(
               trackID: trackID,
               groupType: groupType,
               cursor: "",
               count: 24,
               sortType: 1
           ) {
            combined.append(contentsOf: latestResp.comments ?? [])
        }
        storeDanmakuComments(combined, for: trackID)
    }

    func updateCachedCommentCount(for trackID: String, count: Int) {
        guard !trackID.isEmpty else { return }
        let clamped = max(0, count)
        if commentCountCache[trackID] != clamped {
            commentCountCache[trackID] = clamped
        }
    }

    // MARK: - 场景模式、发现电台与歌单广场

    func clearActiveSceneMode(player: Player, library: Library) async {
        guard activeSceneModeID != nil else {
            await refreshDailyRadio(into: library, player: player)
            return
        }
        showToast("已切换回个性推荐漫游")
        _ = await loadMoreStreamTracks(library: library, player: player, resetForMode: .some(nil))
    }

    func playSceneMode(_ mode: QipaoSceneModeItem, player: Player, library: Library) async {
        if activeSceneModeID == mode.id, player.current != nil {
            player.toggle()
            return
        }
        activeSceneModeID = mode.id
        if activeRadioID != nil { activeRadioID = nil }
        showToast(mode.cutoverToast ?? "已为你开启\(mode.title)")

        streamRequestCount += 1
        guard let tracks = try? await feedService.fetchFeedSongTab(
            count: 24,
            isFirstRequest: true,
            sceneMode: mode,
            feedMode: feedContentMode,
            playedMedia: sessionPlayedMedia,
            totalRequestCount: streamRequestCount
        ), let first = tracks.first else { return }
        feedTracks = tracks
        streamTracks = tracks
        library.upsertQipaoTracks(tracks)
        player.play(first, in: tracks)
    }

    func playDiscoverRadio(_ radio: QipaoDiscoverRadio, player: Player, library: Library) async {
        if activeRadioID == radio.id, player.current != nil {
            player.toggle()
            return
        }
        activeRadioID = radio.id
        if activeSceneModeID != nil { activeSceneModeID = nil }
        showToast("已为你开启「\(radio.title)」电台")

        guard let tracks = try? await feedService.fetchRadioTracks(
            radioID: radio.radioID,
            playedMedia: sessionPlayedMedia
        ), let first = tracks.first else { return }
        streamTracks = tracks
        library.upsertQipaoTracks(tracks)
        player.play(first, in: tracks)
    }

    func loadMoreDiscoverRadios() async {
        let excluded = discoverRadios.map(\.id)
        guard let more = try? await feedService.fetchDiscoverMix(excludedRadioIDs: excluded),
              !more.isEmpty else { return }
        var seen = Set(excluded)
        for r in more where seen.insert(r.id).inserted {
            discoverRadios.append(r)
        }
    }

    func selectSquareCategory(_ categoryID: Int) async {
        guard selectedSquareCategoryID != categoryID || squarePlaylists.isEmpty else { return }
        if selectedSquareCategoryID != categoryID { selectedSquareCategoryID = categoryID }

        if let cached = squareCategoryCache[categoryID], !cached.isEmpty {
            if squarePlaylists != cached { squarePlaylists = cached }
            return
        }

        if !isLoadingSquare { isLoadingSquare = true }
        defer { if isLoadingSquare { isLoadingSquare = false } }

        if let resp = try? await feedService.fetchPlaylistSquare(
            categoryID: categoryID,
            includeCategories: squareCategories.isEmpty
        ) {
            if let cats = resp.categories, !cats.isEmpty, squareCategories.isEmpty {
                squareCategories = cats
            }
            if !resp.playlists.isEmpty {
                squarePlaylists = resp.playlists
                squareCategoryCache[categoryID] = resp.playlists
            }
        }
    }

    func setFeedContentMode(
        _ mode: QipaoFeedContentMode,
        player: Player? = nil,
        library: Library
    ) async {
        guard feedContentMode != mode else { return }
        feedContentMode = mode
        showToast(
            mode == .mix
                ? "已开启视频混排推荐 — 漫游将同时推荐音乐视频与单曲"
                : "已切换为纯音乐推荐"
        )
        await refreshDailyRadio(
            into: library,
            player: player,
            prioritizeLeadingVideoWhenMix: mode == .mix
        )
    }

    func refreshDailyRadio(
        into library: Library,
        player: Player? = nil,
        prioritizeLeadingVideoWhenMix: Bool = false
    ) async {
        let activeMode = sceneModes.first { $0.id == activeSceneModeID }
        streamRequestCount += 1
        guard let fresh = try? await feedService.fetchFeedSongTab(
            count: 24,
            isFirstRequest: false,
            sceneMode: activeMode,
            feedMode: feedContentMode,
            playedMedia: sessionPlayedMedia,
            totalRequestCount: streamRequestCount
        ), !fresh.isEmpty else { return }

        let oldTail: [QipaoTrack] = {
            let freshIDs = Set(fresh.map(\.id))
            return feedTracks.filter { item in
                guard !freshIDs.contains(item.id) else { return false }
                if feedContentMode == .track, item.isVideoEntity {
                    return false
                }
                return true
            }
        }()
        feedTracks = Array((fresh + oldTail).prefix(80))
        streamTracks = feedTracks
        library.upsertQipaoTracks(fresh)

        if let player, activeRadioID == nil {
            var upcomingList = fresh
            if prioritizeLeadingVideoWhenMix,
               feedContentMode == .mix,
               player.current != nil,
               player.current?.isVideoMedia != true,
               let firstVideoIdx = upcomingList.firstIndex(where: \.isVideoEntity),
               firstVideoIdx > 0 {
                let video = upcomingList.remove(at: firstVideoIdx)
                upcomingList.insert(video, at: 0)
            }
            player.replaceUpcomingQueue(with: upcomingList)
        }
    }

    func refreshVideoFeed(into library: Library) async {
        guard !isLoadingVideoFeed else { return }
        isLoadingVideoFeed = true
        defer { if isLoadingVideoFeed { isLoadingVideoFeed = false } }
        let fetched = (try? await feedService.fetchListenVideoFeed(
            count: 16,
            playedMedia: sessionPlayedMedia
        )) ?? []
        guard !fetched.isEmpty else { return }
        var seen = Set(fetched.map(\.id))
        var merged = fetched
        for old in videoFeedTracks where seen.insert(old.id).inserted {
            merged.append(old)
        }
        videoFeedTracks = Array(merged.prefix(36))
        library.upsertQipaoTracks(fetched)
        prefetchVideoThumbnails(fetched, includeHero: true)
        showToast("已为你换一批音乐视频推荐")
    }

    private func prefetchVideoThumbnails(_ tracks: [QipaoTrack], includeHero: Bool = false) {
        let videos = tracks.filter(\.isVideoEntity)
        guard !videos.isEmpty else { return }
        if includeHero, let firstURL = videos.first?.coverURL(sidePixels: 720) {
            CoverArtwork.shared.prefetchURLs([firstURL], side: 360)
        }
        let cardURLs = videos.prefix(24).compactMap { $0.coverURL(sidePixels: 480) }
        if !cardURLs.isEmpty {
            CoverArtwork.shared.prefetchURLs(cardURLs, side: 220)
        }
    }

    // MARK: - 云端曲库双向操作与常数时间收藏判定

    // 使用内存哈希集合按常数时间判定歌单收藏状态
    func isPlaylistCollected(_ playlistID: String) -> Bool {
        !playlistID.isEmpty && collectedPlaylistIDs.contains(playlistID)
    }

    // 使用内存哈希集合按常数时间判定专辑收藏状态
    func isAlbumCollected(_ albumID: String) -> Bool {
        !albumID.isEmpty && collectedAlbumIDs.contains(albumID)
    }

    // 使用内存哈希集合按常数时间判定歌手关注状态
    func isArtistCollected(_ artistID: String) -> Bool {
        !artistID.isEmpty && collectedArtistIDs.contains(artistID)
    }

    func toggleArtistCollected(_ artist: QipaoArtist) async {
        let targetCollected = !isArtistCollected(artist.id)
        if targetCollected {
            mixedCollections.insert(QipaoMixedCollectionItem(playlist: nil, album: nil, artist: artist), at: 0)
            showToast("已关注歌手「\(artist.name)」")
        } else {
            mixedCollections.removeAll { $0.artist?.id == artist.id }
            showToast("已取消关注「\(artist.name)」")
        }
        try? await catalogService.setArtistCollected(artistID: artist.id, collected: targetCollected)
    }

    func removeRecentTrack(_ track: any Playable, library: Library) async {
        cloudRecentTracks.removeAll { $0.id == track.uniqueId }
        library.removeRecent(uniqueId: track.uniqueId)
        showToast("已从历史播放移除")
        if !track.uniqueId.hasPrefix("local:") {
            try? await accountService.deleteRecentlyPlayed(items: [(id: track.uniqueId, type: track.qipaoMediaType)])
        }
    }

    func clearAllRecentHistory(library: Library) async {
        let itemsToDelete = cloudRecentTracks.map { (id: $0.id, type: $0.qipaoMediaType) }
        cloudRecentTracks = []
        library.clearAllRecent()
        showToast("已清空历史播放记录")
        if !itemsToDelete.isEmpty {
            try? await accountService.deleteRecentlyPlayed(items: itemsToDelete)
        }
    }

    // MARK: - 汽水分享口令生成与深链解析

    func copyShareLink(itemType: String, itemID: String, title: String, subtitle: String? = nil) async {
        guard !itemID.isEmpty, !itemID.hasPrefix("local:") else {
            showToast("本地音频文件不支持生成云端分享链接")
            return
        }
        let shareResp = try? await catalogService.getShareInfo(itemType: itemType, itemID: itemID)
        let fallbackURL = "https://music.douyin.com/qishui/share/\(itemType)?\(itemType)_id=\(itemID)"
        let fallbackLabel: String = {
            if let subtitle, !subtitle.isEmpty {
                return "《\(title)》- \(subtitle) \(fallbackURL)"
            }
            return "「\(title)」\(fallbackURL)"
        }()
        let finalCopy = shareResp?.formattedCopyText ?? fallbackLabel
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(finalCopy, forType: .string)
        showToast("已复制汽水音乐分享口令到剪贴板")
        await commentService.reportShareCount(itemID: itemID, itemType: itemType)
    }

    func resolveAndOpenShareInput(
        _ rawInput: String,
        ui: DesktopUIState,
        player: Player,
        library: Library,
        listenTogether: ListenTogetherController? = nil
    ) async {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let listenTogether, (trimmed.contains("lt_room=") || trimmed.contains("mate_room_id=")) {
            let joined = await listenTogether.joinRoomIfApplicable(
                from: trimmed,
                player: player,
                library: library,
                catalog: self
            )
            if joined { return }
        }

        let extractedURLString: String = {
            if let range = trimmed.range(of: #"https?://[^\s"<>，。！）)]+"#, options: .regularExpression) {
                return String(trimmed[range])
            }
            if let range = trimmed.range(of: #"(luna|qishui)://[^\s"<>]+"#, options: .regularExpression) {
                return String(trimmed[range])
            }
            return trimmed
        }()

        guard var targetURL = URL(string: extractedURLString) else {
            showToast("未能识别有效的汽水音乐分享链接")
            return
        }

        // 对汽水与抖音短链接执行重定向展开以提取实体参数
        if let host = targetURL.host?.lowercased(),
           (host.contains("qishui.douyin.com") || host.contains("v.douyin.com")),
           targetURL.query?.contains("_id=") != true {
            var req = URLRequest(url: targetURL)
            req.httpMethod = "GET"
            req.timeoutInterval = 5
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let expanded = resp.url {
                targetURL = expanded
            }
        }

        let comps = URLComponents(url: targetURL, resolvingAgainstBaseURL: false)
        let queryMap = Dictionary(
            uniqueKeysWithValues: (comps?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let val = item.value, !val.isEmpty else { return nil }
                return (item.name, val)
            }
        )
        let pathParts = targetURL.pathComponents.filter { $0 != "/" }

        func extractID(queryKey: String, pathMarker: String) -> String? {
            if let q = queryMap[queryKey], !q.isEmpty { return q }
            if let idx = pathParts.firstIndex(of: pathMarker), idx + 1 < pathParts.count {
                let candidate = pathParts[idx + 1]
                if candidate.allSatisfy(\.isNumber) { return candidate }
            }
            if pathParts.contains(pathMarker), let qid = queryMap["id"], !qid.isEmpty {
                return qid
            }
            return nil
        }

        if let trackID = extractID(queryKey: "track_id", pathMarker: "track") {
            showToast("正在解析分享歌曲…")
            if let resolved = try? await QipaoAudioResolverService.shared.resolvePlayback(trackID: trackID),
               let meta = resolved.trackMetadata {
                library.upsertQipaoTracks([meta])
                player.play(meta, in: [meta])
                showToast("正在播放《\(meta.name)》")
                return
            }
        }

        if let playlistID = extractID(queryKey: "playlist_id", pathMarker: "playlist") {
            if let detail = try? await playlistService.getPlaylistDetail(playlistID: playlistID, count: 100),
               let pl = detail.playlist {
                ui.isNowPlayingPresented = false
                ui.navigate(to: .cloudPlaylist(pl))
                showToast("已打开分享歌单「\(pl.title)」")
                return
            }
        }

        if let albumID = extractID(queryKey: "album_id", pathMarker: "album") {
            if let detail = try? await catalogService.getAlbumDetail(albumID: albumID),
               let alb = detail.album {
                ui.isNowPlayingPresented = false
                ui.navigate(to: .album(alb))
                showToast("已打开分享专辑《\(alb.name)》")
                return
            }
        }

        if let artistID = extractID(queryKey: "artist_id", pathMarker: "artist") {
            if let detail = try? await catalogService.getArtistDetail(artistID: artistID),
               let art = detail.artist {
                ui.isNowPlayingPresented = false
                ui.navigate(to: .artist(art))
                showToast("已打开歌手「\(art.name)」")
                return
            }
        }

        if let userID = extractID(queryKey: "user_id", pathMarker: "user") {
            if let detail = try? await accountService.getUserInfo(userID: userID),
               let usr = detail.userInfo {
                ui.isNowPlayingPresented = false
                ui.navigate(to: .user(usr))
                showToast("已打开用户「\(usr.displayName)」主页")
                return
            }
        }

        if let hashtagID = extractID(queryKey: "hashtag_id", pathMarker: "hashtag") {
            ui.isNowPlayingPresented = false
            ui.navigate(to: .hashtag(id: hashtagID, title: "话题精选"))
            return
        }

        showToast("无法解析该分享口令或链接")
    }

    func isOwnedPlaylist(_ playlist: QipaoPlaylist, myUserID: String?) -> Bool {
        if playlist.isFavoritePlaylist { return true }
        if let myUserID, !myUserID.isEmpty, playlist.owner?.id == myUserID { return true }
        return cloudPlaylistIDs.contains(playlist.id) && !isPlaylistCollected(playlist.id)
    }

    func editableCloudPlaylists(myUserID: String?) -> [QipaoPlaylist] {
        cloudPlaylists.filter { pl in
            if pl.isFavoritePlaylist { return true }
            if let myUserID, !myUserID.isEmpty, let ownerID = pl.owner?.id, !ownerID.isEmpty {
                return ownerID == myUserID
            }
            return !isPlaylistCollected(pl.id)
        }
    }

    func togglePlaylistCollected(_ playlist: QipaoPlaylist) async {
        let targetCollected = !isPlaylistCollected(playlist.id)
        if targetCollected {
            mixedCollections.insert(QipaoMixedCollectionItem(playlist: playlist, album: nil), at: 0)
            showToast("已收藏歌单")
        } else {
            mixedCollections.removeAll { $0.playlist?.id == playlist.id }
            showToast("已取消收藏歌单")
        }
        try? await playlistService.setPlaylistCollected(playlistID: playlist.id, collected: targetCollected)
    }

    func toggleAlbumCollected(_ album: QipaoAlbum) async {
        let targetCollected = !isAlbumCollected(album.id)
        if targetCollected {
            mixedCollections.insert(QipaoMixedCollectionItem(playlist: nil, album: album), at: 0)
            showToast("已收藏专辑")
        } else {
            mixedCollections.removeAll { $0.album?.id == album.id }
            showToast("已取消收藏专辑")
        }
        try? await catalogService.setAlbumCollected(albumID: album.id, collected: targetCollected)
    }

    func createCloudPlaylist(named name: String, initialTrack: (any Playable)? = nil, library: Library) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let trackIDs = initialTrack.map { [$0.uniqueId].filter { !$0.hasPrefix("local:") } } ?? []
        if let created = try? await playlistService.createPlaylist(name: trimmed, initialTrackIDs: trackIDs) {
            cloudPlaylists.insert(created, at: 0)
            showToast("已创建云端歌单「\(trimmed)」")
        } else if let local = library.createPlaylist(named: trimmed) {
            if let initialTrack {
                library.add(initialTrack, to: local.id)
            }
            showToast("已创建歌单「\(trimmed)」")
        }
    }

    func updateCloudPlaylist(
        playlistID: String,
        name: String,
        description: String?,
        isPrivate: Bool? = nil,
        coverURI: String? = nil,
        localCoverPreviewURL: URL? = nil
    ) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlistID }) {
            cloudPlaylists[idx].title = trimmed
            cloudPlaylists[idx].desc = description
            if let isPrivate {
                cloudPlaylists[idx].isPrivate = isPrivate
            }
            if let localCoverPreviewURL {
                cloudPlaylists[idx].urlCover = QipaoURLInfo(urls: [localCoverPreviewURL.absoluteString])
            }
        }
        do {
            try await playlistService.updatePlaylist(
                playlistID: playlistID,
                name: trimmed,
                description: description,
                isPrivate: isPrivate,
                coverURI: coverURI
            )
            if let updated = try? await playlistService.getMyPlaylists(count: 60), cloudPlaylists != updated {
                cloudPlaylists = updated
            }
            showToast("歌单资料已更新")
        } catch {
            showToast("更新歌单失败，请稍后重试")
        }
    }

    func toggleCloudPlaylistPrivacy(_ playlist: QipaoPlaylist) async -> Bool {
        let nextPrivate = !(playlist.isPrivate ?? false)
        if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlist.id }) {
            cloudPlaylists[idx].isPrivate = nextPrivate
        }
        do {
            try await playlistService.updatePlaylist(
                playlistID: playlist.id,
                name: playlist.title,
                description: playlist.desc,
                isPrivate: nextPrivate
            )
            if let updated = try? await playlistService.getMyPlaylists(count: 60), cloudPlaylists != updated {
                cloudPlaylists = updated
            }
            showToast(nextPrivate ? "已设为隐私歌单（仅自己可见）" : "已设为公开歌单")
            return nextPrivate
        } catch {
            if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlist.id }) {
                cloudPlaylists[idx].isPrivate = !nextPrivate
            }
            showToast("切换歌单可见性失败，请稍后重试")
            return !nextPrivate
        }
    }

    func appendTracksBatch(_ tracks: [any Playable], toCloudPlaylist playlistID: String) async {
        let remoteTracks = tracks.filter { !$0.uniqueId.hasPrefix("local:") && !$0.uniqueId.hasPrefix("aicreate_") }
        guard !remoteTracks.isEmpty else { return }
        let targetTitle = cloudPlaylists.first(where: { $0.id == playlistID })?.localizedTitle ?? tr("歌单")
        let grouped = Dictionary(grouping: remoteTracks) { QipaoCatalogService.wireMediaType($0.qipaoMediaType) }
        do {
            for (wireType, groupItems) in grouped {
                try await playlistService.appendTracks(
                    playlistID: playlistID,
                    trackIDs: groupItems.map(\.uniqueId),
                    mediaType: wireType
                )
            }
            if let updated = try? await playlistService.getMyPlaylists(count: 60), cloudPlaylists != updated {
                cloudPlaylists = updated
            }
            showToast("已将 \(remoteTracks.count) 首歌曲添加到「\(targetTitle)」")
        } catch {
            showToast("批量添加失败，请稍后重试")
        }
    }

    func setAccountBlocked(id: String, itemType: String = "user", name: String, blocked: Bool) async {
        guard !id.isEmpty else { return }
        if blocked {
            blockedEntityIDs.insert(id)
            feedTracks = filterUnblockedTracks(feedTracks)
            streamTracks = filterUnblockedTracks(streamTracks)
            listenDouyinTracks = filterUnblockedTracks(listenDouyinTracks)
            videoFeedTracks = filterUnblockedTracks(videoFeedTracks)
        } else {
            blockedEntityIDs.remove(id)
        }
        do {
            try await accountService.setBlocked(id: id, itemType: itemType, blocked: blocked)
            showToast(blocked ? "已将「\(name)」加入黑名单" : "已将「\(name)」移出黑名单")
        } catch {
            if blocked {
                blockedEntityIDs.remove(id)
            } else {
                blockedEntityIDs.insert(id)
            }
            showToast("操作失败，请稍后重试")
        }
    }

    // MARK: - 抖音视频合集与剧集选集

    func resolveVideoMixIfNeeded(for track: QipaoTrack) async -> QipaoDouyinMixInfo? {
        guard track.isVideoEntity, !track.id.isEmpty, !track.id.hasPrefix("local:") else { return nil }
        if let cached = videoMixByID[track.id] {
            return cached
        }
        guard let info = await QipaoDouyinMixService.shared.resolveMixInfo(videoID: track.id) else {
            return nil
        }
        videoMixByID[track.id] = info
        return info
    }

    func fetchVideoMixEpisodes(
        mixInfo: QipaoDouyinMixInfo,
        cursor: Int,
        count: Int = 30,
        library: Library
    ) async -> QipaoDouyinMixPage {
        guard let page = try? await QipaoDouyinMixService.shared.fetchEpisodes(
            mixInfo: mixInfo,
            cursor: cursor,
            count: count
        ) else {
            return QipaoDouyinMixPage(episodes: [], nextCursor: cursor, hasMore: false)
        }
        let episodeTracks = page.episodes.map(\.track)
        if !episodeTracks.isEmpty {
            library.upsertQipaoTracks(episodeTracks)
            prefetchVideoThumbnails(episodeTracks)
            for ep in page.episodes {
                videoMixByID[ep.track.id] = QipaoDouyinMixInfo(
                    mixID: mixInfo.mixID,
                    mixName: mixInfo.mixName,
                    desc: mixInfo.desc,
                    coverURL: mixInfo.coverURL,
                    currentEpisode: ep.episodeNumber,
                    totalEpisodes: max(mixInfo.totalEpisodes, ep.totalEpisodes)
                )
            }
        }
        return page
    }

    func isEntityBlocked(_ id: String) -> Bool {
        !id.isEmpty && blockedEntityIDs.contains(id)
    }

    func filterUnblockedTracks(_ tracks: [QipaoTrack]) -> [QipaoTrack] {
        guard !blockedEntityIDs.isEmpty else { return tracks }
        return tracks.filter { track in
            let artistBlocked = (track.artists ?? []).contains { art in
                blockedEntityIDs.contains(art.id) || (art.userInfo.map { blockedEntityIDs.contains($0.id) } ?? false)
            }
            return !artistBlocked
        }
    }

    // MARK: - 音乐视频分类筛选流

    // 按全部、十分钟长视频、短视频或官方分类返回视频流曲目
    func displayedListenVideoTracks() -> [QipaoTrack] {
        switch selectedListenVideoFilter {
        case nil:
            return videoFeedTracks
        case -1:
            let longs = videoFeedTracks.filter(\.isLongFormVideo)
            return longs.isEmpty ? (categoryVideoTracks[-1] ?? []) : longs
        case -2:
            return videoFeedTracks.filter { !$0.isLongFormVideo }
        case let catID?:
            return categoryVideoTracks[catID] ?? []
        }
    }

    func selectListenVideoFilter(_ filterID: Int64?, library: Library) async {
        if selectedListenVideoFilter != filterID { selectedListenVideoFilter = filterID }
        guard let filterID else { return }

        if filterID == -1 {
            if videoFeedTracks.filter(\.isLongFormVideo).count >= 4 { return }
            if !isLoadingVideoFeed { isLoadingVideoFeed = true }
            defer { if isLoadingVideoFeed { isLoadingVideoFeed = false } }
            if let fetched = try? await feedService.fetchListenVideoCategoryFeed(
                categoryID: nil,
                count: 18,
                playedMedia: sessionPlayedMedia
            ) {
                let longs = fetched.filter(\.isLongFormVideo)
                let mergedLongs = longs.isEmpty ? fetched.sorted { ($0.durationMs ?? 0) > ($1.durationMs ?? 0) } : longs
                categoryVideoTracks[-1] = mergedLongs
                var seen = Set(videoFeedTracks.map(\.id))
                for v in mergedLongs where seen.insert(v.id).inserted {
                    videoFeedTracks.append(v)
                }
                library.upsertQipaoTracks(mergedLongs)
            }
            return
        }

        guard filterID > 0 else { return }
        if let cached = categoryVideoTracks[filterID], !cached.isEmpty { return }
        if !isLoadingVideoFeed { isLoadingVideoFeed = true }
        defer { if isLoadingVideoFeed { isLoadingVideoFeed = false } }
        if let fetched = try? await feedService.fetchListenVideoCategoryFeed(
            categoryID: filterID,
            count: 14,
            playedMedia: sessionPlayedMedia
        ), !fetched.isEmpty {
            categoryVideoTracks[filterID] = fetched
            library.upsertQipaoTracks(fetched)
        }
    }

    func refreshActiveListenVideoSection(into library: Library) async {
        if let catID = selectedListenVideoFilter, catID > 0 {
            guard !isLoadingVideoFeed else { return }
            isLoadingVideoFeed = true
            defer { if isLoadingVideoFeed { isLoadingVideoFeed = false } }
            if let fetched = try? await feedService.fetchListenVideoCategoryFeed(
                categoryID: catID,
                count: 14,
                playedMedia: sessionPlayedMedia
            ), !fetched.isEmpty {
                categoryVideoTracks[catID] = fetched
                library.upsertQipaoTracks(fetched)
                prefetchVideoThumbnails(fetched)
                showToast("已为你换一批视频内容")
            }
            return
        }
        await refreshVideoFeed(into: library)
    }

    // MARK: - 听抖音侧栏频道

    func displayedListenDouyinTracks() -> [QipaoTrack] {
        switch selectedDouyinCategoryID {
        case nil:
            return listenDouyinTracks.isEmpty ? videoFeedTracks : listenDouyinTracks
        case -1:
            if let cached = douyinCategoryCache[-1], !cached.isEmpty { return cached }
            return (listenDouyinTracks + videoFeedTracks).filter(\.isLongFormVideo)
        case -2:
            if let cached = douyinCategoryCache[-2], !cached.isEmpty { return cached }
            return (listenDouyinTracks + videoFeedTracks).filter { !$0.isLongFormVideo }
        case let catID?:
            return douyinCategoryCache[catID] ?? []
        }
    }

    func ensureListenDouyinReady(library: Library) async {
        if listenVideoCategories.isEmpty || listenVideoModules.isEmpty {
            if let mod = try? await feedService.fetchListenVideoModules() {
                if !mod.categories.isEmpty, listenVideoCategories != mod.categories {
                    listenVideoCategories = mod.categories
                }
                if !mod.modules.isEmpty, listenVideoModules != mod.modules {
                    listenVideoModules = mod.modules
                }
            }
        }
        guard listenDouyinTracks.isEmpty, !isLoadingListenDouyin else { return }
        isLoadingListenDouyin = true
        defer { if isLoadingListenDouyin { isLoadingListenDouyin = false } }
        if let fetched = try? await feedService.fetchListenDouyinFeed(
            count: 20,
            playedMedia: sessionPlayedMedia
        ), !fetched.isEmpty {
            let clean = filterUnblockedTracks(fetched)
            listenDouyinTracks = clean
            library.upsertQipaoTracks(clean)
            prefetchVideoThumbnails(clean, includeHero: true)
        }
    }

    func selectDouyinCategory(_ categoryID: Int64?, library: Library) async {
        if selectedDouyinCategoryID != categoryID { selectedDouyinCategoryID = categoryID }
        guard let categoryID else {
            if listenDouyinTracks.isEmpty {
                await ensureListenDouyinReady(library: library)
            } else {
                prefetchVideoThumbnails(listenDouyinTracks, includeHero: true)
            }
            return
        }
        if let cached = douyinCategoryCache[categoryID], !cached.isEmpty {
            prefetchVideoThumbnails(cached, includeHero: true)
            return
        }
        guard !isLoadingListenDouyin else { return }
        isLoadingListenDouyin = true
        defer { if isLoadingListenDouyin { isLoadingListenDouyin = false } }

        let fetched: [QipaoTrack]
        if categoryID == -1 {
            let raw = (try? await feedService.fetchListenVideoCategoryFeed(
                categoryID: nil,
                count: 18,
                playedMedia: sessionPlayedMedia
            )) ?? []
            let longs = raw.filter(\.isLongFormVideo)
            fetched = longs.isEmpty ? raw.sorted { ($0.durationMs ?? 0) > ($1.durationMs ?? 0) } : longs
        } else if categoryID == -2 {
            fetched = (try? await feedService.fetchVideoPlaylistFeed(
                count: 16,
                playedMedia: sessionPlayedMedia
            )) ?? []
        } else {
            fetched = (try? await feedService.fetchListenVideoCategoryFeed(
                categoryID: categoryID,
                count: 16,
                playedMedia: sessionPlayedMedia
            )) ?? []
        }

        let clean = filterUnblockedTracks(fetched)
        if !clean.isEmpty {
            douyinCategoryCache[categoryID] = clean
            library.upsertQipaoTracks(clean)
            prefetchVideoThumbnails(clean, includeHero: true)
        }
    }

    func loadMoreListenDouyin(library: Library) async {
        guard !isLoadingListenDouyin else { return }
        isLoadingListenDouyin = true
        defer { if isLoadingListenDouyin { isLoadingListenDouyin = false } }

        let activeCat = selectedDouyinCategoryID
        let currentVisible = displayedListenDouyinTracks()
        var excluded: [(id: String, type: String)] = currentVisible.map {
            (id: $0.id, type: $0.effectiveMediaType)
        }
        var excludedSet = Set(excluded.map(\.id))
        for item in sessionPlayedMedia where excludedSet.insert(item.id).inserted {
            excluded.append(item)
        }

        var fetched: [QipaoTrack] = []
        if let activeCat {
            if activeCat == -1 {
                let raw = (try? await feedService.fetchListenVideoCategoryFeed(
                    categoryID: nil,
                    count: 14,
                    playedMedia: excluded
                )) ?? []
                let longs = raw.filter(\.isLongFormVideo)
                fetched = longs.isEmpty ? raw.sorted { ($0.durationMs ?? 0) > ($1.durationMs ?? 0) } : longs
            } else if activeCat == -2 {
                async let plTask = try? feedService.fetchVideoPlaylistFeed(count: 10, playedMedia: excluded)
                async let dyTask = try? feedService.fetchDouyinVideoTabFeed(count: 10, playedMedia: excluded)
                let (plVids, dyVids) = await (plTask, dyTask)
                fetched = ((plVids ?? []) + (dyVids ?? [])).filter { !$0.isLongFormVideo }
            } else {
                fetched = (try? await feedService.fetchListenVideoCategoryFeed(
                    categoryID: activeCat,
                    count: 12,
                    playedMedia: excluded
                )) ?? []
            }
        } else {
            fetched = (try? await feedService.fetchListenDouyinFeed(
                count: 16,
                playedMedia: excluded
            )) ?? []
        }

        let clean = filterUnblockedTracks(fetched)
        var baseList = currentVisible
        var seen = Set(baseList.map(\.id))
        var appendedCount = 0
        for v in clean where !v.id.isEmpty && seen.insert(v.id).inserted {
            baseList.append(v)
            appendedCount += 1
        }

        guard appendedCount > 0 else {
            showToast("已加载该分类当前全部推荐视频")
            return
        }

        library.upsertQipaoTracks(clean)
        prefetchVideoThumbnails(clean)
        if let activeCat {
            douyinCategoryCache[activeCat] = baseList
        } else {
            listenDouyinTracks = baseList
        }
    }

    func refreshListenDouyin(library: Library) async {
        guard !isLoadingListenDouyin else { return }
        isLoadingListenDouyin = true
        defer { if isLoadingListenDouyin { isLoadingListenDouyin = false } }

        let activeCat = selectedDouyinCategoryID
        let currentList = displayedListenDouyinTracks()
        var requestHistory = sessionPlayedMedia
        let histIDs = Set(requestHistory.map(\.id))
        for item in currentList.prefix(24) where !histIDs.contains(item.id) {
            requestHistory.append((id: item.id, type: item.effectiveMediaType))
        }

        let fetched: [QipaoTrack]
        if let activeCat {
            if activeCat == -1 {
                fetched = (try? await feedService.fetchListenVideoCategoryFeed(
                    categoryID: nil,
                    count: 18,
                    playedMedia: requestHistory
                )) ?? []
            } else if activeCat == -2 {
                fetched = (try? await feedService.fetchVideoPlaylistFeed(
                    count: 16,
                    playedMedia: requestHistory
                )) ?? []
            } else {
                fetched = (try? await feedService.fetchListenVideoCategoryFeed(
                    categoryID: activeCat,
                    count: 16,
                    playedMedia: requestHistory
                )) ?? []
            }
        } else {
            fetched = (try? await feedService.fetchListenDouyinFeed(
                count: 20,
                playedMedia: requestHistory
            )) ?? []
        }

        let clean = filterUnblockedTracks(fetched)
        guard !clean.isEmpty else { return }
        library.upsertQipaoTracks(clean)
        prefetchVideoThumbnails(clean, includeHero: true)
        if let activeCat {
            douyinCategoryCache[activeCat] = clean
        } else {
            listenDouyinTracks = clean
        }
        showToast("已为你换一批抖音视频")
    }

    func recentVideoTracks(library: Library) -> [QipaoTrack] {
        var seen = Set<String>()
        var out: [QipaoTrack] = []
        for t in cloudRecentTracks where t.isVideoEntity && seen.insert(t.id).inserted {
            out.append(t)
        }
        for st in library.recentlyPlayed where st.isVideoMedia && seen.insert(st.uniqueId).inserted {
            out.append(
                QipaoTrack(
                    id: st.uniqueId,
                    name: st.displayTitle,
                    mediaType: st.qipaoMediaType,
                    durationMs: st.duration.map { $0 * 1000 },
                    artists: [QipaoArtist(id: "", name: st.displayPerformer)],
                    directCoverURL: st.coverUniqueId.map { QipaoURLInfo(urls: [$0]) }
                )
            )
        }
        return out
    }

    func resolveListenDouyinModule(
        _ module: QipaoListenVideoModule,
        library: Library
    ) async -> (playlist: QipaoPlaylist?, tracks: [QipaoTrack]) {
        var fetchedPlaylist: QipaoPlaylist?
        var remoteTracks: [QipaoTrack] = []
        if let pid = module.playlistID, !pid.isEmpty {
            if let detail = try? await playlistService.getPlaylistDetail(playlistID: pid, count: 60) {
                fetchedPlaylist = detail.playlist
                if let pl = detail.playlist {
                    douyinModulePlaylists[pid] = pl
                }
                remoteTracks = detail.tracks
            }
        }

        var seen = Set<String>()
        var combined: [QipaoTrack] = []
        for t in remoteTracks where !t.id.isEmpty && seen.insert(t.id).inserted {
            combined.append(t)
        }

        if module.type == "listen_video_recent_play" {
            for t in recentVideoTracks(library: library) where seen.insert(t.id).inserted {
                combined.append(t)
            }
        } else if module.type == "listen_video_my_favourite" {
            for t in savedVideoTracks(library: library) where seen.insert(t.id).inserted {
                combined.append(t)
            }
        } else if module.type == "listen_video_aweme_collect" {
            for t in myPublishedVideos where seen.insert(t.id).inserted {
                combined.append(t)
            }
            for t in savedVideoTracks(library: library) where seen.insert(t.id).inserted {
                combined.append(t)
            }
        }

        if !combined.isEmpty {
            library.upsertQipaoTracks(combined)
            prefetchVideoThumbnails(combined)
        }
        return (fetchedPlaylist, combined)
    }

    // MARK: - 汽水云端智能歌曲创作工坊

    func refreshAICreations(authorName: String = "汽水 AI 创作") async {
        guard !isLoadingAICreations else { return }
        isLoadingAICreations = true
        defer { if isLoadingAICreations { isLoadingAICreations = false } }
        if let list = try? await aiCreationService.listCreations(cursor: "0", count: 30, authorName: authorName),
           aiCreations != list.items {
            aiCreations = list.items
        }
    }

    func prependOrUpdateAICreation(_ item: QipaoAICreationItem) {
        if let idx = aiCreations.firstIndex(where: { $0.creationID == item.creationID }) {
            if aiCreations[idx] != item { aiCreations[idx] = item }
        } else {
            aiCreations.insert(item, at: 0)
        }
    }

    func pollGeneratingAICreations(authorName: String = "汽水 AI 创作") async {
        let pendingIDs = aiCreations.filter(\.isGenerating).map(\.creationID).filter { !$0.isEmpty }
        guard !pendingIDs.isEmpty else { return }
        if let updated = try? await aiCreationService.fetchProgress(creationIDs: pendingIDs, authorName: authorName),
           !updated.isEmpty {
            let byID = Dictionary(uniqueKeysWithValues: updated.map { ($0.creationID, $0) })
            let nextList = aiCreations.map { byID[$0.creationID] ?? $0 }
            if aiCreations != nextList { aiCreations = nextList }
        } else {
            await refreshAICreations(authorName: authorName)
        }
    }

    func renameAICreation(creationID: String, newTitle: String, authorName: String = "汽水 AI 创作") async {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !creationID.isEmpty, !trimmed.isEmpty else { return }
        if let idx = aiCreations.firstIndex(where: { $0.creationID == creationID }) {
            aiCreations[idx].displayTitle = trimmed
            aiCreations[idx].audioCreation?.title = trimmed
        }
        try? await aiCreationService.renameCreation(creationID: creationID, title: trimmed)
        aiCreationService.registerStreams(for: aiCreations, authorName: authorName)
        showToast("已更新 AI 作品名称")
    }

    func publishAICreation(creationID: String, authorName: String = "汽水 AI 创作") async {
        guard !creationID.isEmpty else { return }
        do {
            try await aiCreationService.publishCreation(creationID: creationID)
            showToast("已提交发布至汽水音乐个人主页")
            await refreshAICreations(authorName: authorName)
        } catch {
            showToast("发布提交失败，请稍后重试")
        }
    }

    func deleteAICreation(creationID: String) async {
        guard !creationID.isEmpty else { return }
        do {
            try await aiCreationService.deleteCreations(creationIDs: [creationID])
            aiCreations.removeAll { $0.creationID == creationID }
            showToast("已删除该 AI 作品")
        } catch {
            showToast("删除失败，请稍后重试")
        }
    }

    // MARK: - 视频收藏、创作者路由与话题导航

    func savedVideoTracks(library: Library) -> [QipaoTrack] {
        var seen = Set<String>()
        var result: [QipaoTrack] = []
        for t in likedTracks where t.isVideoEntity && seen.insert(t.id).inserted {
            result.append(t)
        }
        for fav in library.favorites where fav.track.isVideoMedia && seen.insert(fav.track.uniqueId).inserted {
            guard likedTracks.isEmpty || fav.track.uniqueId.hasPrefix("local:") else { continue }
            let st = fav.track
            result.append(QipaoTrack(
                id: st.uniqueId,
                name: st.displayTitle,
                mediaType: st.qipaoMediaType,
                durationMs: st.duration.map { $0 * 1000 },
                artists: [QipaoArtist(id: "", name: st.displayPerformer)],
                directCoverURL: st.coverUniqueId.map { QipaoURLInfo(urls: [$0]) }
            ))
        }
        return result
    }

    // 聚合信息流、历史记录与收藏夹中由指定创作者发布的全部视频
    func discoveredVideos(forUserID userID: String, nickname: String) -> [QipaoTrack] {
        let pools = videoFeedTracks + feedTracks + streamTracks + likedTracks + cloudRecentTracks + myPublishedVideos
        var seen = Set<String>()
        var matched: [QipaoTrack] = []
        for item in pools where item.isVideoEntity && seen.insert(item.id).inserted {
            let matchesUser = (item.artists ?? []).contains { art in
                (!userID.isEmpty && (art.userInfo?.id == userID || art.id == userID))
                    || (!nickname.isEmpty && art.name == nickname)
            }
            if matchesUser {
                matched.append(item)
            }
        }
        return matched
    }

    func navigateToArtistOrCreator(_ artist: QipaoArtist, ui: DesktopUIState) {
        withAnimation(DesktopPlayerMotion.nowPlayingPresentation) {
            ui.isNowPlayingPresented = false
        }
        if artist.isPureUserCreator {
            ui.navigate(to: .user(artist.asUserProfile()))
        } else if !artist.id.isEmpty {
            ui.navigate(to: .artist(artist))
        }
    }

    func openHashtagTopic(_ rawTag: String, knownID: String? = nil, ui: DesktopUIState) {
        let clean = rawTag
            .trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
        guard !clean.isEmpty else { return }
        let matchedID = knownID ?? recommendedHashtags.first(where: {
            $0.text.localizedCaseInsensitiveContains(clean) || clean.localizedCaseInsensitiveContains($0.text)
        })?.id
        withAnimation(DesktopPlayerMotion.nowPlayingPresentation) {
            ui.isNowPlayingPresented = false
        }
        ui.navigate(to: .hashtag(id: matchedID, title: clean))
    }

    func ensureRecommendedHashtagsLoaded() async {
        guard recommendedHashtags.isEmpty else { return }
        if let recs = try? await feedService.fetchRecommendedHashtags(), !recs.isEmpty {
            recommendedHashtags = recs
        }
    }

    // MARK: - 云端歌单拖拽与智能排序

    func reorderCloudPlaylistTracks(playlistID: String, orderedTracks: [QipaoTrack]) async {
        guard !playlistID.isEmpty, orderedTracks.count >= 2 else { return }
        let payload = orderedTracks.map { (id: $0.id, mediaType: $0.effectiveMediaType) }
        do {
            let updatedPL = try await playlistService.sortTracks(playlistID: playlistID, items: payload)
            if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlistID }) {
                if let updatedPL {
                    cloudPlaylists[idx] = updatedPL
                } else if let firstCover = orderedTracks.first?.directCoverURL ?? orderedTracks.first?.album?.urlCover {
                    cloudPlaylists[idx].urlCover = firstCover
                }
            }
            showToast("歌单顺序已同步至汽水音乐云端")
        } catch {
            showToast("保存歌单排序失败，请稍后重试")
        }
    }

    // MARK: - 会员权益与每日免费畅听领取

    func refreshVIPBenefits() async {
        async let statusTask = try? accountService.fetchFreeVIPStatus()
        async let privTask = try? accountService.fetchVIPPrivileges()
        let (st, privs) = await (statusTask, privTask)
        if let st, freeVIPStatus != st { freeVIPStatus = st }
        if let privs, !vipPrivsEqual(vipPrivileges, privs), !privs.isEmpty { vipPrivileges = privs }
    }

    private func vipPrivsEqual(_ lhs: [QipaoVIPPrivilegeItem], _ rhs: [QipaoVIPPrivilegeItem]) -> Bool {
        lhs == rhs
    }

    func claimFreeDailyVIP(session: QipaoSession) async {
        do {
            let outcome = try await accountService.claimFreeDailyVIP()
            if let updated = outcome.updatedStatus, freeVIPStatus != updated {
                freeVIPStatus = updated
            }
            showToast(outcome.message)
            if outcome.succeeded {
                await session.verifySessionAndLoadProfile()
            }
        } catch {
            showToast("领取失败，请稍后重试")
        }
    }

    func deleteCloudPlaylist(playlistID: String) async {
        cloudPlaylists.removeAll { $0.id == playlistID }
        try? await playlistService.deletePlaylists(playlistIDs: [playlistID])
        showToast("已删除歌单")
    }

    func addTrack(_ track: any Playable, toCloudPlaylist playlistID: String) async {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        let targetTitle = cloudPlaylists.first(where: { $0.id == playlistID })?.localizedTitle ?? tr("歌单")
        do {
            try await playlistService.appendTracks(
                playlistID: playlistID,
                trackIDs: [track.uniqueId],
                mediaType: track.qipaoMediaType
            )
            if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlistID }) {
                cloudPlaylists[idx].countTracks = (cloudPlaylists[idx].countTracks ?? 0) + 1
            }
            if playlistID == likedPlaylistID, let qTrack = track as? QipaoTrack,
               !likedTrackIDs.contains(qTrack.id) {
                likedTracks.insert(qTrack, at: 0)
            }
            if let updated = try? await playlistService.getMyPlaylists(count: 60), cloudPlaylists != updated {
                cloudPlaylists = updated
            }
            showToast("已添加到「\(targetTitle)」")
        } catch {
            showToast("添加失败，请稍后重试")
        }
    }

    func removeTrack(_ track: any Playable, fromCloudPlaylist playlistID: String) async {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        let targetTitle = cloudPlaylists.first(where: { $0.id == playlistID })?.localizedTitle ?? tr("歌单")
        do {
            try await playlistService.removeTracks(
                playlistID: playlistID,
                trackIDs: [track.uniqueId],
                mediaType: track.qipaoMediaType
            )
            if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlistID }) {
                cloudPlaylists[idx].countTracks = max(0, (cloudPlaylists[idx].countTracks ?? 1) - 1)
            }
            if playlistID == likedPlaylistID {
                likedTracks.removeAll { $0.id == track.uniqueId }
            }
            showToast("已从「\(targetTitle)」移除")
        } catch {
            showToast("移除失败，请稍后重试")
        }
    }

    func dislike(_ track: any Playable, player: Player) async {
        let authorIDs = (track as? QipaoTrack)?.artists?.map(\.id).filter { !$0.isEmpty } ?? []
        feedTracks.removeAll { $0.id == track.uniqueId }
        streamTracks.removeAll { $0.id == track.uniqueId }
        listenDouyinTracks.removeAll { $0.id == track.uniqueId }
        videoFeedTracks.removeAll { $0.id == track.uniqueId }
        for key in Array(douyinCategoryCache.keys) {
            douyinCategoryCache[key]?.removeAll { $0.id == track.uniqueId }
        }
        if player.current?.uniqueId == track.uniqueId {
            player.next()
        }
        showToast("已标记为不喜欢，将减少此类推荐")
        try? await catalogService.dislikeMedia(
            itemID: track.uniqueId,
            mediaType: track.qipaoMediaType,
            authorIDs: authorIDs
        )
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        let localizedMessage = tr(message)
        withAnimation(.smooth(duration: 0.20)) {
            modeToastMessage = localizedMessage
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.22)) {
                self?.modeToastMessage = nil
            }
        }
    }

    func reset() {
        syncTask?.cancel()
        syncTask = nil
        toastDismissTask?.cancel()
        toastDismissTask = nil
        feedTracks = []
        streamTracks = []
        videoFeedTracks = []
        isLoadingStream = false
        isLoadingVideoFeed = false
        streamRequestCount = 0
        sessionPlayedMedia = []
        sceneModes = QipaoSceneModeItem.builtInTopModes
        activeSceneModeID = nil
        discoverRadios = []
        activeRadioID = nil
        squareCategories = []
        selectedSquareCategoryID = 0
        squarePlaylists = []
        squareCategoryCache = [:]
        discoverPlaylists = []
        chartSections = []
        cloudPlaylists = []
        musicWallTracks = []
        musicWallTags = []
        musicWallListenSeconds = nil
        lastCloudReportedTrackID = nil
        likedPlaylistID = nil
        likedTracks = []
        cloudRecentTracks = []
        mixedCollections = []
        cloudHistoryListenSeconds = 0
        commentCountCache = [:]
        danmakuCommentsCache = [:]
        listenVideoCategories = []
        listenVideoModules = []
        listenDouyinTracks = []
        isLoadingListenDouyin = false
        selectedDouyinCategoryID = nil
        douyinCategoryCache = [:]
        douyinModulePlaylists = [:]
        selectedListenVideoFilter = nil
        categoryVideoTracks = [:]
        recommendedHashtags = []
        myPublishedVideos = []
        aiCreations = []
        isLoadingAICreations = false
        blockedEntityIDs = []
        freeVIPStatus = nil
        vipPrivileges = []
        modeToastMessage = nil
        isReading = false
        statusLine = nil
        failureLine = nil
    }
}

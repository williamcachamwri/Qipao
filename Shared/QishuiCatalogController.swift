import AppKit
import Foundation
import QishuiCore
import SwiftUI

/// Synchronizes Qishui Music cloud shelves (`Discover`, `StreamFeed`, `SceneModes`, `DiscoverRadios`, `PlaylistSquare`, `MyPlaylists`, `Liked`, `Recent`, `Charts`),
/// endless personalized radio (`FeedSongTab` + `GetRelatedMedia`), and 2-way cloud mutations (`Collect`, `AppendMedia`, `DeleteMedia`, `Dislike`, `UpdatePlaylist`, `DeletePlaylist`).
@MainActor
final class QishuiCatalogController: ObservableObject {
    @Published private(set) var feedTracks: [QishuiTrack] = []
    @Published private(set) var streamTracks: [QishuiTrack] = []
    @Published private(set) var videoFeedTracks: [QishuiTrack] = []
    @Published private(set) var isLoadingStream = false
    @Published private(set) var isLoadingVideoFeed = false
    @Published private(set) var sceneModes: [QishuiSceneModeItem] = QishuiSceneModeItem.builtInTopModes
    @Published private(set) var activeSceneModeID: String?
    @Published private(set) var discoverRadios: [QishuiDiscoverRadio] = []
    @Published private(set) var activeRadioID: String?
    @Published private(set) var squareCategories: [QishuiPlaylistSquareCategory] = []
    @Published private(set) var selectedSquareCategoryID: Int = 0
    @Published private(set) var squarePlaylists: [QishuiPlaylist] = []
    @Published private(set) var isLoadingSquare = false

    @Published private(set) var discoverPlaylists: [QishuiPlaylist] = []
    @Published private(set) var chartSections: [QishuiChartSection] = []
    @Published private(set) var cloudPlaylists: [QishuiPlaylist] = []
    @Published private(set) var likedPlaylistID: String?
    @Published private(set) var likedTracks: [QishuiTrack] = []
    @Published private(set) var cloudRecentTracks: [QishuiTrack] = []
    @Published private(set) var mixedCollections: [QishuiMixedCollectionItem] = []
    @Published private(set) var musicWallTracks: [QishuiTrack] = []
    @Published private(set) var musicWallTags: [String] = []
    @Published private(set) var musicWallListenSeconds: Int?
    @Published private(set) var cloudHistoryListenSeconds: Int = 0
    @Published private(set) var commentCountCache: [String: Int] = [:]
    @Published private(set) var danmakuCommentsCache: [String: [QishuiComment]] = [:]
    @Published var modeToastMessage: String?

    @Published private(set) var isReading = false
    @Published private(set) var statusLine: String?
    @Published private(set) var failureLine: String?

    let feedService: QishuiFeedService
    let playlistService: QishuiPlaylistService
    let catalogService: QishuiCatalogService
    let searchService: QishuiSearchService
    let commentService: QishuiCommentService
    let accountService: QishuiAccountService

    private var syncTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var streamRequestCount = 0
    private var sessionPlayedMedia: [(id: String, type: String)] = []
    private var lastCloudReportedTrackID: String?
    private var squareCategoryCache: [Int: [QishuiPlaylist]] = [:]

    init(client: QishuiHTTPClient = .shared) {
        self.feedService = QishuiFeedService(client: client)
        self.playlistService = QishuiPlaylistService(client: client)
        self.catalogService = QishuiCatalogService(client: client)
        self.searchService = QishuiSearchService(client: client)
        self.commentService = QishuiCommentService(client: client)
        self.accountService = QishuiAccountService(client: client)
    }

    func noteMediaExposed(_ track: any Playable) {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        sessionPlayedMedia.removeAll { $0.id == track.uniqueId }
        sessionPlayedMedia.append((id: track.uniqueId, type: track.qishuiMediaType))
        if sessionPlayedMedia.count > 80 {
            sessionPlayedMedia.removeFirst(sessionPlayedMedia.count - 80)
        }

        // Sync 2-way cloud playback history (`AppendRecentlyPlayedMedia`) so mobile Qishui sees Mac plays immediately
        if lastCloudReportedTrackID != track.uniqueId {
            lastCloudReportedTrackID = track.uniqueId
            if let qTrack = track as? QishuiTrack {
                cloudRecentTracks.removeAll { $0.id == qTrack.id }
                cloudRecentTracks.insert(qTrack, at: 0)
            }
            let reportedID = track.uniqueId
            let reportedType = track.qishuiMediaType
            let service = accountService
            Task.detached(priority: .utility) {
                try? await service.appendRecentlyPlayed(trackID: reportedID, mediaType: reportedType)
            }
        }
    }

    func syncAll(into library: Library) {
        syncTask?.cancel()
        library.onCloudFavoriteChanged = { [weak self] trackID, liked in
            guard !trackID.hasPrefix("local:") else { return }
            Task { [weak self] in
                try? await self?.catalogService.setTrackLiked(trackID: trackID, liked: liked)
            }
        }

        syncTask = Task { [weak self] in
            guard let self else { return }
            isReading = true
            failureLine = nil
            statusLine = tr("正在同步汽水音乐资料库…")
            defer {
                isReading = false
                statusLine = nil
            }

            async let feedTask = try? feedService.fetchFeedSongTab(
                count: 24,
                isFirstRequest: true,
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

            if let fetchedVideos, !fetchedVideos.isEmpty {
                videoFeedTracks = fetchedVideos
                library.upsertQishuiTracks(fetchedVideos)
            }

            if let fetchedModes, !fetchedModes.isEmpty {
                sceneModes = fetchedModes
            }
            if let fetchedFeed, !fetchedFeed.isEmpty {
                streamRequestCount = 1
                feedTracks = fetchedFeed
                if streamTracks.isEmpty {
                    streamTracks = fetchedFeed
                }
                library.upsertQishuiTracks(fetchedFeed)
            }
            if let fetchedDiscover {
                discoverPlaylists = fetchedDiscover.featuredPlaylists
                chartSections = fetchedDiscover.chartSections
                discoverRadios = fetchedDiscover.discoverRadios
            }
            if let fetchedSquare {
                if let cats = fetchedSquare.categories, !cats.isEmpty {
                    squareCategories = cats
                }
                if !fetchedSquare.playlists.isEmpty {
                    squarePlaylists = fetchedSquare.playlists
                    squareCategoryCache[0] = fetchedSquare.playlists
                }
            }
            if let fetchedMixed {
                mixedCollections = fetchedMixed.mixedCollections ?? []
            }
            if let fetchedWall {
                musicWallTracks = fetchedWall.tracks
                musicWallTags = fetchedWall.tags
                if let wallSecs = fetchedWall.listenDurationSeconds, wallSecs > 0 {
                    musicWallListenSeconds = wallSecs
                }
                if !fetchedWall.tracks.isEmpty {
                    library.upsertQishuiTracks(fetchedWall.tracks)
                }
            }
            if let fetchedPlaylists {
                cloudPlaylists = fetchedPlaylists
                if let favList = fetchedPlaylists.first(where: \.isFavoritePlaylist) ?? fetchedPlaylists.first {
                    likedPlaylistID = favList.id
                    if let detail = try? await playlistService.getPlaylistDetail(playlistID: favList.id, count: 200) {
                        var allLiked = detail.tracks
                        if detail.hasMore == true, let nextCur = detail.nextCursor, !nextCur.isEmpty,
                           let page2 = try? await playlistService.getPlaylistDetail(playlistID: favList.id, cursor: nextCur, count: 200) {
                            let seen = Set(allLiked.map(\.id))
                            allLiked.append(contentsOf: page2.tracks.filter { !seen.contains($0.id) })
                        }
                        likedTracks = allLiked
                        library.upsertQishuiTracks(allLiked, syncFavorites: true)
                    }
                }
            }
            if let recent = fetchedRecent?.tracks, !recent.isEmpty {
                cloudRecentTracks = recent
                library.upsertQishuiTracks(recent)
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
            cloudHistoryListenSeconds = max(uniqueDurations.values.reduce(0, +), estimatedFromPlaylists)

            if feedTracks.isEmpty && discoverPlaylists.isEmpty && cloudPlaylists.isEmpty {
                failureLine = tr("无法加载汽水音乐数据，请检查网络连接")
            }
        }
    }

    // MARK: - Personalized Immersive Stream (`漫游` / `FeedSongTab`) & Endless Radio

    func ensureStreamReady(player: Player, library: Library, autoStartIfIdle: Bool = true) async {
        if streamTracks.isEmpty {
            if !feedTracks.isEmpty {
                streamTracks = feedTracks
            } else {
                _ = await loadMoreStreamTracks(library: library)
            }
        }
        guard !streamTracks.isEmpty else { return }

        // Never interrupt or reload if ANY track (`QishuiTrack` or `StoredTrack`) is already loaded!
        if let current = player.current {
            if let qCurrent = current as? QishuiTrack,
               !streamTracks.contains(where: { $0.id == qCurrent.id }) {
                streamTracks.insert(qCurrent, at: 0)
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
        resetForMode mode: QishuiSceneModeItem?? = nil
    ) async -> [QishuiTrack] {
        guard !isLoadingStream else { return [] }
        isLoadingStream = true
        defer { isLoadingStream = false }

        if let explicitMode = mode {
            activeSceneModeID = explicitMode?.id
            activeRadioID = nil
        }
        let activeMode = sceneModes.first { $0.id == activeSceneModeID }
        streamRequestCount += 1

        let fetched = (try? await feedService.fetchFeedSongTab(
            count: 18,
            isFirstRequest: streamRequestCount == 1,
            sceneMode: activeMode,
            playedMedia: sessionPlayedMedia,
            totalRequestCount: streamRequestCount
        )) ?? []

        guard !fetched.isEmpty else { return [] }
        library.upsertQishuiTracks(fetched)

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
        let related = (try? await feedService.fetchRelatedTracks(
            seedTrackID: seed.uniqueId,
            seedMediaType: seed.qishuiMediaType,
            playedMedia: sessionPlayedMedia,
            sceneName: "autoplay_continuation"
        )) ?? []

        var candidates = related.filter { !existingIDs.contains($0.id) }
        if candidates.isEmpty {
            streamRequestCount += 1
            let activeMode = sceneModes.first { $0.id == activeSceneModeID }
            let fallback = (try? await feedService.fetchFeedSongTab(
                count: 16,
                isFirstRequest: false,
                sceneMode: activeMode,
                playedMedia: sessionPlayedMedia,
                totalRequestCount: streamRequestCount
            )) ?? []
            candidates = fallback.filter { !existingIDs.contains($0.id) }
        }

        if !candidates.isEmpty {
            library.upsertQishuiTracks(candidates)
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
            seedMediaType: seedTrack.qishuiMediaType,
            playedMedia: sessionPlayedMedia,
            sceneName: "track_radio"
        )) ?? []
        let filtered = related.filter { $0.id != seedTrack.uniqueId }
        if !filtered.isEmpty {
            library.upsertQishuiTracks(filtered)
        }
        var queueList: [any Playable] = [seedTrack]
        queueList.append(contentsOf: filtered)
        if let qSeed = seedTrack as? QishuiTrack {
            streamTracks = [qSeed] + filtered
        } else if !filtered.isEmpty {
            streamTracks = filtered
        }
        player.play(seedTrack, in: queueList)
        showToast("已开启《\(seedTrack.displayTitle)》相似歌曲漫游")
    }

    func startArtistRadio(
        artist: QishuiArtist,
        seedTracks: [QishuiTrack] = [],
        player: Player,
        library: Library
    ) async {
        guard !artist.id.isEmpty else { return }
        showToast("正在开启「\(artist.name)」歌手电台…")
        let related = (try? await feedService.fetchRelatedTracks(
            seedTrackID: seedTracks.first?.id,
            seedMediaType: seedTracks.first?.qishuiMediaType ?? "track",
            artistIDs: [artist.id],
            playedMedia: sessionPlayedMedia,
            sceneName: "artist_radio"
        )) ?? []
        var merged: [QishuiTrack] = []
        var seen = Set<String>()
        for item in related + seedTracks where seen.insert(item.id).inserted {
            merged.append(item)
        }
        guard let first = merged.first else {
            showToast("暂无可用电台曲目")
            return
        }
        library.upsertQishuiTracks(merged)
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
        let groupType = QishuiCommentService.groupType(forMediaType: mediaType)
        if let resp = try? await commentService.listComments(
            trackID: trackID,
            groupType: groupType,
            cursor: "",
            count: 24,
            sortType: 0
        ) {
            let list = resp.comments ?? []
            commentCountCache[trackID] = resp.count ?? list.count
            storeDanmakuComments(list, for: trackID)
        }
    }

    func storeDanmakuComments(_ incoming: [QishuiComment], for trackID: String) {
        guard !trackID.isEmpty, !incoming.isEmpty else { return }
        var seen = Set<String>()
        var valid: [QishuiComment] = []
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
        danmakuCommentsCache[trackID] = Array(valid.prefix(28))
    }

    func loadDanmakuCommentsIfNeeded(for track: any Playable) async {
        let trackID = track.uniqueId
        guard !trackID.isEmpty, !trackID.hasPrefix("local:") else { return }
        if let existing = danmakuCommentsCache[trackID], existing.count >= 4 {
            return
        }
        let groupType = QishuiCommentService.groupType(forMediaType: track.qishuiMediaType)
        var combined: [QishuiComment] = danmakuCommentsCache[trackID] ?? []
        if let hotResp = try? await commentService.listComments(
            trackID: trackID,
            groupType: groupType,
            cursor: "",
            count: 24,
            sortType: 0
        ) {
            if let total = hotResp.count {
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
        commentCountCache[trackID] = max(0, count)
    }

    // MARK: - Scene Modes, Discover Radios & Playlist Square

    func clearActiveSceneMode(player: Player, library: Library) async {
        guard activeSceneModeID != nil else {
            await refreshDailyRadio(into: library)
            return
        }
        showToast("已切换回个性推荐漫游")
        _ = await loadMoreStreamTracks(library: library, player: player, resetForMode: .some(nil))
    }

    func playSceneMode(_ mode: QishuiSceneModeItem, player: Player, library: Library) async {
        if activeSceneModeID == mode.id, player.current != nil {
            player.toggle()
            return
        }
        activeSceneModeID = mode.id
        activeRadioID = nil
        showToast(mode.cutoverToast ?? "已为你开启\(mode.title)")

        streamRequestCount += 1
        guard let tracks = try? await feedService.fetchFeedSongTab(
            count: 24,
            isFirstRequest: true,
            sceneMode: mode,
            playedMedia: sessionPlayedMedia,
            totalRequestCount: streamRequestCount
        ), let first = tracks.first else { return }
        feedTracks = tracks
        streamTracks = tracks
        library.upsertQishuiTracks(tracks)
        player.play(first, in: tracks)
    }

    func playDiscoverRadio(_ radio: QishuiDiscoverRadio, player: Player, library: Library) async {
        if activeRadioID == radio.id, player.current != nil {
            player.toggle()
            return
        }
        activeRadioID = radio.id
        activeSceneModeID = nil
        showToast("已为你开启「\(radio.title)」电台")

        guard let tracks = try? await feedService.fetchRadioTracks(
            radioID: radio.radioID,
            playedMedia: sessionPlayedMedia
        ), let first = tracks.first else { return }
        streamTracks = tracks
        library.upsertQishuiTracks(tracks)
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
        selectedSquareCategoryID = categoryID

        if let cached = squareCategoryCache[categoryID], !cached.isEmpty {
            squarePlaylists = cached
            return
        }

        isLoadingSquare = true
        defer { isLoadingSquare = false }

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

    func refreshDailyRadio(into library: Library) async {
        let activeMode = sceneModes.first { $0.id == activeSceneModeID }
        streamRequestCount += 1
        guard let fresh = try? await feedService.fetchFeedSongTab(
            count: 20,
            isFirstRequest: false,
            sceneMode: activeMode,
            playedMedia: sessionPlayedMedia,
            totalRequestCount: streamRequestCount
        ), !fresh.isEmpty else { return }
        var combined = fresh
        let freshIDs = Set(fresh.map(\.id))
        combined.append(contentsOf: feedTracks.filter { !freshIDs.contains($0.id) })
        feedTracks = Array(combined.prefix(80))
        streamTracks = feedTracks
        library.upsertQishuiTracks(fresh)
    }

    func refreshVideoFeed(into library: Library) async {
        guard !isLoadingVideoFeed else { return }
        isLoadingVideoFeed = true
        defer { isLoadingVideoFeed = false }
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
        library.upsertQishuiTracks(fetched)
        showToast("已为你换一批音乐视频推荐")
    }

    // MARK: - 2-Way Cloud Library Actions (Collect / Dislike / Edit / Delete / Track Membership)

    func isPlaylistCollected(_ playlistID: String) -> Bool {
        mixedCollections.contains { $0.playlist?.id == playlistID }
    }

    func isAlbumCollected(_ albumID: String) -> Bool {
        mixedCollections.contains { $0.album?.id == albumID }
    }

    func isArtistCollected(_ artistID: String) -> Bool {
        mixedCollections.contains { $0.artist?.id == artistID }
    }

    func toggleArtistCollected(_ artist: QishuiArtist) async {
        let targetCollected = !isArtistCollected(artist.id)
        if targetCollected {
            mixedCollections.insert(QishuiMixedCollectionItem(playlist: nil, album: nil, artist: artist), at: 0)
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
            try? await accountService.deleteRecentlyPlayed(items: [(id: track.uniqueId, type: track.qishuiMediaType)])
        }
    }

    func clearAllRecentHistory(library: Library) async {
        let itemsToDelete = cloudRecentTracks.map { (id: $0.id, type: $0.qishuiMediaType) }
        cloudRecentTracks = []
        library.clearAllRecent()
        showToast("已清空历史播放记录")
        if !itemsToDelete.isEmpty {
            try? await accountService.deleteRecentlyPlayed(items: itemsToDelete)
        }
    }

    // MARK: - Official Qishui Share Command (`share_info`) & Deep Link Resolver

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

        if let listenTogether, trimmed.contains("lt_room=") {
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

        // Expand short links (`qishui.douyin.com/s/...`, `v.douyin.com/...`) via redirect resolution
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
            if let resolved = try? await QishuiAudioResolverService.shared.resolvePlayback(trackID: trackID),
               let meta = resolved.trackMetadata {
                library.upsertQishuiTracks([meta])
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

        showToast("无法解析该分享口令或链接")
    }

    func isOwnedPlaylist(_ playlist: QishuiPlaylist, myUserID: String?) -> Bool {
        if playlist.isFavoritePlaylist { return true }
        if let myUserID, !myUserID.isEmpty, playlist.owner?.id == myUserID { return true }
        return cloudPlaylists.contains { $0.id == playlist.id } && !isPlaylistCollected(playlist.id)
    }

    func editableCloudPlaylists(myUserID: String?) -> [QishuiPlaylist] {
        cloudPlaylists.filter { pl in
            if pl.isFavoritePlaylist { return true }
            if let myUserID, !myUserID.isEmpty, let ownerID = pl.owner?.id, !ownerID.isEmpty {
                return ownerID == myUserID
            }
            return !isPlaylistCollected(pl.id)
        }
    }

    func togglePlaylistCollected(_ playlist: QishuiPlaylist) async {
        let targetCollected = !isPlaylistCollected(playlist.id)
        if targetCollected {
            mixedCollections.insert(QishuiMixedCollectionItem(playlist: playlist, album: nil), at: 0)
            showToast("已收藏歌单")
        } else {
            mixedCollections.removeAll { $0.playlist?.id == playlist.id }
            showToast("已取消收藏歌单")
        }
        try? await playlistService.setPlaylistCollected(playlistID: playlist.id, collected: targetCollected)
    }

    func toggleAlbumCollected(_ album: QishuiAlbum) async {
        let targetCollected = !isAlbumCollected(album.id)
        if targetCollected {
            mixedCollections.insert(QishuiMixedCollectionItem(playlist: nil, album: album), at: 0)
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
                cloudPlaylists[idx].urlCover = QishuiURLInfo(urls: [localCoverPreviewURL.absoluteString])
            }
        }
        try? await playlistService.updatePlaylist(
            playlistID: playlistID,
            name: trimmed,
            description: description,
            isPrivate: isPrivate,
            coverURI: coverURI
        )
        if let updated = try? await playlistService.getMyPlaylists(count: 60) {
            cloudPlaylists = updated
        }
        showToast("歌单资料已更新")
    }

    func appendTracksBatch(_ tracks: [any Playable], toCloudPlaylist playlistID: String) async {
        let remoteTracks = tracks.filter { !$0.uniqueId.hasPrefix("local:") }
        guard !remoteTracks.isEmpty else { return }
        let targetTitle = cloudPlaylists.first(where: { $0.id == playlistID })?.localizedTitle ?? tr("歌单")
        do {
            try await playlistService.appendTracks(
                playlistID: playlistID,
                trackIDs: remoteTracks.map(\.uniqueId),
                mediaType: "track"
            )
            if let updated = try? await playlistService.getMyPlaylists(count: 60) {
                cloudPlaylists = updated
            }
            showToast("已将 \(remoteTracks.count) 首歌曲添加到「\(targetTitle)」")
        } catch {
            showToast("批量添加失败，请稍后重试")
        }
    }

    func setAccountBlocked(id: String, itemType: String = "user", name: String, blocked: Bool) async {
        guard !id.isEmpty else { return }
        do {
            try await accountService.setBlocked(id: id, itemType: itemType, blocked: blocked)
            showToast(blocked ? "已将「\(name)」加入黑名单" : "已将「\(name)」移出黑名单")
        } catch {
            showToast("操作失败，请稍后重试")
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
                mediaType: track.qishuiMediaType
            )
            if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlistID }) {
                cloudPlaylists[idx].countTracks = (cloudPlaylists[idx].countTracks ?? 0) + 1
            }
            if playlistID == likedPlaylistID, let qTrack = track as? QishuiTrack,
               !likedTracks.contains(where: { $0.id == qTrack.id }) {
                likedTracks.insert(qTrack, at: 0)
            }
            if let updated = try? await playlistService.getMyPlaylists(count: 60) {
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
                mediaType: track.qishuiMediaType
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
        let authorIDs = (track as? QishuiTrack)?.artists?.map(\.id).filter { !$0.isEmpty } ?? []
        feedTracks.removeAll { $0.id == track.uniqueId }
        streamTracks.removeAll { $0.id == track.uniqueId }
        if player.current?.uniqueId == track.uniqueId {
            player.next()
        }
        showToast("已标记为不喜欢，将减少此类推荐")
        try? await catalogService.dislikeMedia(
            itemID: track.uniqueId,
            mediaType: track.qishuiMediaType,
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
        sceneModes = QishuiSceneModeItem.builtInTopModes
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
        modeToastMessage = nil
        isReading = false
        statusLine = nil
        failureLine = nil
    }
}

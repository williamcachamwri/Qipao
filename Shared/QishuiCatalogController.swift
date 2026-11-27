import Foundation
import QishuiCore
import SwiftUI

/// Synchronizes Qishui Music cloud shelves (`Discover`, `SceneModes`, `DiscoverRadios`, `PlaylistSquare`, `MyPlaylists`, `Liked`, `Recent`, `Charts`)
/// and 2-way cloud mutations (`Collect`, `Dislike`, `UpdatePlaylist`, `DeletePlaylist`) with the desktop UI and SQLite `Library`.
@MainActor
final class QishuiCatalogController: ObservableObject {
    @Published private(set) var feedTracks: [QishuiTrack] = []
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
    @Published private(set) var cloudHistoryListenSeconds: Int = 0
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

    init(client: QishuiHTTPClient = .shared) {
        self.feedService = QishuiFeedService(client: client)
        self.playlistService = QishuiPlaylistService(client: client)
        self.catalogService = QishuiCatalogService(client: client)
        self.searchService = QishuiSearchService(client: client)
        self.commentService = QishuiCommentService(client: client)
        self.accountService = QishuiAccountService(client: client)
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
            statusLine = "正在同步汽水音乐资料库…"
            defer {
                isReading = false
                statusLine = nil
            }

            async let feedTask = try? feedService.fetchFeedSongTab(count: 24, isFirstRequest: true)
            async let modesTask = try? feedService.fetchFeedModes()
            async let discoverTask = try? feedService.fetchDiscover(firstRequest: true)
            async let squareTask = try? feedService.fetchPlaylistSquare(categoryID: 0, includeCategories: true)
            async let playlistsTask = try? playlistService.getMyPlaylists(count: 60)
            async let recentTask = try? accountService.getRecentlyPlayed(count: 300)
            async let mixedTask = try? accountService.getMyMixedCollections(count: 200)

            let (fetchedFeed, fetchedModes, fetchedDiscover, fetchedSquare, fetchedPlaylists, fetchedRecent, fetchedMixed) =
                await (feedTask, modesTask, discoverTask, squareTask, playlistsTask, recentTask, mixedTask)
            guard !Task.isCancelled else { return }

            if let fetchedModes, !fetchedModes.isEmpty {
                sceneModes = fetchedModes
            }
            if let fetchedFeed, !fetchedFeed.isEmpty {
                feedTracks = fetchedFeed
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
                }
            }
            if let fetchedMixed {
                mixedCollections = fetchedMixed.mixedCollections ?? []
            }
            if let fetchedPlaylists {
                cloudPlaylists = fetchedPlaylists
                if let favList = fetchedPlaylists.first(where: \.isFavoritePlaylist) ?? fetchedPlaylists.first {
                    likedPlaylistID = favList.id
                    if let detail = try? await playlistService.getPlaylistDetail(playlistID: favList.id, count: 200) {
                        likedTracks = detail.tracks
                        library.upsertQishuiTracks(detail.tracks, syncFavorites: true)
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
            cloudHistoryListenSeconds = uniqueDurations.values.reduce(0, +)

            if feedTracks.isEmpty && discoverPlaylists.isEmpty && cloudPlaylists.isEmpty {
                failureLine = "无法加载汽水音乐数据，请检查网络连接"
            }
        }
    }

    // MARK: - Scene Modes, Discover Radios & Playlist Square

    func playSceneMode(_ mode: QishuiSceneModeItem, player: Player, library: Library) async {
        if activeSceneModeID == mode.id, player.current != nil {
            player.toggle()
            return
        }
        activeSceneModeID = mode.id
        activeRadioID = nil
        showToast(mode.cutoverToast ?? "已为你开启\(mode.title)")

        guard let tracks = try? await feedService.fetchFeedSongTab(count: 24, isFirstRequest: true, sceneMode: mode),
              let first = tracks.first else { return }
        feedTracks = tracks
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

        guard let tracks = try? await feedService.fetchRadioTracks(radioID: radio.radioID),
              let first = tracks.first else { return }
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
        isLoadingSquare = true
        defer { isLoadingSquare = false }

        if let resp = try? await feedService.fetchPlaylistSquare(
            categoryID: categoryID,
            includeCategories: squareCategories.isEmpty
        ) {
            if let cats = resp.categories, !cats.isEmpty, squareCategories.isEmpty {
                squareCategories = cats
            }
            squarePlaylists = resp.playlists
        }
    }

    func refreshDailyRadio(into library: Library) async {
        let activeMode = sceneModes.first { $0.id == activeSceneModeID }
        guard let fresh = try? await feedService.fetchFeedSongTab(count: 20, isFirstRequest: false, sceneMode: activeMode),
              !fresh.isEmpty else { return }
        var combined = fresh
        let freshIDs = Set(fresh.map(\.id))
        combined.append(contentsOf: feedTracks.filter { !freshIDs.contains($0.id) })
        feedTracks = Array(combined.prefix(80))
        library.upsertQishuiTracks(fresh)
    }

    // MARK: - 2-Way Cloud Library Actions (Collect / Dislike / Edit / Delete)

    func isPlaylistCollected(_ playlistID: String) -> Bool {
        mixedCollections.contains { $0.playlist?.id == playlistID }
    }

    func isAlbumCollected(_ albumID: String) -> Bool {
        mixedCollections.contains { $0.album?.id == albumID }
    }

    func isOwnedPlaylist(_ playlist: QishuiPlaylist, myUserID: String?) -> Bool {
        if playlist.isFavoritePlaylist { return true }
        if let myUserID, !myUserID.isEmpty, playlist.owner?.id == myUserID { return true }
        return cloudPlaylists.contains { $0.id == playlist.id }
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
            showToast("已创建歌单「\(trimmed)」")
        }
        if let local = library.createPlaylist(named: trimmed), let initialTrack {
            library.add(initialTrack, to: local.id)
        }
    }

    func updateCloudPlaylist(playlistID: String, name: String, description: String?) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = cloudPlaylists.firstIndex(where: { $0.id == playlistID }) {
            cloudPlaylists[idx].title = trimmed
            cloudPlaylists[idx].desc = description
        }
        try? await playlistService.updatePlaylist(playlistID: playlistID, name: trimmed, description: description)
        showToast("歌单资料已更新")
    }

    func deleteCloudPlaylist(playlistID: String) async {
        cloudPlaylists.removeAll { $0.id == playlistID }
        try? await playlistService.deletePlaylists(playlistIDs: [playlistID])
        showToast("已删除歌单")
    }

    func addTrack(_ track: any Playable, toCloudPlaylist playlistID: String) async {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        try? await playlistService.appendTracks(playlistID: playlistID, trackIDs: [track.uniqueId])
        if let updated = try? await playlistService.getMyPlaylists(count: 60) {
            cloudPlaylists = updated
        }
        showToast("已添加到歌单")
    }

    func removeTrack(_ track: any Playable, fromCloudPlaylist playlistID: String) async {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        try? await playlistService.removeTracks(
            playlistID: playlistID,
            trackIDs: [track.uniqueId],
            mediaType: track.qishuiMediaType
        )
        showToast("已从歌单移除")
    }

    func dislike(_ track: any Playable, player: Player) async {
        let authorIDs = (track as? QishuiTrack)?.artists?.map(\.id).filter { !$0.isEmpty } ?? []
        feedTracks.removeAll { $0.id == track.uniqueId }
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
        withAnimation(.smooth(duration: 0.20)) {
            modeToastMessage = message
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
        sceneModes = QishuiSceneModeItem.builtInTopModes
        activeSceneModeID = nil
        discoverRadios = []
        activeRadioID = nil
        squareCategories = []
        selectedSquareCategoryID = 0
        squarePlaylists = []
        discoverPlaylists = []
        chartSections = []
        cloudPlaylists = []
        likedPlaylistID = nil
        likedTracks = []
        cloudRecentTracks = []
        mixedCollections = []
        cloudHistoryListenSeconds = 0
        modeToastMessage = nil
        isReading = false
        statusLine = nil
        failureLine = nil
    }
}

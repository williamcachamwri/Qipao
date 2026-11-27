import Foundation
import QishuiCore
import SwiftUI

/// Synchronizes Qishui Music cloud shelves (`Discover`, `FeedSongTab`, `MyPlaylists`, `Liked`, `Recent`, `Charts`)
/// with the desktop UI and SQLite `Library`.
@MainActor
final class QishuiCatalogController: ObservableObject {
    @Published private(set) var feedTracks: [QishuiTrack] = []
    @Published private(set) var discoverPlaylists: [QishuiPlaylist] = []
    @Published private(set) var chartSections: [QishuiChartSection] = []
    @Published private(set) var cloudPlaylists: [QishuiPlaylist] = []
    @Published private(set) var likedPlaylistID: String?
    @Published private(set) var likedTracks: [QishuiTrack] = []
    @Published private(set) var cloudRecentTracks: [QishuiTrack] = []
    @Published private(set) var mixedCollections: [QishuiMixedCollectionItem] = []
    @Published private(set) var cloudHistoryListenSeconds: Int = 0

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
            async let discoverTask = try? feedService.fetchDiscover(firstRequest: true)
            async let playlistsTask = try? playlistService.getMyPlaylists(count: 60)
            async let recentTask = try? accountService.getRecentlyPlayed(count: 300)
            async let mixedTask = try? accountService.getMyMixedCollections(count: 200)

            let (fetchedFeed, fetchedDiscover, fetchedPlaylists, fetchedRecent, fetchedMixed) =
                await (feedTask, discoverTask, playlistsTask, recentTask, mixedTask)
            guard !Task.isCancelled else { return }

            if let fetchedFeed, !fetchedFeed.isEmpty {
                feedTracks = fetchedFeed
                library.upsertQishuiTracks(fetchedFeed)
            }
            if let fetchedDiscover {
                discoverPlaylists = fetchedDiscover.featuredPlaylists
                chartSections = fetchedDiscover.chartSections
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

            // Compute cloud listening baseline from recent + liked catalog history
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

    func refreshDailyRadio(into library: Library) async {
        guard let fresh = try? await feedService.fetchFeedSongTab(count: 20, isFirstRequest: false),
              !fresh.isEmpty else { return }
        var combined = fresh
        let freshIDs = Set(fresh.map(\.id))
        combined.append(contentsOf: feedTracks.filter { !freshIDs.contains($0.id) })
        feedTracks = Array(combined.prefix(80))
        library.upsertQishuiTracks(fresh)
    }

    func createCloudPlaylist(named name: String, initialTrack: (any Playable)? = nil, library: Library) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let trackIDs = initialTrack.map { [$0.uniqueId].filter { !$0.hasPrefix("local:") } } ?? []
        if let created = try? await playlistService.createPlaylist(name: trimmed, initialTrackIDs: trackIDs) {
            cloudPlaylists.insert(created, at: 0)
        }
        if let local = library.createPlaylist(named: trimmed), let initialTrack {
            library.add(initialTrack, to: local.id)
        }
    }

    func addTrack(_ track: any Playable, toCloudPlaylist playlistID: String) async {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        try? await playlistService.appendTracks(playlistID: playlistID, trackIDs: [track.uniqueId])
        if let updated = try? await playlistService.getMyPlaylists(count: 60) {
            cloudPlaylists = updated
        }
    }

    func reset() {
        syncTask?.cancel()
        syncTask = nil
        feedTracks = []
        discoverPlaylists = []
        chartSections = []
        cloudPlaylists = []
        likedPlaylistID = nil
        likedTracks = []
        cloudRecentTracks = []
        mixedCollections = []
        cloudHistoryListenSeconds = 0
        isReading = false
        statusLine = nil
        failureLine = nil
    }
}

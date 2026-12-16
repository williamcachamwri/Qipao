import AppKit
import CryptoKit
import Foundation
import QipaoCore
import Support
import SwiftUI
import UniformTypeIdentifiers

// 管理离线曲目、红心收藏、自建歌单、听歌时长与导入音频的本地资料库控制器
@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    let store: LibraryStore

    @Published private(set) var storedTracks: [StoreTrack] = []
    @Published private(set) var recentlyPlayed: [StoreTrack] = []
    @Published private(set) var favorites: [StoredFavorite] = []
    private(set) var favoriteIDs: Set<String> = []
    @Published private(set) var playlists: [StoredPlaylist] = []
    @Published private(set) var downloadedCount = 0
    @Published private(set) var trackCount = 0
    @Published private(set) var downloadedBytes: Int64 = 0
    @Published private(set) var songsHeardCount = 0
    @Published private(set) var totalListenTime = 0
    @Published private(set) var liveListenSeconds = 0
    @Published private(set) var calibratedCloudBaseSeconds = 0
    @Published private(set) var calibratedAtLiveSeconds = 0
    @Published private(set) var serverSyncedBaseSeconds = 0
    @Published private(set) var serverSyncedAtLiveSeconds = 0
    @Published private(set) var disk: QipaoStorage?
    @Published private(set) var storeFailure: String?

    // 单调递增版本号，供列表签名与行状态观察器常数时间判定变更，避免 O(N) 深数组比对
    private(set) var storedTracksVersion: UInt64 = 0
    private(set) var favoritesVersion: UInt64 = 0
    private(set) var recentlyPlayedVersion: UInt64 = 0
    private(set) var playlistsVersion: UInt64 = 0

    private var pendingUnpublishedListenSeconds = 0
    private var favoriteMutationEpoch: UInt64 = 0
    private var dbWorkTail: Task<Void, Never>?

    private static let recentLimit = 80
    private static let liveListenDefaultsKey = "qipao.listenSeconds.liveAccumulated"
    private static let calibratedBaseDefaultsKey = "qipao.listenSeconds.calibratedBase"
    private static let calibratedAnchorDefaultsKey = "qipao.listenSeconds.calibratedAnchorLive"
    private let filename: String

    // 供云端曲库控制器挂载的红心双向同步回调
    var onCloudFavoriteChanged: ((any Playable, Bool) -> Void)?

    init(filename: String = "library.db") {
        self.filename = filename
        store = LibraryStore(path: Self.supportDirectory.appendingPathComponent(filename).path)
        liveListenSeconds = max(0, UserDefaults.standard.integer(forKey: Self.liveListenDefaultsKey))
        calibratedCloudBaseSeconds = max(0, UserDefaults.standard.integer(forKey: Self.calibratedBaseDefaultsKey))
        calibratedAtLiveSeconds = max(0, UserDefaults.standard.integer(forKey: Self.calibratedAnchorDefaultsKey))
        loadLightweightSnapshotSync()
        hydrateHeavyCollectionsAsync()
        Task { await self.verifyFiles() }
    }

    nonisolated static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Qipao", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static var musicDirectory: URL {
        let dir = supportDirectory.appendingPathComponent("ImportedMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static var coverDirectory: URL {
        let dir = supportDirectory.appendingPathComponent("PlaylistCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private struct HeavySnapshot: Sendable {
        let failure: String?
        let favorites: [StoredFavorite]
        let favoriteIDs: Set<String>
        let storedTracks: [StoreTrack]
    }

    private struct FullSnapshot: Sendable {
        let failure: String?
        let favorites: [StoredFavorite]
        let favoriteIDs: Set<String>
        let playlists: [StoredPlaylist]
        let summary: LibraryStore.SummaryStats
        let storedTracks: [StoreTrack]
        let recentlyPlayed: [StoreTrack]
    }

    // 严格按 FIFO 顺序串行化全部后台 SQLite 读写，避免多线程抢锁与主线程阻塞
    private func enqueueDBWork(
        priority: TaskPriority = .utility,
        _ work: @escaping @Sendable (LibraryStore) -> Void
    ) {
        let db = store
        let previous = dbWorkTail
        dbWorkTail = Task.detached(priority: priority) {
            await previous?.value
            work(db)
        }
    }

    private func enqueueDBWork<Result: Sendable>(
        priority: TaskPriority = .utility,
        _ work: @escaping @Sendable (LibraryStore) -> Result,
        onComplete: @escaping @MainActor (Library, Result) -> Void
    ) {
        let db = store
        let previous = dbWorkTail
        dbWorkTail = Task.detached(priority: priority) { [weak self] in
            await previous?.value
            let result = work(db)
            await MainActor.run { [weak self] in
                guard let self else { return }
                onComplete(self, result)
            }
        }
    }

    private func applySummaryStats(_ summary: LibraryStore.SummaryStats) {
        if downloadedCount != summary.downloadedCount { downloadedCount = summary.downloadedCount }
        if downloadedBytes != summary.downloadedBytes { downloadedBytes = summary.downloadedBytes }
        if trackCount != summary.trackCount { trackCount = summary.trackCount }
        if songsHeardCount != summary.songsHeardCount { songsHeardCount = summary.songsHeardCount }
        let nextListen = max(summary.totalListenTime, liveListenSeconds + pendingUnpublishedListenSeconds)
        if totalListenTime != nextListen { totalListenTime = nextListen }
    }

    // 启动首帧仅同步读取轻量标量、红心主键集合、歌单目录与最近 80 首，跳过全表扫描
    private func loadLightweightSnapshotSync() {
        let nextFailure = store.failure
        if storeFailure != nextFailure { storeFailure = nextFailure }

        let ids = store.favoriteIDs()
        if favoriteIDs != ids {
            favoriteIDs = ids
            favoritesVersion &+= 1
        }

        let pls = store.playlists()
        if playlists != pls {
            playlists = pls
            playlistsVersion &+= 1
        }

        applySummaryStats(store.summaryStats())

        let recent = store.recentlyPlayed(limit: Self.recentLimit)
        if recentlyPlayed != recent {
            recentlyPlayed = recent
            recentlyPlayedVersion &+= 1
        }
    }

    private func hydrateHeavyCollectionsAsync() {
        let capturedFavEpoch = favoriteMutationEpoch
        enqueueDBWork(priority: .userInitiated) { db in
            let favs = db.favorites()
            let ids = Set(favs.map(\.track.uniqueId))
            let allTracks = db.tracks()
            return HeavySnapshot(failure: db.failure, favorites: favs, favoriteIDs: ids, storedTracks: allTracks)
        } onComplete: { library, snap in
            if library.storeFailure != snap.failure { library.storeFailure = snap.failure }
            if library.favoriteMutationEpoch == capturedFavEpoch {
                library.favoriteIDs = snap.favoriteIDs
                library.favorites = snap.favorites
                library.favoritesVersion &+= 1
            } else {
                library.refreshFavoritesAsync()
            }
            library.storedTracks = snap.storedTracks
            library.storedTracksVersion &+= 1
        }
    }

    // 刷新本地资料库状态（后台查询，主线程单次提交，仅在值变化时发布变更通知）
    func refresh() {
        refreshAsync()
    }

    func refreshAsync(priority: TaskPriority = .userInitiated) {
        let capturedFavEpoch = favoriteMutationEpoch
        let recentLimit = Self.recentLimit
        enqueueDBWork(priority: priority) { db in
            let favs = db.favorites()
            let ids = Set(favs.map(\.track.uniqueId))
            let pls = db.playlists()
            let summary = db.summaryStats()
            let allTracks = db.tracks()
            let recent = db.recentlyPlayed(limit: recentLimit)
            return FullSnapshot(
                failure: db.failure,
                favorites: favs,
                favoriteIDs: ids,
                playlists: pls,
                summary: summary,
                storedTracks: allTracks,
                recentlyPlayed: recent
            )
        } onComplete: { library, snap in
            if library.storeFailure != snap.failure { library.storeFailure = snap.failure }
            if library.favoriteMutationEpoch == capturedFavEpoch {
                if library.favorites.count != snap.favorites.count || library.favoriteIDs != snap.favoriteIDs || library.favorites != snap.favorites {
                    library.favorites = snap.favorites
                    library.favoriteIDs = snap.favoriteIDs
                    library.favoritesVersion &+= 1
                }
            }
            if library.playlists != snap.playlists {
                library.playlists = snap.playlists
                library.playlistsVersion &+= 1
            }
            library.applySummaryStats(snap.summary)
            if library.storedTracks.count != snap.storedTracks.count || library.storedTracks != snap.storedTracks {
                library.storedTracks = snap.storedTracks
                library.storedTracksVersion &+= 1
            }
            if library.recentlyPlayed != snap.recentlyPlayed {
                library.recentlyPlayed = snap.recentlyPlayed
                library.recentlyPlayedVersion &+= 1
            }
        }
    }

    func refreshFavorites() {
        refreshFavoritesAsync()
    }

    private func refreshFavoritesAsync() {
        let capturedFavEpoch = favoriteMutationEpoch
        enqueueDBWork(priority: .userInitiated) { db -> (String?, [StoredFavorite], Set<String>) in
            let favs = db.favorites()
            let ids = Set(favs.map(\.track.uniqueId))
            return (db.failure, favs, ids)
        } onComplete: { library, result in
            let (failure, favs, ids) = result
            if library.storeFailure != failure { library.storeFailure = failure }
            guard library.favoriteMutationEpoch == capturedFavEpoch else { return }
            library.favoriteIDs = ids
            library.favorites = favs
            library.favoritesVersion &+= 1
        }
    }

    func verifyFiles() async {
        let db = store
        let previous = dbWorkTail
        let task = Task.detached(priority: .utility) { () -> [String] in
            await previous?.value
            let missing = db.localPaths()
                .filter { !FileManager.default.fileExists(atPath: $0.path) }
                .map(\.uniqueId)
            if !missing.isEmpty {
                db.clearLocalPaths(uniqueIds: missing)
            }
            return missing
        }
        dbWorkTail = Task { _ = await task.value }
        let stale = await task.value
        guard !stale.isEmpty else { return }
        refreshAsync(priority: .utility)
    }

    func upsertQipaoTracks(_ tracks: [QipaoTrack], syncFavorites: Bool = false) {
        guard !tracks.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970)
        if syncFavorites {
            let newFavEntries: [(uniqueId: String, createdAt: Int64)] = tracks.enumerated().compactMap { idx, item in
                favoriteIDs.contains(item.id) ? nil : (item.id, now - Int64(idx))
            }
            if !newFavEntries.isEmpty {
                for entry in newFavEntries {
                    favoriteIDs.insert(entry.uniqueId)
                }
                favoritesVersion &+= 1
                favoriteMutationEpoch &+= 1
                objectWillChange.send()
            }
            let capturedEpoch = favoriteMutationEpoch
            let needsReload = !newFavEntries.isEmpty
            enqueueDBWork(priority: .utility) { db -> (String?, [StoredFavorite]?, Set<String>?) in
                let rows = tracks.enumerated().map { idx, item in
                    item.toStoreTrack(date: now - Int64(idx))
                }
                db.reconcileCloudFavorites(tracks: rows, addFavorites: newFavEntries, removeFavoriteIDs: [])
                guard needsReload else { return (db.failure, nil, nil) }
                let favs = db.favorites()
                return (db.failure, favs, Set(favs.map(\.track.uniqueId)))
            } onComplete: { library, result in
                let (failure, favs, ids) = result
                if library.storeFailure != failure { library.storeFailure = failure }
                guard let favs, let ids, library.favoriteMutationEpoch == capturedEpoch else { return }
                library.favoriteIDs = ids
                library.favorites = favs
                library.favoritesVersion &+= 1
            }
        } else {
            // 后台串行批量落库曲目元数据，避免主线程锁等待与反转
            enqueueDBWork(priority: .utility) { db in
                let rows = tracks.enumerated().map { idx, item in
                    item.toStoreTrack(date: now - Int64(idx))
                }
                db.appendTracks(rows)
            }
        }
    }

    // 用内存哈希集合增量对齐汽水云端红心列表，单事务后台落库并保留本地导入音频
    func reconcileCloudFavorites(_ cloudLiked: [QipaoTrack]) {
        guard !cloudLiked.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970)
        var cloudSet = Set<String>()
        cloudSet.reserveCapacity(cloudLiked.count)
        for item in cloudLiked { cloudSet.insert(item.id) }

        let existingCloudFavIDs = favoriteIDs.filter { !$0.hasPrefix("local:") }
        let localFavIDs = favoriteIDs.filter { $0.hasPrefix("local:") }
        let existingLocalCount = favorites.reduce(into: 0) { count, entry in
            if !entry.track.uniqueId.hasPrefix("local:") { count += 1 }
        }

        // 当云端红心集合与本地完全一致且已加载完整时，仅在后台单事务刷新曲目元数据
        if existingCloudFavIDs == cloudSet && existingLocalCount == cloudSet.count {
            enqueueDBWork(priority: .utility) { db in
                let rows = cloudLiked.enumerated().map { idx, item in
                    item.toStoreTrack(date: now - Int64(idx))
                }
                db.appendTracks(rows)
            }
            return
        }

        let removeIDs = Array(existingCloudFavIDs.filter { !cloudSet.contains($0) })
        let addEntries: [(uniqueId: String, createdAt: Int64)] = cloudLiked.enumerated().compactMap { idx, item in
            existingCloudFavIDs.contains(item.id) ? nil : (item.id, now - Int64(idx))
        }

        favoriteIDs = localFavIDs.union(cloudSet)
        favoritesVersion &+= 1
        favoriteMutationEpoch &+= 1
        objectWillChange.send()
        let capturedEpoch = favoriteMutationEpoch

        enqueueDBWork(priority: .utility) { db -> (String?, [StoredFavorite], Set<String>) in
            let rows = cloudLiked.enumerated().map { idx, item in
                item.toStoreTrack(date: now - Int64(idx))
            }
            db.reconcileCloudFavorites(
                tracks: rows,
                addFavorites: addEntries,
                removeFavoriteIDs: removeIDs
            )
            let favs = db.favorites()
            return (db.failure, favs, Set(favs.map(\.track.uniqueId)))
        } onComplete: { library, result in
            let (failure, favs, ids) = result
            if library.storeFailure != failure { library.storeFailure = failure }
            guard library.favoriteMutationEpoch == capturedEpoch else { return }
            library.favoriteIDs = ids
            library.favorites = favs
            library.favoritesVersion &+= 1
        }
    }

    func rememberTrack(_ track: any Playable) {
        let row = StoreTrack(track)
        enqueueDBWork(priority: .utility) { db in
            db.appendTracks([row])
        }
    }

    func markOfflineFile(path: String, for track: any Playable) {
        var row = StoreTrack(track)
        row.localPath = path
        let id = track.uniqueId
        var nextStored = storedTracks
        if let idx = nextStored.firstIndex(where: { $0.uniqueId == id }) {
            let hadLocal = nextStored[idx].localPath != nil
            nextStored[idx].localPath = path
            storedTracks = nextStored
            storedTracksVersion &+= 1
            if !hadLocal { downloadedCount += 1 }
        } else {
            nextStored.insert(row, at: 0)
            storedTracks = nextStored
            storedTracksVersion &+= 1
            downloadedCount += 1
        }

        let immutableRow = row
        enqueueDBWork(priority: .utility) { db -> (LibraryStore.SummaryStats, String?) in
            db.appendTracks([immutableRow])
            db.setLocalPath(path, uniqueId: id)
            return (db.summaryStats(), db.failure)
        } onComplete: { library, result in
            let (summary, failure) = result
            if library.storeFailure != failure { library.storeFailure = failure }
            library.applySummaryStats(summary)
        }
    }

    func forgetLocalPath(uniqueId: String) {
        var nextStored = storedTracks
        if let idx = nextStored.firstIndex(where: { $0.uniqueId == uniqueId }) {
            let hadLocal = nextStored[idx].localPath != nil
            nextStored[idx].localPath = nil
            storedTracks = nextStored
            storedTracksVersion &+= 1
            if hadLocal && downloadedCount > 0 { downloadedCount -= 1 }
        }
        enqueueDBWork(priority: .utility) { db -> (LibraryStore.SummaryStats, String?) in
            db.setLocalPath(nil, uniqueId: uniqueId)
            return (db.summaryStats(), db.failure)
        } onComplete: { library, result in
            let (summary, failure) = result
            if library.storeFailure != failure { library.storeFailure = failure }
            library.applySummaryStats(summary)
        }
    }

    func notePlayed(_ track: any Playable) {
        let row = StoreTrack(track)
        let now = Int64(Date().timeIntervalSince1970)
        var nextRecent = recentlyPlayed
        nextRecent.removeAll { $0.uniqueId == row.uniqueId }
        nextRecent.insert(row, at: 0)
        if nextRecent.count > Self.recentLimit {
            nextRecent.removeLast(nextRecent.count - Self.recentLimit)
        }
        recentlyPlayed = nextRecent
        recentlyPlayedVersion &+= 1

        enqueueDBWork(priority: .utility) { db -> (LibraryStore.SummaryStats, String?) in
            db.markPlayed(row, at: now)
            return (db.summaryStats(), db.failure)
        } onComplete: { library, result in
            let (summary, failure) = result
            if library.storeFailure != failure { library.storeFailure = failure }
            if library.songsHeardCount != summary.songsHeardCount {
                library.songsHeardCount = summary.songsHeardCount
            }
            let nextListen = max(summary.totalListenTime, library.liveListenSeconds)
            if library.totalListenTime != nextListen {
                library.totalListenTime = nextListen
            }
        }
    }

    func removeRecent(uniqueId: String) {
        var nextRecent = recentlyPlayed
        nextRecent.removeAll { $0.uniqueId == uniqueId }
        if nextRecent != recentlyPlayed {
            recentlyPlayed = nextRecent
            recentlyPlayedVersion &+= 1
        }
        enqueueDBWork(priority: .utility) { db in
            db.clearRecentPlayed(uniqueId: uniqueId)
        }
    }

    func clearAllRecent() {
        if !recentlyPlayed.isEmpty {
            recentlyPlayed = []
            recentlyPlayedVersion &+= 1
        }
        enqueueDBWork(priority: .utility) { db in
            db.clearRecentPlayed(uniqueId: nil)
        }
    }

    func recordListenSeconds(_ seconds: Int) {
        guard seconds > 0 else { return }
        let previousMinutes = (liveListenSeconds + pendingUnpublishedListenSeconds) / 60
        pendingUnpublishedListenSeconds += seconds
        let updatedTotalLive = liveListenSeconds + pendingUnpublishedListenSeconds
        let currentMinutes = updatedTotalLive / 60
        // 仅在分钟跳变或满六十秒时刷新发布属性，杜绝每秒全局重绘风暴
        if currentMinutes != previousMinutes || pendingUnpublishedListenSeconds >= 60 {
            liveListenSeconds = updatedTotalLive
            pendingUnpublishedListenSeconds = 0
            UserDefaults.standard.set(liveListenSeconds, forKey: Self.liveListenDefaultsKey)
            let nextTotal = max(totalListenTime, liveListenSeconds)
            if totalListenTime != nextTotal {
                totalListenTime = nextTotal
            }
        }
    }

    var hasCalibratedListenDuration: Bool {
        calibratedCloudBaseSeconds > 0
    }

    func noteServerListenSeconds(_ seconds: Int) {
        guard seconds > 0 else { return }
        if serverSyncedBaseSeconds != seconds { serverSyncedBaseSeconds = seconds }
        if serverSyncedAtLiveSeconds != liveListenSeconds { serverSyncedAtLiveSeconds = liveListenSeconds }
    }

    func effectiveTotalListenSeconds(serverSeconds: Int?, cloudEstimateSeconds: Int) -> Int {
        let server = max(serverSyncedBaseSeconds, serverSeconds ?? 0)
        let serverWithSessionDelta: Int = {
            guard server > 0 else { return 0 }
            let delta = max(0, liveListenSeconds - serverSyncedAtLiveSeconds)
            return server + delta
        }()
        if calibratedCloudBaseSeconds > 0 {
            let delta = max(0, liveListenSeconds - calibratedAtLiveSeconds)
            return max(calibratedCloudBaseSeconds + delta, serverWithSessionDelta)
        }
        if serverWithSessionDelta > 0 {
            return max(serverWithSessionDelta, totalListenTime)
        }
        return max(cloudEstimateSeconds + liveListenSeconds, totalListenTime)
    }

    func setCalibratedListenDuration(hours: Int, minutes: Int) {
        let clampedSeconds = max(0, hours * 3600 + minutes * 60)
        if calibratedCloudBaseSeconds != clampedSeconds { calibratedCloudBaseSeconds = clampedSeconds }
        if calibratedAtLiveSeconds != liveListenSeconds { calibratedAtLiveSeconds = liveListenSeconds }
        UserDefaults.standard.set(clampedSeconds, forKey: Self.calibratedBaseDefaultsKey)
        UserDefaults.standard.set(liveListenSeconds, forKey: Self.calibratedAnchorDefaultsKey)
    }

    func clearCalibratedListenDuration() {
        if calibratedCloudBaseSeconds != 0 { calibratedCloudBaseSeconds = 0 }
        if calibratedAtLiveSeconds != 0 { calibratedAtLiveSeconds = 0 }
        UserDefaults.standard.removeObject(forKey: Self.calibratedBaseDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.calibratedAnchorDefaultsKey)
    }

    // MARK: - 红心收藏查询与切换

    // 使用常数时间哈希集合判定曲目红心状态
    func isFavorite(_ uniqueId: String) -> Bool {
        favoriteIDs.contains(uniqueId)
    }

    func toggleFavorite(_ track: any Playable) {
        let id = track.uniqueId
        guard !id.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970)
        let row = StoreTrack(track)
        let nowFav: Bool
        if favoriteIDs.contains(id) {
            favoriteIDs.remove(id)
            favorites.removeAll { $0.track.uniqueId == id }
            nowFav = false
        } else {
            favoriteIDs.insert(id)
            favorites.removeAll { $0.track.uniqueId == id }
            favorites.insert(StoredFavorite(track: row, start: nil, end: nil, createdAt: now), at: 0)
            nowFav = true
        }
        favoritesVersion &+= 1
        favoriteMutationEpoch &+= 1
        onCloudFavoriteChanged?(track, nowFav)

        // 单行增量落库，彻底省去每次点赞重新扫描并比对 2,600+ 条收藏记录
        enqueueDBWork(priority: .userInitiated) { db -> String? in
            db.appendTracks([row])
            db.setFavorite(nowFav, uniqueId: id, segment: nil, at: now)
            return db.failure
        } onComplete: { library, failure in
            if library.storeFailure != failure { library.storeFailure = failure }
        }
    }

    // MARK: - 本地自建歌单

    @discardableResult
    func createPlaylist(named name: String) -> StoredPlaylist? {
        let created = store.createPlaylist(name: name)
        if let created {
            playlists.append(created)
            playlistsVersion &+= 1
        }
        return created
    }

    func renamePlaylist(id: Int64, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = playlists.firstIndex(where: { $0.id == id }) {
            let old = playlists[idx]
            playlists[idx] = StoredPlaylist(
                id: old.id,
                name: trimmed,
                createdAt: old.createdAt,
                trackCount: old.trackCount,
                coverPath: old.coverPath
            )
            playlistsVersion &+= 1
        }
        enqueueDBWork(priority: .userInitiated) { db -> [StoredPlaylist] in
            _ = db.renamePlaylist(id: id, name: trimmed)
            return db.playlists()
        } onComplete: { library, pls in
            if library.playlists != pls {
                library.playlists = pls
                library.playlistsVersion &+= 1
            }
        }
    }

    func deletePlaylist(id: Int64) {
        playlists.removeAll { $0.id == id }
        playlistsVersion &+= 1
        enqueueDBWork(priority: .userInitiated) { db -> [StoredPlaylist] in
            db.deletePlaylist(id: id)
            return db.playlists()
        } onComplete: { library, pls in
            if library.playlists != pls {
                library.playlists = pls
                library.playlistsVersion &+= 1
            }
        }
    }

    func add(_ track: any Playable, to playlistId: Int64) {
        let row = StoreTrack(track)
        enqueueDBWork(priority: .userInitiated) { db -> [StoredPlaylist] in
            _ = db.add(track: row, to: playlistId)
            return db.playlists()
        } onComplete: { library, pls in
            if library.playlists != pls {
                library.playlists = pls
                library.playlistsVersion &+= 1
            }
        }
    }

    func remove(_ track: any Playable, from playlistId: Int64) {
        let id = track.uniqueId
        enqueueDBWork(priority: .userInitiated) { db -> [StoredPlaylist] in
            db.removeTrack(uniqueId: id, from: playlistId)
            return db.playlists()
        } onComplete: { library, pls in
            if library.playlists != pls {
                library.playlists = pls
                library.playlistsVersion &+= 1
            }
        }
    }

    func tracks(in playlistId: Int64) -> [StoreTrack] {
        store.playlistTracks(playlistId: playlistId)
    }

    func firstTrack(in playlistId: Int64) -> StoreTrack? {
        store.playlistTracks(playlistId: playlistId).first
    }

    // MARK: - 本地音频导入

    func promptImportAudioFiles() async -> Int {
        let panel = NSOpenPanel()
        panel.title = tr("导入本地音乐")
        panel.message = tr("选择要导入汽水音乐的本地音频文件（支持 FLAC / MP3 / M4A / WAV / AAC）")
        panel.prompt = tr("导入")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio]
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return 0 }
        let selected = panel.urls
        await importAudioFiles(urls: selected)
        return selected.count
    }

    func importAudioFiles(urls: [URL]) async {
        var importedRows: [StoreTrack] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
            let hash = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
            let dest = Self.musicDirectory.appendingPathComponent("\(hash).\(ext)")
            try? data.write(to: dest, options: .atomic)
            let tags = await AudioTags.read(path: dest.path)
            let dur = await AudioDuration.seconds(ofPath: dest.path)
            let row = StoreTrack(
                uniqueId: "local:\(hash)",
                chatId: 0,
                messageId: 0,
                fileId: 0,
                title: tags.title.isEmpty ? url.deletingPathExtension().lastPathComponent : tags.title,
                performer: tags.performer.isEmpty ? tr("本地音乐") : tags.performer,
                fileName: url.lastPathComponent,
                duration: dur,
                size: Int64(data.count),
                date: Int64(Date().timeIntervalSince1970),
                localPath: dest.path,
                mimeType: "audio/\(ext)"
            )
            importedRows.append(row)
        }
        if !importedRows.isEmpty {
            let rowsToPersist = importedRows
            enqueueDBWork(priority: .userInitiated) { db in
                db.appendTracks(rowsToPersist)
            } onComplete: { library, _ in
                library.refreshAsync(priority: .userInitiated)
            }
        }
    }

    // MARK: - 磁盘占用与重置

    func remeasureDisk() async {
        let measured = await StorageTally.measure()
        if disk != measured { disk = measured }
    }

    func clearOfflineDownloads() -> Int {
        let paths = store.localPaths()
        var removedIDs: [String] = []
        for entry in paths where !entry.uniqueId.hasPrefix("local:") {
            try? FileManager.default.removeItem(atPath: entry.path)
            removedIDs.append(entry.uniqueId)
        }
        if !removedIDs.isEmpty {
            store.clearLocalPaths(uniqueIds: removedIDs)
        }
        _ = DiskUsage.clear(QipaoAudioResolverService.offlineDownloadsDirectory)
        refreshAsync()
        return removedIDs.count
    }

    func wipe() async -> Bool {
        await dbWorkTail?.value
        store.close()
        let base = Self.supportDirectory
        for name in [filename, "\(filename)-wal", "\(filename)-shm"] {
            try? FileManager.default.removeItem(at: base.appendingPathComponent(name))
        }
        _ = DiskUsage.clear(QipaoAudioResolverService.offlineDownloadsDirectory)
        _ = QipaoAudioResolverService.clearStreamCache()
        if liveListenSeconds != 0 { liveListenSeconds = 0 }
        UserDefaults.standard.removeObject(forKey: Self.liveListenDefaultsKey)
        store.reopen()
        favoriteIDs = []
        favorites = []
        storedTracks = []
        recentlyPlayed = []
        playlists = []
        downloadedCount = 0
        trackCount = 0
        downloadedBytes = 0
        songsHeardCount = 0
        totalListenTime = 0
        favoritesVersion &+= 1
        storedTracksVersion &+= 1
        recentlyPlayedVersion &+= 1
        playlistsVersion &+= 1
        favoriteMutationEpoch &+= 1
        return true
    }
}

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

    private var pendingUnpublishedListenSeconds = 0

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
        refresh()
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

    // 刷新本地资料库状态且仅在值变化时发布变更通知
    func refresh() {
        let nextFailure = store.failure
        if storeFailure != nextFailure { storeFailure = nextFailure }

        let favs = store.favorites()
        if favorites != favs { favorites = favs }
        favoriteIDs = Set(favs.map(\.track.uniqueId))

        let pls = store.playlists()
        if playlists != pls { playlists = pls }

        let summary = store.summaryStats()
        if downloadedCount != summary.downloadedCount { downloadedCount = summary.downloadedCount }
        if downloadedBytes != summary.downloadedBytes { downloadedBytes = summary.downloadedBytes }
        if trackCount != summary.trackCount { trackCount = summary.trackCount }
        if songsHeardCount != summary.songsHeardCount { songsHeardCount = summary.songsHeardCount }
        let nextListen = max(summary.totalListenTime, liveListenSeconds + pendingUnpublishedListenSeconds)
        if totalListenTime != nextListen { totalListenTime = nextListen }

        let allTracks = store.tracks()
        if storedTracks != allTracks { storedTracks = allTracks }

        let recent = store.recentlyPlayed(limit: Self.recentLimit)
        if recentlyPlayed != recent { recentlyPlayed = recent }
    }

    func refreshFavorites() {
        let nextFailure = store.failure
        if storeFailure != nextFailure { storeFailure = nextFailure }
        let favs = store.favorites()
        if favorites != favs { favorites = favs }
        favoriteIDs = Set(favs.map(\.track.uniqueId))
    }

    func verifyFiles() async {
        let stale = await Self.pruneMissingLocalFilesOffMain(in: store)
        guard !stale.isEmpty else { return }
        refresh()
    }

    private nonisolated static func pruneMissingLocalFilesOffMain(in db: LibraryStore) async -> [String] {
        let missing = db.localPaths()
            .filter { !FileManager.default.fileExists(atPath: $0.path) }
            .map(\.uniqueId)
        for id in missing { db.setLocalPath(nil, uniqueId: id) }
        return missing
    }

    func upsertQipaoTracks(_ tracks: [QipaoTrack], syncFavorites: Bool = false) {
        guard !tracks.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970)
        let rows = tracks.enumerated().map { idx, item in
            item.toStoreTrack(date: now - Int64(idx))
        }
        let db = store
        if syncFavorites {
            db.appendTracks(rows)
            var didChangeFav = false
            for (idx, item) in tracks.enumerated() where !favoriteIDs.contains(item.id) {
                if !db.isFavorite(item.id) {
                    _ = db.toggleFavorite(uniqueId: item.id, segment: nil, at: now - Int64(idx))
                    didChangeFav = true
                }
            }
            if didChangeFav {
                refreshFavorites()
            }
        } else {
            // 后台批量落库曲目元数据，避免主线程锁等待与反转
            Task(priority: .userInitiated) {
                await Self.appendTracksOffMain(rows, into: db)
            }
        }
    }

    private nonisolated static func appendTracksOffMain(_ rows: [StoreTrack], into db: LibraryStore) async {
        db.appendTracks(rows)
    }

    // 用内存哈希集合增量对齐汽水云端红心列表，保留本地导入音频
    func reconcileCloudFavorites(_ cloudLiked: [QipaoTrack]) {
        guard !cloudLiked.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970)
        let rows = cloudLiked.enumerated().map { idx, item in
            item.toStoreTrack(date: now - Int64(idx))
        }
        let cloudSet = Set(cloudLiked.map(\.id))
        let existingCloudFavIDs = favoriteIDs.filter { !$0.hasPrefix("local:") }

        // 当云端红心集合与本地完全一致时仅在后台更新曲目元数据
        if existingCloudFavIDs == cloudSet && favorites.filter({ !$0.track.uniqueId.hasPrefix("local:") }).count == cloudSet.count {
            let db = store
            Task(priority: .userInitiated) {
                await Self.appendTracksOffMain(rows, into: db)
            }
            return
        }

        let db = store
        db.appendTracks(rows)
        var didChange = false

        for uid in existingCloudFavIDs where !cloudSet.contains(uid) {
            db.removeFavorite(uid)
            didChange = true
        }
        for (idx, item) in cloudLiked.enumerated() where !favoriteIDs.contains(item.id) {
            if !db.isFavorite(item.id) {
                _ = db.toggleFavorite(uniqueId: item.id, segment: nil, at: now - Int64(idx))
                didChange = true
            }
        }
        if didChange || existingCloudFavIDs.count != cloudSet.count {
            refreshFavorites()
        }
    }

    func rememberTrack(_ track: any Playable) {
        store.appendTracks([StoreTrack(track)])
    }

    func markOfflineFile(path: String, for track: any Playable) {
        rememberTrack(track)
        store.setLocalPath(path, uniqueId: track.uniqueId)
        refresh()
    }

    func forgetLocalPath(uniqueId: String) {
        store.setLocalPath(nil, uniqueId: uniqueId)
        refresh()
    }

    func notePlayed(_ track: any Playable) {
        let row = StoreTrack(track)
        store.markPlayed(row, at: Int64(Date().timeIntervalSince1970))
        let recent = store.recentlyPlayed(limit: Self.recentLimit)
        if recentlyPlayed != recent { recentlyPlayed = recent }
        let summary = store.summaryStats()
        if songsHeardCount != summary.songsHeardCount { songsHeardCount = summary.songsHeardCount }
        let nextListen = max(summary.totalListenTime, liveListenSeconds)
        if totalListenTime != nextListen { totalListenTime = nextListen }
    }

    func removeRecent(uniqueId: String) {
        store.clearRecentPlayed(uniqueId: uniqueId)
        let recent = store.recentlyPlayed(limit: Self.recentLimit)
        if recentlyPlayed != recent { recentlyPlayed = recent }
    }

    func clearAllRecent() {
        store.clearRecentPlayed(uniqueId: nil)
        if !recentlyPlayed.isEmpty { recentlyPlayed = [] }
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
        let nowFav: Bool
        if favoriteIDs.contains(id) {
            favoriteIDs.remove(id)
            favorites.removeAll { $0.track.uniqueId == id }
            nowFav = false
        } else {
            favoriteIDs.insert(id)
            nowFav = true
        }
        onCloudFavoriteChanged?(track, nowFav)

        let row = StoreTrack(track)
        let db = store
        Task { [weak self] in
            let (favs, ids, failure) = await Self.commitFavoriteToggleOffMain(
                row: row,
                id: id,
                expectedFavorite: nowFav,
                in: db
            )
            guard let self else { return }
            if self.storeFailure != failure { self.storeFailure = failure }
            if self.favorites != favs { self.favorites = favs }
            self.favoriteIDs = ids
        }
    }

    private nonisolated static func commitFavoriteToggleOffMain(
        row: StoreTrack,
        id: String,
        expectedFavorite: Bool,
        in db: LibraryStore
    ) async -> ([StoredFavorite], Set<String>, String?) {
        db.appendTracks([row])
        let committed = db.toggleFavorite(uniqueId: id, segment: nil)
        if committed != expectedFavorite {
            _ = db.toggleFavorite(uniqueId: id, segment: nil)
        }
        let favs = db.favorites()
        let ids = Set(favs.map(\.track.uniqueId))
        return (favs, ids, db.failure)
    }

    // MARK: - 本地自建歌单

    @discardableResult
    func createPlaylist(named name: String) -> StoredPlaylist? {
        let created = store.createPlaylist(name: name)
        refresh()
        return created
    }

    func renamePlaylist(id: Int64, name: String) {
        _ = store.renamePlaylist(id: id, name: name)
        refresh()
    }

    func deletePlaylist(id: Int64) {
        store.deletePlaylist(id: id)
        refresh()
    }

    func add(_ track: any Playable, to playlistId: Int64) {
        _ = store.add(track: StoreTrack(track), to: playlistId)
        refresh()
    }

    func remove(_ track: any Playable, from playlistId: Int64) {
        store.removeTrack(uniqueId: track.uniqueId, from: playlistId)
        refresh()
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
            store.appendTracks(importedRows)
            refresh()
        }
    }

    // MARK: - 磁盘占用与重置

    func remeasureDisk() async {
        let measured = await StorageTally.measure()
        if disk != measured { disk = measured }
    }

    func clearOfflineDownloads() -> Int {
        let paths = store.localPaths()
        var removed = 0
        for entry in paths where !entry.uniqueId.hasPrefix("local:") {
            try? FileManager.default.removeItem(atPath: entry.path)
            store.setLocalPath(nil, uniqueId: entry.uniqueId)
            removed += 1
        }
        _ = DiskUsage.clear(QipaoAudioResolverService.offlineDownloadsDirectory)
        refresh()
        return removed
    }

    func wipe() async -> Bool {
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
        refresh()
        return true
    }
}

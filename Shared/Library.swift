import AppKit
import CryptoKit
import Foundation
import QipaoCore
import Support
import SwiftUI
import UniformTypeIdentifiers

/// Local SQLite library backing offline tracks, favorites, custom playlists, listening stats, and imported audio files.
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

    /// Optional hook wired by `QipaoCatalogController` so heart toggles sync straight to Qipao Cloud (tracks & videos)!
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

    func refresh() {
        storeFailure = store.failure
        let favs = store.favorites()
        favorites = favs
        favoriteIDs = Set(favs.map(\.track.uniqueId))
        playlists = store.playlists()
        downloadedCount = store.downloadedCount()
        downloadedBytes = store.downloadedBytes()
        trackCount = store.trackCount()
        songsHeardCount = store.songsHeardCount()
        totalListenTime = max(store.totalListenTime(), liveListenSeconds + pendingUnpublishedListenSeconds)
        storedTracks = store.tracks()
        recentlyPlayed = store.recentlyPlayed(limit: Self.recentLimit)
    }

    func refreshFavorites() {
        storeFailure = store.failure
        let favs = store.favorites()
        favorites = favs
        favoriteIDs = Set(favs.map(\.track.uniqueId))
    }

    func verifyFiles() async {
        let db = self.store
        let stale = await Task.detached(priority: .utility) { () -> [String] in
            let missing = db.localPaths()
                .filter { !FileManager.default.fileExists(atPath: $0.path) }
                .map(\.uniqueId)
            for id in missing { db.setLocalPath(nil, uniqueId: id) }
            return missing
        }.value
        guard !stale.isEmpty else { return }
        refresh()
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
            // Write metadata cache off the main thread at userInitiated QoS to avoid SQLite NSLock priority inversion!
            Task.detached(priority: .userInitiated) {
                db.appendTracks(rows)
            }
        }
    }

    /// Reconciles local SQLite favorites with the authoritative Qishui Cloud `我喜欢的音乐` list,
    /// preserving any imported local files (`local:*`) while pruning cloud items unliked on Mobile.
    func reconcileCloudFavorites(_ cloudLiked: [QipaoTrack]) {
        guard !cloudLiked.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970)
        let rows = cloudLiked.enumerated().map { idx, item in
            item.toStoreTrack(date: now - Int64(idx))
        }
        let db = store
        db.appendTracks(rows)
        let cloudSet = Set(cloudLiked.map(\.id))
        var didChange = false

        for existing in favorites {
            let uid = existing.track.uniqueId
            guard !uid.hasPrefix("local:") else { continue }
            if !cloudSet.contains(uid), db.isFavorite(uid) {
                _ = db.toggleFavorite(uniqueId: uid, segment: nil, at: now)
                didChange = true
            }
        }
        for (idx, item) in cloudLiked.enumerated() where !cloudSet.isEmpty {
            if !db.isFavorite(item.id) {
                _ = db.toggleFavorite(uniqueId: item.id, segment: nil, at: now - Int64(idx))
                didChange = true
            }
        }
        if didChange || favorites.count != cloudSet.count {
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
        recentlyPlayed = store.recentlyPlayed(limit: Self.recentLimit)
        songsHeardCount = store.songsHeardCount()
        totalListenTime = max(store.totalListenTime(), liveListenSeconds)
    }

    func removeRecent(uniqueId: String) {
        store.clearRecentPlayed(uniqueId: uniqueId)
        recentlyPlayed = store.recentlyPlayed(limit: Self.recentLimit)
    }

    func clearAllRecent() {
        store.clearRecentPlayed(uniqueId: nil)
        recentlyPlayed = []
    }

    func recordListenSeconds(_ seconds: Int) {
        guard seconds > 0 else { return }
        let previousMinutes = (liveListenSeconds + pendingUnpublishedListenSeconds) / 60
        pendingUnpublishedListenSeconds += seconds
        let updatedTotalLive = liveListenSeconds + pendingUnpublishedListenSeconds
        let currentMinutes = updatedTotalLive / 60
        // Flush `@Published` + UserDefaults only when displayed minutes change (every 60s),
        // eliminating 1Hz global `Library.objectWillChange` broadcasts & SQLite SUM queries!
        if currentMinutes != previousMinutes || pendingUnpublishedListenSeconds >= 60 {
            liveListenSeconds = updatedTotalLive
            pendingUnpublishedListenSeconds = 0
            UserDefaults.standard.set(liveListenSeconds, forKey: Self.liveListenDefaultsKey)
            totalListenTime = max(totalListenTime, liveListenSeconds)
        }
    }

    var hasCalibratedListenDuration: Bool {
        calibratedCloudBaseSeconds > 0
    }

    func noteServerListenSeconds(_ seconds: Int) {
        guard seconds > 0 else { return }
        serverSyncedBaseSeconds = seconds
        serverSyncedAtLiveSeconds = liveListenSeconds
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
        calibratedCloudBaseSeconds = clampedSeconds
        calibratedAtLiveSeconds = liveListenSeconds
        UserDefaults.standard.set(clampedSeconds, forKey: Self.calibratedBaseDefaultsKey)
        UserDefaults.standard.set(liveListenSeconds, forKey: Self.calibratedAnchorDefaultsKey)
    }

    func clearCalibratedListenDuration() {
        calibratedCloudBaseSeconds = 0
        calibratedAtLiveSeconds = 0
        UserDefaults.standard.removeObject(forKey: Self.calibratedBaseDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.calibratedAnchorDefaultsKey)
    }

    // MARK: Favorites

    func isFavorite(_ uniqueId: String) -> Bool {
        favoriteIDs.contains(uniqueId)
    }

    func toggleFavorite(_ track: any Playable) {
        let id = track.uniqueId
        guard !id.isEmpty else { return }
        let mediaType = track.qipaoMediaType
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
            let (favs, ids, failure) = await Task.detached(priority: .userInitiated) {
                db.appendTracks([row])
                let committed = db.toggleFavorite(uniqueId: id, segment: nil)
                if committed != nowFav {
                    _ = db.toggleFavorite(uniqueId: id, segment: nil)
                }
                let favs = db.favorites()
                let ids = Set(favs.map(\.track.uniqueId))
                return (favs, ids, db.failure)
            }.value
            guard let self else { return }
            self.storeFailure = failure
            self.favorites = favs
            self.favoriteIDs = ids
        }
    }

    // MARK: Local Playlists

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

    // MARK: Local File Import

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
            store.appendTracks([row])
        }
        refresh()
    }

    // MARK: Disk & Wipe

    func remeasureDisk() async {
        disk = await StorageTally.measure()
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
        liveListenSeconds = 0
        UserDefaults.standard.removeObject(forKey: Self.liveListenDefaultsKey)
        store.reopen()
        refresh()
        return true
    }
}

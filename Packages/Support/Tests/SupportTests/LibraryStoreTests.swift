import Foundation
import SQLite3
import Testing
@testable import Support

/// 在临时目录创建测试用本地资料库实例并在结束时销毁
private func makeStore() throws -> (LibraryStore, URL) {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("qipao-store-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return (LibraryStore(path: directory.appendingPathComponent("library.db").path), directory)
}

/// 直接在底层数据库句柄上执行原始建表语句以模拟旧版表结构迁移
private func sql(_ handle: OpaquePointer?, _ statement: String) {
    sqlite3_exec(handle, statement, nil, nil, nil)
}

private func track(_ key: String, chatId: Int64 = -1001, date: Int64 = 1_730_000_000,
                   title: String = "Bài hát", duration: Int? = 200,
                   localPath: String? = nil) -> StoreTrack {
    let number = Int64(key.unicodeScalars.first?.value ?? 0)
    return StoreTrack(uniqueId: key, chatId: chatId, messageId: number,
                      fileId: 10, coverFileId: 20, title: title, performer: "Sơn Tùng M-TP",
                      fileName: "\(key).mp3", duration: duration, size: 5_000_000, date: date,
                      localPath: localPath)
}

@Suite("LibraryStore")
struct LibraryStoreTests {
    @Test("an empty database answers with empty lists, not an error")
    func freshDatabaseIsEmpty() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        #expect(store.channels().isEmpty)
        #expect(store.tracks().isEmpty)
        #expect(store.favorites().isEmpty)
        #expect(store.playlists().isEmpty)
        #expect(store.trackCount() == 0)
        #expect(store.downloadedBytes() == 0)
    }

    @Test("a second open of the same file finds what the first wrote")
    func rowsSurviveReopen() throws {
        let (store, directory) = try makeStore()
        let path = directory.appendingPathComponent("library.db").path
        store.save(channel: StoreChannel(chatId: -1002, username: "vn", title: "VN Music"))
        store.replaceTracks(chatId: -1002, tracks: [track("u1"), track("u2")])
        store.close()

        let reopened = LibraryStore(path: path)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(reopened.trackCount(chatId: -1002) == 2)
        #expect(reopened.channels().map { $0.title } == ["VN Music"])
        reopened.close()
    }

    @Test("every channel on the allow-list is indexed, not only the last one switched on")
    func indexingIsPerChannel() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "A"))
        store.save(channel: StoreChannel(chatId: -2, username: "b", title: "B"))
        store.setChannel(chatId: -1, indexed: true)
        store.setChannel(chatId: -2, indexed: true)
        #expect(store.channels().filter(\.isIndexed).map { $0.chatId } == [-1, -2])
        store.setChannel(chatId: -1, indexed: false)
        #expect(store.channels().filter(\.isIndexed).map { $0.chatId } == [-2])
    }

    @Test("a channel the walk re-reads stays on, or off, the way the list put it")
    func upsertKeepsTheOptIn() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "A", isIndexed: true))
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "Renamed"))
        #expect(store.channels().first?.isIndexed == true)
        #expect(store.channels().first?.title == "Renamed")
    }

    @Test("a database from the one-channel build keeps its selected channel indexed")
    func selectedColumnMigratesToIndexed() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("qipao-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("library.db").path
        defer { try? FileManager.default.removeItem(at: directory) }

        // 手工构造旧版单选字段频道表以验证打开时无损迁移为多选索引列
        var old: OpaquePointer?
        #expect(sqlite3_open(path, &old) == SQLITE_OK)
        sql(old, "CREATE TABLE channel (chat_id INTEGER PRIMARY KEY, username TEXT NOT NULL,"
            + " title TEXT NOT NULL, is_selected INTEGER NOT NULL DEFAULT 0)")
        sql(old, "INSERT INTO channel VALUES (-1002, 'vn', 'VN Music', 1)")
        sqlite3_close(old)

        let store = LibraryStore(path: path)
        defer { store.close() }
        #expect(store.channels() == [StoreChannel(chatId: -1002, username: "vn",
                                                  title: "VN Music", isIndexed: true)])
    }

    @Test("saving a channel twice updates it instead of doubling it")
    func channelUpsert() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "Old"))
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "New"))
        #expect(store.channels().count == 1)
        #expect(store.channels().first?.title == "New")
    }

    @Test("a channel re-added by handle keeps the picture already recorded for it")
    func avatarSurvivesAReAdd() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "A",
                                         avatarFileId: 42, avatarUniqueId: "AAA=",
                                         avatarPath: "/tmp/a.jpg"))
        // 验证仅含标题的频道更新操作不会清空此前已保存的本地头像路径
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "Renamed"))
        let row = try #require(store.channels().first)
        #expect(row.title == "Renamed")
        #expect(row.avatarFileId == 42)
        #expect(row.avatarUniqueId == "AAA=")
        #expect(row.avatarPath == "/tmp/a.jpg")
    }

    @Test("a picture is recorded in halves, and a half never clears what is there")
    func avatarIsWrittenInParts() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "A"))
        #expect(store.channels().first?.avatarFileId == nil)

        // 模拟仅获知远端头像文件编号但尚未下载落盘的半程状态
        store.setChannelAvatar(chatId: -1, fileId: 7, uniqueId: nil, path: nil)
        #expect(store.channels().first?.avatarFileId == 7)
        #expect(store.channels().first?.avatarPath == nil)

        store.setChannelAvatar(chatId: -1, fileId: 7, uniqueId: "AAA=", path: "/tmp/aaa.jpg")
        // 验证频道更换新头像后文件编号、唯一标识与本地路径同步更新
        store.setChannelAvatar(chatId: -1, fileId: 8, uniqueId: "BBB=", path: "/tmp/bbb.jpg")
        let row = try #require(store.channels().first)
        #expect(row.avatarFileId == 8)
        #expect(row.avatarUniqueId == "BBB=")
        #expect(row.avatarPath == "/tmp/bbb.jpg")

        store.setChannelAvatar(chatId: -1, fileId: nil, uniqueId: nil, path: nil)
        #expect(store.channels().first?.avatarPath == "/tmp/bbb.jpg")
    }

    @Test("a database written before channels had pictures gains the columns and keeps the rows")
    func avatarColumnsMigrate() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("qipao-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("library.db").path
        defer { try? FileManager.default.removeItem(at: directory) }

        var old: OpaquePointer?
        #expect(sqlite3_open(path, &old) == SQLITE_OK)
        sql(old, "CREATE TABLE channel (chat_id INTEGER PRIMARY KEY, username TEXT NOT NULL,"
            + " title TEXT NOT NULL, is_indexed INTEGER NOT NULL DEFAULT 0)")
        sql(old, "INSERT INTO channel VALUES (-1002, 'vn', 'VN Music', 1)")
        sqlite3_close(old)

        let store = LibraryStore(path: path)
        defer { store.close() }
        #expect(store.channels() == [StoreChannel(chatId: -1002, username: "vn",
                                                  title: "VN Music", isIndexed: true)])
        store.setChannelAvatar(chatId: -1002, fileId: 9, uniqueId: "AAA=", path: "/tmp/a.jpg")
        let row = try #require(store.channels().first)
        #expect(row.avatarFileId == 9)
        #expect(row.avatarPath == "/tmp/a.jpg")
    }

    @Test("the library reads newest first, the way a chat does")
    func tracksComeBackNewestFirst() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [
            track("old", date: 1_000), track("new", date: 2_000), track("mid", date: 1_500)
        ])
        #expect(store.tracks().map { $0.uniqueId } == ["new", "mid", "old"])
    }

    @Test("the same file id twice in two channels is stored once")
    func dedupesByUniqueId() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("dup")])
        store.appendTracks([track("dup", chatId: -2, title: "Bài khác")])
        #expect(store.trackCount() == 1)
        #expect(store.track(uniqueId: "dup")?.title == "Bài khác")
    }

    @Test("a full page replaces the page before it")
    func replaceClearsTheChannel() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a"), track("b")])
        store.replaceTracks(chatId: -1, tracks: [track("b"), track("c")])
        #expect(store.tracks(chatId: -1).map { $0.uniqueId }.sorted() == ["b", "c"])
    }

    @Test("where the file landed is written back onto the row")
    func localPathIsRemembered() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        #expect(store.downloadedCount() == 0)
        store.setLocalPath("/tmp/a.mp3", uniqueId: "a")
        #expect(store.track(uniqueId: "a")?.localPath == "/tmp/a.mp3")
        #expect(store.downloadedCount() == 1)
        store.setLocalPath(nil, uniqueId: "a")
        #expect(store.track(uniqueId: "a")?.localPath == nil)
    }

    @Test("the offline total counts the files on the phone, not the library")
    func downloadedBytesFollowsLocalPaths() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a"), track("b"), track("c")])
        #expect(store.downloadedBytes() == 0)
        store.setLocalPath("/tmp/a.mp3", uniqueId: "a")
        store.setLocalPath("/tmp/b.mp3", uniqueId: "b")
        #expect(store.downloadedBytes() == 10_000_000)
        store.setLocalPath(nil, uniqueId: "a")
        #expect(store.downloadedBytes() == 5_000_000)
    }

    @Test("a page that repeats a song keeps the file already on the phone")
    func rereadingKeepsTheDownload() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.appendTracks([track("a")])
        store.setLocalPath("/tmp/a.mp3", uniqueId: "a")
        // 验证重复扫描未携带本地路径的同一曲目时仍保留既有离线文件路径
        store.appendTracks([track("a")])
        #expect(store.track(uniqueId: "a")?.localPath == "/tmp/a.mp3")
        #expect(store.downloadedCount() == 1)
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        #expect(store.track(uniqueId: "a")?.localPath == "/tmp/a.mp3")
    }

    @Test("a re-read with no thumbnail keeps the one already stored")
    func rereadingKeepsTheArtwork() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        var row = track("a")
        row.miniArtwork = Data([0xff, 0xd8, 0x01])
        store.appendTracks([row])
        store.appendTracks([track("a")])
        #expect(store.track(uniqueId: "a")?.miniArtwork == Data([0xff, 0xd8, 0x01]))
    }

    @Test("an empty page clears its channel")
    func emptyPageClearsTheChannel() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a"), track("b")])
        store.replaceTracks(chatId: -1, tracks: [])
        #expect(store.tracks(chatId: -1).isEmpty)
        #expect(store.trackCount() == 0)
    }

    @Test("the cover's own id and the inline artwork survive the round trip")
    func artworkColumns() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        var row = track("a")
        row.miniArtwork = Data([0xff, 0xd8, 0x01])
        row.coverUniqueId = "AQADFR4AAn3M-VZy"
        store.replaceTracks(chatId: -1, tracks: [row])
        let read = try #require(store.track(uniqueId: "a"))
        #expect(read.coverFileId == 20)
        #expect(read.coverUniqueId == "AQADFR4AAn3M-VZy")
        #expect(read.miniArtwork == Data([0xff, 0xd8, 0x01]))
    }

    @Test("a re-read that names no cover keeps the name already stored")
    func rereadingKeepsTheCoverName() throws {
        // 验证未携带封面标识的增量扫描不会抹除已保存的封面唯一标识
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        var row = track("a")
        row.coverUniqueId = "AQADFR4AAn3M-VZy"
        store.replaceTracks(chatId: -1, tracks: [row])
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        #expect(store.track(uniqueId: "a")?.coverUniqueId == "AQADFR4AAn3M-VZy")
    }

    @Test("a length the app measured outlives the walk that never had one")
    func measuredDurationSurvivesTheWalk() throws {
        // 验证无时长字段的文档曲目重扫不会覆盖本地已测得的真实时长
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.appendTracks([track("a", duration: nil)])
        store.setDuration(212, uniqueId: "a")
        #expect(store.track(uniqueId: "a")?.duration == 212)
        store.appendTracks([track("a", duration: nil)])
        #expect(store.track(uniqueId: "a")?.duration == 212)
        // 验证服务端明确下发新时长时以服务端权威时长为准更新记录
        store.appendTracks([track("a", duration: 180)])
        #expect(store.track(uniqueId: "a")?.duration == 180)
    }

    @Test("the songs worth timing are the ones the phone has")
    func onlyFilesOnTheDeviceAreMeasured() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.appendTracks([
            track("untimed", duration: nil, localPath: "/tmp/untimed.m4a"),
            track("remote", duration: nil),
            track("known", localPath: "/tmp/known.mp3")
        ])
        #expect(store.unmeasuredTracks().map(\.uniqueId) == ["untimed"])
    }

    @Test("a heart on, then off, then on again")
    func favoriteToggles() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        #expect(store.toggleFavorite(uniqueId: "a", segment: nil) == true)
        #expect(store.isFavorite("a"))
        #expect(store.favorites().count == 1)
        #expect(store.favorites().first?.segment == nil)
        #expect(store.toggleFavorite(uniqueId: "a", segment: nil) == false)
        #expect(!store.isFavorite("a"))
        #expect(store.favorites().isEmpty)
    }

    @Test("a heart can hold three minutes of a one-hour set")
    func favoriteSegmentRoundTrips() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        #expect(store.toggleFavorite(uniqueId: "a", segment: 72...100))
        #expect(store.favoriteSegment("a") == 72...100)
        #expect(store.favorites().first?.segment == 72...100)
    }

    @Test("a whole favourite can be narrowed to a slice without losing the heart")
    func settingASegmentOnAnExistingFavourite() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        store.toggleFavorite(uniqueId: "a", segment: nil)
        #expect(store.setFavoriteSegment(10...20, uniqueId: "a"))
        #expect(store.isFavorite("a"))
        #expect(store.favoriteSegment("a") == 10...20)
    }

    @Test("a favourite whose song is gone is not a favourite at all")
    func favouritesJoinTheTrack() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a"), track("b")])
        store.toggleFavorite(uniqueId: "a", segment: nil)
        store.replaceTracks(chatId: -1, tracks: [track("b")])
        #expect(store.isFavorite("a"), "the heart is still pressed")
        #expect(store.favorites().isEmpty, "but there is nothing left to play")
    }

    @Test("a playlist name has to be new and not blank")
    func playlistNames() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        #expect(store.createPlaylist(name: "Chạy bộ")?.name == "Chạy bộ")
        #expect(store.createPlaylist(name: "Chạy bộ") == nil, "a duplicate name")
        #expect(store.createPlaylist(name: "   ") == nil)
        #expect(store.playlists().count == 1)
    }

    @Test("songs keep the order they were added in")
    func playlistOrder() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a"), track("b"), track("c")])
        let playlist = try #require(store.createPlaylist(name: "P"))
        #expect(store.add(track: track("c"), to: playlist.id))
        #expect(store.add(track: track("a"), to: playlist.id))
        #expect(store.add(track: track("b"), to: playlist.id))
        #expect(store.playlistTracks(playlistId: playlist.id).map { $0.uniqueId } == ["c", "a", "b"])
        #expect(store.playlists().first?.trackCount == 3)
    }

    @Test("adding the same song twice does not double it")
    func playlistDedupes() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        let playlist = try #require(store.createPlaylist(name: "P"))
        #expect(store.add(track: track("a"), to: playlist.id))
        #expect(!store.add(track: track("a"), to: playlist.id))
        #expect(store.playlistTracks(playlistId: playlist.id).count == 1)
        #expect(store.playlists(containing: "a") == [playlist.id])
    }

    @Test("taking a song out of one list leaves the other lists alone")
    func removeFromOnePlaylist() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a"), track("b")])
        let first = try #require(store.createPlaylist(name: "P1"))
        let second = try #require(store.createPlaylist(name: "P2"))
        store.add(track: track("a"), to: first.id)
        store.add(track: track("a"), to: second.id)
        store.removeTrack(uniqueId: "a", from: first.id)
        #expect(store.playlistTracks(playlistId: first.id).isEmpty)
        #expect(store.playlistTracks(playlistId: second.id).count == 1)
        #expect(store.playlists(containing: "a") == [second.id])
    }

    @Test("deleting a list does not delete the song it held")
    func deletePlaylistKeepsTracks() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        let playlist = try #require(store.createPlaylist(name: "P"))
        store.add(track: track("a"), to: playlist.id)
        store.deletePlaylist(id: playlist.id)
        #expect(store.playlists().isEmpty)
        #expect(store.playlistTracks(playlistId: playlist.id).isEmpty)
        #expect(store.track(uniqueId: "a") != nil)
    }

    @Test("renaming a list keeps its songs")
    func renamePlaylist() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        let playlist = try #require(store.createPlaylist(name: "Old"))
        store.add(track: track("a"), to: playlist.id)
        #expect(store.renamePlaylist(id: playlist.id, name: "New"))
        #expect(!store.renamePlaylist(id: playlist.id, name: "  "))
        #expect(store.playlists().first?.name == "New")
        #expect(store.playlistTracks(playlistId: playlist.id).count == 1)
    }

    @Test("a list can be given a picture of its own, and take it back off")
    func playlistCoverRoundTrips() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        let playlist = try #require(store.createPlaylist(name: "Chạy bộ"))
        #expect(store.playlists().first?.coverPath == nil)
        #expect(store.setPlaylistCover(id: playlist.id, path: "/tmp/cover.jpg"))
        #expect(store.playlistCoverPath(id: playlist.id) == "/tmp/cover.jpg")
        #expect(store.playlists().first?.coverPath == "/tmp/cover.jpg")
        #expect(store.setPlaylistCover(id: playlist.id, path: nil))
        #expect(store.playlistCoverPath(id: playlist.id) == nil)
        #expect(store.playlists().first?.coverPath == nil)
    }

    /// 验证未包含歌单封面列的早期版本数据库在打开时自动补齐新列
    @Test("a library from the build before list covers still opens, and gains the column")
    func oldDatabaseGainsTheCoverColumn() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("qipao-legacy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("library.db").path
        var legacy: OpaquePointer?
        try #require(sqlite3_open(path, &legacy) == SQLITE_OK)
        sqlite3_exec(legacy, "CREATE TABLE playlist (id INTEGER PRIMARY KEY AUTOINCREMENT,"
            + " name TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL)", nil, nil, nil)
        sqlite3_exec(legacy, "INSERT INTO playlist (name, created_at) VALUES ('Cũ', 1)", nil, nil, nil)
        sqlite3_exec(legacy, "PRAGMA user_version = 1", nil, nil, nil)
        sqlite3_close(legacy)

        let store = LibraryStore(path: path)
        defer { store.close() }
        let list = try #require(store.playlists().first)
        #expect(list.name == "Cũ")
        #expect(list.coverPath == nil, "the column is there, and empty")
        #expect(store.setPlaylistCover(id: list.id, path: "/tmp/cover.jpg"))
        #expect(store.playlistCoverPath(id: list.id) == "/tmp/cover.jpg")
    }

    @Test("a channel that goes away takes its songs and their hearts with it")
    func removeChannelCleansUp() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "A"))
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        store.toggleFavorite(uniqueId: "a", segment: nil)
        store.removeChannel(chatId: -1)
        #expect(store.channels().isEmpty)
        #expect(store.tracks().isEmpty)
        #expect(!store.isFavorite("a"))
    }

    @Test("a file the user brought is a list of its own, and a walk cannot touch it")
    func localRowsAreTheOnesNobodyPosted() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1001, username: "a", title: "A"))
        store.appendTracks([track("a"),
                            track("h", chatId: 0, localPath: "/tmp/h.mp3")])
        #expect(store.localTracks().map(\.uniqueId) == ["h"])
        #expect(store.track(uniqueId: "h")?.isLocal == true)
        #expect(store.track(uniqueId: "a")?.isLocal == false)

        // 验证清空频道曲目时仅移除该频道记录而完整保留用户本地导入音频
        store.replaceTracks(chatId: -1001, tracks: [])
        #expect(store.tracks().map(\.uniqueId) == ["h"])

        store.toggleFavorite(uniqueId: "h", segment: nil)
        store.removeTrack(uniqueId: "h")
        #expect(store.localTracks().isEmpty)
        #expect(!store.isFavorite("h"), "a heart on a row whose file is gone never plays again")
    }

    @Test("a logout empties the library but not the file it lives in")
    func wipeLeavesTheDatabaseOpen() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        store.save(channel: StoreChannel(chatId: -1, username: "a", title: "A"))
        store.replaceTracks(chatId: -1, tracks: [track("a")])
        store.toggleFavorite(uniqueId: "a", segment: nil)
        let playlist = try #require(store.createPlaylist(name: "P"))
        store.add(track: track("a"), to: playlist.id)
        store.wipeLibrary()
        #expect(store.channels().isEmpty)
        #expect(store.tracks().isEmpty)
        #expect(store.favorites().isEmpty)
        #expect(store.playlists().isEmpty)
        #expect(store.createPlaylist(name: "Sau khi đăng xuất") != nil, "the tables are still there")
    }

    /// 验证登出删除数据库文件并重新初始化后旧曲目数据页零残留且表结构重建完好
    @Test("throwing the database away and reopening leaves no trace of what was in it")
    func reopenReplacesTheFile() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("library.db")
        store.appendTracks((0..<200).map { track("song-\($0)") })
        #expect(store.trackCount() == 200)

        // 关闭连接以触发预写日志完整合并落盘，确保关闭前文件中确实包含写入记录
        store.close()
        let written = try Data(contentsOf: file)
        #expect(written.contains(Array("song-7.mp3".utf8)), "the library is in the file to begin with")

        try FileManager.default.removeItem(at: file)
        store.reopen()
        #expect(store.trackCount() == 0)
        let after = try Data(contentsOf: file)
        #expect(!after.contains(Array("song-7.mp3".utf8)), "no page of it survived")
        #expect(store.createPlaylist(name: "Sau khi đăng xuất") != nil, "the schema came back with it")
    }
    @Test("a database that cannot be read says so instead of looking empty")
    func brokenFile() throws {
        let directory = try #require(
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ).appendingPathComponent("QipaoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 写入非数据库格式的损坏字节以模拟磁盘写满或同步截断故障
        let file = directory.appendingPathComponent("library.db")
        try Data("this is not a database".utf8).write(to: file)

        let store = LibraryStore(path: file.path)
        defer { store.close() }

        // 验证损坏文件打开失败时明确暴露可读错误信息而非伪装为空资料库
        #expect(store.trackCount() == 0)
        #expect(store.failure != nil, "\(String(describing: store.failure))")
    }

    @Test("a store that opens cleanly reports no failure")
    func healthyFile() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }
        #expect(store.failure == nil)
        #expect(store.createPlaylist(name: "Sạch") != nil)
        #expect(store.failure == nil)
    }

    @Test("batch favorite reconciliation, chunked track lookup, and local path clearing work atomically")
    func batchReconciliationAndChunkedLookup() throws {
        let (store, directory) = try makeStore()
        defer { store.close(); try? FileManager.default.removeItem(at: directory) }

        let initialTracks = (0..<600).map { idx in
            var row = track("song-\(idx)")
            row.localPath = idx < 10 ? "/tmp/song-\(idx).flac" : nil
            return row
        }
        store.reconcileCloudFavorites(
            tracks: initialTracks,
            addFavorites: initialTracks.prefix(500).enumerated().map { ($0.element.uniqueId, Int64(10_000 - $0.offset)) },
            removeFavoriteIDs: []
        )
        #expect(store.trackCount() == 600)
        #expect(store.favoriteIDs().count == 500)
        #expect(store.favorites().count == 500)

        let queriedIDs = (0..<520).map { "song-\($0)" } + ["missing-id", "song-0"]
        let lookedUp = store.tracks(uniqueIds: queriedIDs)
        #expect(lookedUp.count == 520)

        store.reconcileCloudFavorites(
            tracks: [track("song-599")],
            addFavorites: [(uniqueId: "song-599", createdAt: 20_000)],
            removeFavoriteIDs: ["song-0", "song-1"]
        )
        let favIDsAfter = store.favoriteIDs()
        #expect(favIDsAfter.count == 499)
        #expect(!favIDsAfter.contains("song-0"))
        #expect(!favIDsAfter.contains("song-1"))
        #expect(favIDsAfter.contains("song-599"))

        store.setFavorite(true, uniqueId: "song-0", at: 30_000)
        store.setFavorite(true, uniqueId: "song-0", at: 30_001)
        #expect(store.isFavorite("song-0"))
        store.setFavorite(false, uniqueId: "song-0")
        #expect(!store.isFavorite("song-0"))

        store.clearLocalPaths(uniqueIds: (0..<5).map { "song-\($0)" })
        #expect(store.downloadedCount() == 5)
    }
}

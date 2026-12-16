import Foundation
import SQLite3

// 音乐来源频道记录模型
public struct StoreChannel: Equatable, Sendable, Identifiable {
    public var id: Int64 { chatId }
    public var chatId: Int64
    public var username: String
    public var title: String
    // 是否纳入本地资料库索引
    public var isIndexed: Bool
    // 频道头像文件编号
    public var avatarFileId: Int?
    // 频道头像稳定唯一标识
    public var avatarUniqueId: String?
    // 本地已缓存的频道头像路径
    public var avatarPath: String?

    public init(chatId: Int64, username: String, title: String, isIndexed: Bool = false,
                avatarFileId: Int? = nil, avatarUniqueId: String? = nil,
                avatarPath: String? = nil) {
        self.chatId = chatId
        self.username = username
        self.title = title
        self.isIndexed = isIndexed
        self.avatarFileId = avatarFileId
        self.avatarUniqueId = avatarUniqueId
        self.avatarPath = avatarPath
    }
}

// 本地持久化的可播放曲目快照模型
public struct StoreTrack: Equatable, Sendable, Identifiable {
    public var id: String { uniqueId }
    public var uniqueId: String
    // 来源会话编号，零表示用户本地导入音频
    public var chatId: Int64
    public var messageId: Int64
    public var fileId: Int
    public var coverFileId: Int?
    public var title: String
    public var performer: String
    public var fileName: String
    public var duration: Int?
    public var size: Int64
    public var date: Int64
    public var localPath: String?
    public var miniArtwork: Data?
    // 封面图片稳定唯一标识或链接
    public var coverUniqueId: String?
    // 媒体容器类型与扩展元数据描述串
    public var mimeType: String

    public init(uniqueId: String, chatId: Int64, messageId: Int64, fileId: Int,
                coverFileId: Int? = nil, title: String, performer: String, fileName: String,
                duration: Int?, size: Int64, date: Int64, localPath: String? = nil,
                miniArtwork: Data? = nil, coverUniqueId: String? = nil, mimeType: String = "") {
        self.uniqueId = uniqueId
        self.chatId = chatId
        self.messageId = messageId
        self.fileId = fileId
        self.coverFileId = coverFileId
        self.title = title
        self.performer = performer
        self.fileName = fileName
        self.duration = duration
        self.size = size
        self.date = date
        self.localPath = localPath
        self.miniArtwork = miniArtwork
        self.coverUniqueId = coverUniqueId
        self.mimeType = mimeType
    }

    // 判断是否为用户手动导入的本地音频文件
    public var isLocal: Bool { chatId == 0 }
}

// 用户自建本地歌单模型
public struct StoredPlaylist: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var name: String
    public var createdAt: Int64
    public var trackCount: Int
    // 用户自定义歌单封面本地路径，为空时回退至首曲封面
    public var coverPath: String?

    public init(id: Int64, name: String, createdAt: Int64, trackCount: Int = 0,
                coverPath: String? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.trackCount = trackCount
        self.coverPath = coverPath
    }
}

// 用户红心收藏曲目及可选选段模型
public struct StoredFavorite: Equatable, Sendable, Identifiable {
    public var id: String { track.uniqueId }
    public var track: StoreTrack
    // 收藏选段起始秒数，为空表示整首歌曲
    public var start: Int?
    public var end: Int?
    public var createdAt: Int64

    public init(track: StoreTrack, start: Int?, end: Int?, createdAt: Int64) {
        self.track = track
        self.start = start
        self.end = end
        self.createdAt = createdAt
    }

    public var segment: ClosedRange<Int>? {
        guard let start, let end, end > start else { return nil }
        return start...end
    }
}

// 基于单锁、预编译语句缓存与覆盖索引的轻量级本地音乐资料库存储
public final class LibraryStore: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case cannotOpen(String)
        case statement(String)
    }

    // 单次聚合读取的资料库标量统计快照
    public struct SummaryStats: Equatable, Sendable {
        public let trackCount: Int
        public let downloadedCount: Int
        public let downloadedBytes: Int64
        public let songsHeardCount: Int
        public let totalListenTime: Int
    }

    // 数据库结构版本号
    private static let schemaVersion = 7
    private static let maxCachedStatements = 32

    private let lock = NSLock()
    private var handle: OpaquePointer?
    private var statementCache: [String: OpaquePointer] = [:]
    private let path: String

    // 最近一次数据库打开或预处理失败的可读错误信息
    public private(set) var failure: String?

    // 打开或创建指定路径下的本地数据库
    public init(path: String) {
        self.path = path
        open()
    }

    deinit {
        close()
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        finalizeCachedStatementsLocked()
        if let handle { sqlite3_close_v2(handle) }
        handle = nil
    }

    // 关闭并重新初始化数据库句柄以支持登出清理后重建空表
    public func reopen() {
        lock.lock()
        defer { lock.unlock() }
        finalizeCachedStatementsLocked()
        if let handle { sqlite3_close_v2(handle) }
        handle = nil
        open()
    }

    private func finalizeCachedStatementsLocked() {
        for (_, stmt) in statementCache {
            sqlite3_finalize(stmt)
        }
        statementCache.removeAll(keepingCapacity: false)
    }

    // 调用方需持有锁，负责初始化连接、页面缓存与表结构索引
    private func open() {
        var opened: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &opened, flags, nil) == SQLITE_OK, let opened else {
            handle = nil
            let text = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "no handle"
            failure = QipaoL10n.s("无法打开本地音乐资料库：\(text)")
            return
        }
        handle = opened
        sqlite3_busy_timeout(opened, 2000)
        // 清空进程级历史建表错误缓冲后执行当前连接初始化
        _ = drainSchemaProblems()
        Self.configure(opened)
        Self.createSchema(opened)
        // 若表结构校验或创建失败则记录可读错误提示
        if let problem = drainSchemaProblems().first {
            failure = QipaoL10n.s("无法初始化本地资料库结构：\(problem)")
        }
    }

    private static func configure(_ handle: OpaquePointer) {
        sqlRun(handle, "PRAGMA journal_mode = WAL")
        sqlRun(handle, "PRAGMA synchronous = NORMAL")
        sqlRun(handle, "PRAGMA temp_store = MEMORY")
        sqlRun(handle, "PRAGMA cache_size = -4096")
        sqlRun(handle, "PRAGMA foreign_keys = ON")
    }

    private static func createSchema(_ handle: OpaquePointer) {
        sqlRun(handle, """
        CREATE TABLE IF NOT EXISTS channel (
            chat_id INTEGER PRIMARY KEY,
            username TEXT NOT NULL,
            title TEXT NOT NULL,
            is_indexed INTEGER NOT NULL DEFAULT 0,
            avatar_file_id INTEGER,
            avatar_unique_id TEXT,
            avatar_path TEXT
        )
        """)
        renameSelectedColumn(handle)
        sqlRun(handle, """
        CREATE TABLE IF NOT EXISTS track (
            unique_id TEXT PRIMARY KEY,
            chat_id INTEGER NOT NULL,
            message_id INTEGER NOT NULL,
            file_id INTEGER NOT NULL,
            cover_file_id INTEGER,
            title TEXT NOT NULL,
            performer TEXT NOT NULL,
            file_name TEXT NOT NULL,
            duration INTEGER,
            size INTEGER NOT NULL,
            date INTEGER NOT NULL,
            local_path TEXT,
            mini_artwork BLOB,
            cover_unique_id TEXT,
            mime_type TEXT NOT NULL DEFAULT '',
            in_cloud INTEGER NOT NULL DEFAULT 0
        )
        """)
        sqlRun(handle, """
        CREATE TABLE IF NOT EXISTS favorite (
            unique_id TEXT PRIMARY KEY,
            start_seconds INTEGER,
            end_seconds INTEGER,
            created_at INTEGER NOT NULL
        )
        """)
        sqlRun(handle, """
        CREATE TABLE IF NOT EXISTS playlist (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE,
            created_at INTEGER NOT NULL,
            cover_path TEXT
        )
        """)
        addMissingColumn(handle)
        sqlRun(handle, """
        CREATE TABLE IF NOT EXISTS playlist_track (
            playlist_id INTEGER NOT NULL,
            unique_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            added_at INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, unique_id),
            FOREIGN KEY (playlist_id) REFERENCES playlist (id) ON DELETE CASCADE
        )
        """)
        // 建立高频读写与排序过滤所需的局部索引与复合索引
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS track_chat ON track (chat_id, date DESC)")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS track_date ON track (date DESC, message_id DESC)")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS track_last_played ON track (last_played_at DESC) WHERE last_played_at IS NOT NULL")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS track_play_count ON track (play_count DESC) WHERE play_count > 0")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS track_local_path ON track (local_path) WHERE local_path IS NOT NULL")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS track_in_cloud ON track (in_cloud, date DESC, message_id DESC) WHERE in_cloud = 1")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS favorite_created ON favorite (created_at DESC)")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS playlist_track_pos ON playlist_track (playlist_id, position)")
        sqlRun(handle, "CREATE INDEX IF NOT EXISTS playlist_track_uid ON playlist_track (unique_id)")
        sqlRun(handle, "PRAGMA user_version = \(Self.schemaVersion)")
    }

    // 按实际列探测结果补齐旧版数据库缺失字段
    private static func addMissingColumn(_ handle: OpaquePointer) {
        if !hasColumn(handle, table: "playlist", column: "cover_path") {
            sqlRun(handle, "ALTER TABLE playlist ADD COLUMN cover_path TEXT")
        }
        if !hasColumn(handle, table: "track", column: "cover_unique_id") {
            sqlRun(handle, "ALTER TABLE track ADD COLUMN cover_unique_id TEXT")
        }
        if !hasColumn(handle, table: "channel", column: "avatar_file_id") {
            sqlRun(handle, "ALTER TABLE channel ADD COLUMN avatar_file_id INTEGER")
        }
        if !hasColumn(handle, table: "channel", column: "avatar_unique_id") {
            sqlRun(handle, "ALTER TABLE channel ADD COLUMN avatar_unique_id TEXT")
        }
        if !hasColumn(handle, table: "channel", column: "avatar_path") {
            sqlRun(handle, "ALTER TABLE channel ADD COLUMN avatar_path TEXT")
        }
        if !hasColumn(handle, table: "track", column: "mime_type") {
            // 补齐媒体容器类型与扩展标记列
            sqlRun(handle, "ALTER TABLE track ADD COLUMN mime_type TEXT NOT NULL DEFAULT ''")
        }
        if !hasColumn(handle, table: "track", column: "last_played_at") {
            // 补齐最近播放时间戳列以驱动历史排序与缓存淘汰
            sqlRun(handle, "ALTER TABLE track ADD COLUMN last_played_at INTEGER")
        }
        if !hasColumn(handle, table: "track", column: "in_cloud") {
            // 补齐云端收藏夹归属标记列
            sqlRun(handle, "ALTER TABLE track ADD COLUMN in_cloud INTEGER NOT NULL DEFAULT 0")
        }
        if !hasColumn(handle, table: "track", column: "play_count") {
            // 补齐累计播放次数列以支持听歌排行统计
            sqlRun(handle, "ALTER TABLE track ADD COLUMN play_count INTEGER NOT NULL DEFAULT 0")
        }
        if !hasColumn(handle, table: "track", column: "first_played_at") {
            // 补齐首次播放时间戳列以支持近七日排行筛选
            sqlRun(handle, "ALTER TABLE track ADD COLUMN first_played_at INTEGER")
        }
    }

    // 将旧版单选频道字段平滑迁移为多频道索引标记列
    private static func renameSelectedColumn(_ handle: OpaquePointer) {
        guard !hasColumn(handle, table: "channel", tableColumn: "is_indexed"),
              hasColumn(handle, table: "channel", tableColumn: "is_selected")
        else { return }
        sqlRun(handle, "ALTER TABLE channel RENAME COLUMN is_selected TO is_indexed")
    }

    // 查询数据表元数据以判断指定列名是否已存在
    private static func hasColumn(_ handle: OpaquePointer, table: String,
                                  column: String) -> Bool {
        hasColumn(handle, table: table, tableColumn: column)
    }

    private static func hasColumn(_ handle: OpaquePointer, table: String,
                                  tableColumn: String) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "PRAGMA table_info(\(table))", -1, &statement, nil)
                == SQLITE_OK, let statement else { return false }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW, let pointer = sqlite3_column_text(statement, 1) {
            if String(cString: pointer) == tableColumn { return true }
        }
        return false
    }

    // MARK: - 频道读写

    public func channels() -> [StoreChannel] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
        SELECT chat_id, username, title, is_indexed, avatar_file_id, avatar_unique_id, avatar_path
        FROM channel ORDER BY title COLLATE NOCASE
        """
        return withPrepared(sql) { statement in
            var rows: [StoreChannel] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                rows.append(StoreChannel(
                    chatId: sqlite3_column_int64(statement, 0),
                    username: Self.text(statement, 1),
                    title: Self.text(statement, 2),
                    isIndexed: sqlite3_column_int(statement, 3) != 0,
                    avatarFileId: Self.optionalInt(statement, 4),
                    avatarUniqueId: Self.optionalText(statement, 5),
                    avatarPath: Self.optionalText(statement, 6)
                ))
            }
            return rows
        } ?? []
    }

    // 插入或更新频道元数据并保留已有头像路径与索引开关
    @discardableResult
    public func save(channel: StoreChannel) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            INSERT INTO channel (chat_id, username, title, is_indexed,
                                 avatar_file_id, avatar_unique_id, avatar_path)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (chat_id) DO UPDATE
            SET username = excluded.username, title = excluded.title,
                avatar_file_id = COALESCE(excluded.avatar_file_id, channel.avatar_file_id),
                avatar_unique_id = COALESCE(excluded.avatar_unique_id, channel.avatar_unique_id),
                avatar_path = COALESCE(excluded.avatar_path, channel.avatar_path)
            """
        return withPrepared(sql) { statement in
            sqlite3_bind_int64(statement, 1, channel.chatId)
            sqlite3_bind_text(statement, 2, channel.username, -1, Self.transient)
            sqlite3_bind_text(statement, 3, channel.title, -1, Self.transient)
            sqlite3_bind_int(statement, 4, channel.isIndexed ? 1 : 0)
            Self.bindOptional(statement, 5, channel.avatarFileId.map(Int64.init))
            Self.bindOptional(statement, 6, channel.avatarUniqueId)
            Self.bindOptional(statement, 7, channel.avatarPath)
            return sqlite3_step(statement) == SQLITE_DONE
        } ?? false
    }

    // 增量更新频道头像字段，空参数不会覆盖已保存的数据
    @discardableResult
    public func setChannelAvatar(chatId: Int64, fileId: Int?, uniqueId: String?,
                                 path: String?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            UPDATE channel
            SET avatar_file_id = COALESCE(?, avatar_file_id),
                avatar_unique_id = COALESCE(?, avatar_unique_id),
                avatar_path = COALESCE(?, avatar_path)
            WHERE chat_id = ?
            """
        return withPrepared(sql) { statement in
            Self.bindOptional(statement, 1, fileId.map(Int64.init))
            Self.bindOptional(statement, 2, uniqueId)
            Self.bindOptional(statement, 3, path)
            sqlite3_bind_int64(statement, 4, chatId)
            return sqlite3_step(statement) == SQLITE_DONE
        } ?? false
    }

    // 切换指定频道是否纳入本地索引
    public func setChannel(chatId: Int64, indexed: Bool) {
        lock.lock()
        defer { lock.unlock() }
        _ = withPrepared("UPDATE channel SET is_indexed = ? WHERE chat_id = ?") { statement in
            sqlite3_bind_int(statement, 1, indexed ? 1 : 0)
            sqlite3_bind_int64(statement, 2, chatId)
            sqlite3_step(statement)
        }
    }

    public func removeChannel(chatId: Int64) {
        lock.lock()
        defer { lock.unlock() }
        // 在同一事务内移除频道及其关联的曲目、红心与歌单映射
        sqlRun(handle, "BEGIN")
        let owned = "(SELECT unique_id FROM track WHERE chat_id = \(chatId))"
        sqlRun(handle, "DELETE FROM favorite WHERE unique_id IN \(owned)")
        sqlRun(handle, "DELETE FROM playlist_track WHERE unique_id IN \(owned)")
        sqlRun(handle, "DELETE FROM track WHERE chat_id = \(chatId)")
        sqlRun(handle, "DELETE FROM channel WHERE chat_id = \(chatId)")
        sqlRun(handle, "COMMIT")
    }

    // MARK: - 曲目读写

    // 整页替换指定频道下的曲目列表并保留已缓存的本地路径
    public func replaceTracks(chatId: Int64, tracks: [StoreTrack]) {
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        _ = withPrepared(Self.upsertTrackSQL) { statement in
            for track in tracks {
                var owned = track
                owned.chatId = chatId
                Self.bind(track: owned, into: statement)
                sqlite3_step(statement)
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
        }
        pruneTracks(chatId: chatId, keeping: tracks.map(\.uniqueId))
        sqlRun(handle, "COMMIT")
    }

    // 单事务复用同一预编译语句批量写入曲目元数据
    public func appendTracks(_ tracks: [StoreTrack]) {
        guard !tracks.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        _ = withPrepared(Self.upsertTrackSQL) { statement in
            for track in tracks {
                Self.bind(track: track, into: statement)
                sqlite3_step(statement)
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
        }
        sqlRun(handle, "COMMIT")
    }

    public func tracks(chatId: Int64? = nil) -> [StoreTrack] {
        lock.lock()
        defer { lock.unlock() }
        let sql = chatId == nil
            ? "SELECT \(Self.columns) FROM track ORDER BY date DESC, message_id DESC"
            : "SELECT \(Self.columns) FROM track WHERE chat_id = ? ORDER BY date DESC, message_id DESC"
        return withPrepared(sql) { statement in
            if let chatId { sqlite3_bind_int64(statement, 1, chatId) }
            var rows: [StoreTrack] = []
            while sqlite3_step(statement) == SQLITE_ROW { rows.append(Self.read(statement)) }
            return rows
        } ?? []
    }

    public func track(uniqueId: String) -> StoreTrack? {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT \(Self.columns) FROM track WHERE unique_id = ?"
        return withPrepared(sql) { statement -> StoreTrack? in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            return sqlite3_step(statement) == SQLITE_ROW ? Self.read(statement) : nil
        } ?? nil
    }

    // 按主键分块批量读取曲目，避免全表扫描 5,000+ 条记录
    public func tracks(uniqueIds: [String]) -> [StoreTrack] {
        guard !uniqueIds.isEmpty else { return [] }
        var seen = Set<String>()
        var deduped: [String] = []
        deduped.reserveCapacity(uniqueIds.count)
        for id in uniqueIds where !id.isEmpty && seen.insert(id).inserted {
            deduped.append(id)
        }
        guard !deduped.isEmpty else { return [] }

        lock.lock()
        defer { lock.unlock() }
        var rows: [StoreTrack] = []
        rows.reserveCapacity(deduped.count)
        let chunkSize = 400
        var offset = 0
        while offset < deduped.count {
            let end = min(offset + chunkSize, deduped.count)
            let chunk = deduped[offset..<end]
            let marks = repeatElement("?", count: chunk.count).joined(separator: ", ")
            if let statement = prepareTransient(
                "SELECT \(Self.columns) FROM track WHERE unique_id IN (\(marks))"
            ) {
                defer { sqlite3_finalize(statement) }
                for (index, key) in chunk.enumerated() {
                    sqlite3_bind_text(statement, Int32(index + 1), key, -1, Self.transient)
                }
                while sqlite3_step(statement) == SQLITE_ROW {
                    rows.append(Self.read(statement))
                }
            }
            offset = end
        }
        return rows
    }

    // 读取用户手动导入的全部本地曲目
    public func localTracks() -> [StoreTrack] {
        tracks(chatId: 0)
    }

    // 参数化删除指定曲目及其收藏和歌单引用
    public func removeTrack(uniqueId: String) {
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        for table in ["favorite", "playlist_track", "track"] {
            let ok = withPrepared("DELETE FROM \(table) WHERE unique_id = ?") { statement in
                sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
                sqlite3_step(statement)
                return true
            } ?? false
            if !ok { break }
        }
        sqlRun(handle, "COMMIT")
    }

    // 记录或清空曲目对应的本地离线文件路径
    public func setLocalPath(_ path: String?, uniqueId: String) {
        lock.lock()
        defer { lock.unlock() }
        _ = withPrepared("UPDATE track SET local_path = ? WHERE unique_id = ?") { statement in
            if let path {
                sqlite3_bind_text(statement, 1, path, -1, Self.transient)
            } else {
                sqlite3_bind_null(statement, 1)
            }
            sqlite3_bind_text(statement, 2, uniqueId, -1, Self.transient)
            sqlite3_step(statement)
        }
    }

    // 单事务批量清空失效或已删除的本地离线文件路径
    public func clearLocalPaths(uniqueIds: [String]) {
        guard !uniqueIds.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        _ = withPrepared("UPDATE track SET local_path = NULL WHERE unique_id = ?") { statement in
            for id in uniqueIds {
                sqlite3_bind_text(statement, 1, id, -1, Self.transient)
                sqlite3_step(statement)
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
        }
        sqlRun(handle, "COMMIT")
    }

    // 保存本地探测到的音频时长秒数
    public func setDuration(_ seconds: Int, uniqueId: String) {
        lock.lock()
        defer { lock.unlock() }
        _ = withPrepared("UPDATE track SET duration = ? WHERE unique_id = ?") { statement in
            sqlite3_bind_int(statement, 1, Int32(seconds))
            sqlite3_bind_text(statement, 2, uniqueId, -1, Self.transient)
            sqlite3_step(statement)
        }
    }

    // 查询尚未记录时长的曲目列表
    public func unmeasuredTracks(onlyOnDevice: Bool = true) -> [StoreTrack] {
        lock.lock()
        defer { lock.unlock() }
        let sql = onlyOnDevice
            ? """
            SELECT \(Self.columns) FROM track
            WHERE duration IS NULL AND local_path IS NOT NULL
            ORDER BY date DESC, message_id DESC
            """
            : "SELECT \(Self.columns) FROM track WHERE duration IS NULL ORDER BY date DESC"
        return withPrepared(sql) { statement in
            var rows: [StoreTrack] = []
            while sqlite3_step(statement) == SQLITE_ROW { rows.append(Self.read(statement)) }
            return rows
        } ?? []
    }

    private func deleteTracks(chatId: Int64) {
        _ = withPrepared("DELETE FROM track WHERE chat_id = ?") { statement in
            sqlite3_bind_int64(statement, 1, chatId)
            sqlite3_step(statement)
        }
    }

    // 参数化清理当前页不再包含的旧曲目记录
    private func pruneTracks(chatId: Int64, keeping uniqueIds: [String]) {
        guard !uniqueIds.isEmpty else {
            deleteTracks(chatId: chatId)
            return
        }
        let marks = repeatElement("?", count: uniqueIds.count).joined(separator: ", ")
        guard let statement = prepareTransient(
            "DELETE FROM track WHERE chat_id = ? AND unique_id NOT IN (\(marks))"
        ) else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, chatId)
        for (offset, key) in uniqueIds.enumerated() {
            sqlite3_bind_text(statement, Int32(2 + offset), key, -1, Self.transient)
        }
        sqlite3_step(statement)
    }

    private static let upsertTrackSQL = """
        INSERT INTO track (\(columns))
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(unique_id) DO UPDATE SET
            chat_id = excluded.chat_id,
            message_id = CASE WHEN track.in_cloud = 1 THEN track.message_id
                              ELSE excluded.message_id END,
            file_id = excluded.file_id,
            cover_file_id = COALESCE(excluded.cover_file_id, track.cover_file_id),
            title = excluded.title,
            performer = excluded.performer,
            file_name = excluded.file_name,
            duration = COALESCE(excluded.duration, track.duration),
            size = excluded.size,
            date = excluded.date,
            local_path = COALESCE(excluded.local_path, track.local_path),
            mini_artwork = COALESCE(excluded.mini_artwork, track.mini_artwork),
            cover_unique_id = COALESCE(excluded.cover_unique_id, track.cover_unique_id),
            mime_type = excluded.mime_type
        """

    // 写入或合并单首曲目并保留已有离线文件与云端消息编号
    private func insert(track: StoreTrack) {
        _ = withPrepared(Self.upsertTrackSQL) { statement in
            Self.bind(track: track, into: statement)
            sqlite3_step(statement)
        }
    }

    // 按固定列序绑定曲目十五个字段至预编译语句
    private static func bind(track: StoreTrack, into statement: OpaquePointer) {
        sqlite3_bind_text(statement, 1, track.uniqueId, -1, transient)
        sqlite3_bind_int64(statement, 2, track.chatId)
        sqlite3_bind_int64(statement, 3, track.messageId)
        sqlite3_bind_int(statement, 4, Int32(track.fileId))
        bindOptional(statement, 5, track.coverFileId.map(Int64.init))
        sqlite3_bind_text(statement, 6, track.title, -1, transient)
        sqlite3_bind_text(statement, 7, track.performer, -1, transient)
        sqlite3_bind_text(statement, 8, track.fileName, -1, transient)
        bindOptional(statement, 9, track.duration.map(Int64.init))
        sqlite3_bind_int64(statement, 10, track.size)
        sqlite3_bind_int64(statement, 11, track.date)
        bindOptional(statement, 12, track.localPath)
        if let artwork = track.miniArtwork {
            _ = artwork.withUnsafeBytes { buffer in
                sqlite3_bind_blob(statement, 13, buffer.baseAddress, Int32(buffer.count), transient)
            }
        } else {
            sqlite3_bind_null(statement, 13)
        }
        bindOptional(statement, 14, track.coverUniqueId)
        sqlite3_bind_text(statement, 15, track.mimeType, -1, transient)
    }

    // MARK: - 红心收藏

    // 切换曲目或选段的红心收藏状态并返回最新收藏结果
    @discardableResult
    public func toggleFavorite(uniqueId: String, segment: ClosedRange<Int>?,
                               at now: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if isFavoriteLocked(uniqueId) {
            removeFavoriteLocked(uniqueId)
            return false
        }
        let sql = "INSERT INTO favorite (unique_id, start_seconds, end_seconds, created_at) VALUES (?, ?, ?, ?)"
        return withPrepared(sql) { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            if let segment {
                sqlite3_bind_int(statement, 2, Int32(segment.lowerBound))
                sqlite3_bind_int(statement, 3, Int32(segment.upperBound))
            } else {
                sqlite3_bind_null(statement, 2)
                sqlite3_bind_null(statement, 3)
            }
            sqlite3_bind_int64(statement, 4, now)
            return sqlite3_step(statement) == SQLITE_DONE
        } ?? false
    }

    public func isFavorite(_ uniqueId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isFavoriteLocked(uniqueId)
    }

    // 查询指定收藏曲目的起止秒数选段
    public func favoriteSegment(_ uniqueId: String) -> ClosedRange<Int>? {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT start_seconds, end_seconds FROM favorite WHERE unique_id = ?"
        return withPrepared(sql) { statement -> ClosedRange<Int>? in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            guard sqlite3_step(statement) == SQLITE_ROW,
                  sqlite3_column_type(statement, 0) != SQLITE_NULL,
                  sqlite3_column_type(statement, 1) != SQLITE_NULL
            else { return nil }
            let start = Int(sqlite3_column_int(statement, 0))
            let end = Int(sqlite3_column_int(statement, 1))
            guard end > start else { return nil }
            return start...end
        } ?? nil
    }

    public func favorites() -> [StoredFavorite] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT f.start_seconds, f.end_seconds, f.created_at, \(Self.aliasedColumns)
            FROM favorite f JOIN track t ON t.unique_id = f.unique_id
            ORDER BY f.created_at DESC
            """
        return withPrepared(sql) { statement in
            var rows: [StoredFavorite] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                let start = sqlite3_column_type(statement, 0) == SQLITE_NULL
                    ? nil : Int(sqlite3_column_int(statement, 0))
                let end = sqlite3_column_type(statement, 1) == SQLITE_NULL
                    ? nil : Int(sqlite3_column_int(statement, 1))
                let created = sqlite3_column_int64(statement, 2)
                let track = Self.read(statement, offset: 3)
                rows.append(StoredFavorite(track: track, start: start, end: end, createdAt: created))
            }
            return rows
        } ?? []
    }

    public func removeFavorite(_ uniqueId: String) {
        lock.lock()
        defer { lock.unlock() }
        removeFavoriteLocked(uniqueId)
    }

    // 仅读取红心主键集合，跳过 track 关联与封面二进制读取
    public func favoriteIDs() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("SELECT unique_id FROM favorite") { statement in
            var ids = Set<String>()
            while sqlite3_step(statement) == SQLITE_ROW {
                ids.insert(Self.text(statement, 0))
            }
            return ids
        } ?? []
    }

    // 幂等设置单首曲目的红心状态，避免双次切换竞争
    public func setFavorite(
        _ isFavorite: Bool,
        uniqueId: String,
        segment: ClosedRange<Int>? = nil,
        at now: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        lock.lock()
        defer { lock.unlock() }
        if !isFavorite {
            removeFavoriteLocked(uniqueId)
            return
        }
        let sql = """
            INSERT INTO favorite (unique_id, start_seconds, end_seconds, created_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT (unique_id) DO UPDATE
            SET start_seconds = COALESCE(excluded.start_seconds, favorite.start_seconds),
                end_seconds = COALESCE(excluded.end_seconds, favorite.end_seconds)
            """
        _ = withPrepared(sql) { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            if let segment {
                sqlite3_bind_int(statement, 2, Int32(segment.lowerBound))
                sqlite3_bind_int(statement, 3, Int32(segment.upperBound))
            } else {
                sqlite3_bind_null(statement, 2)
                sqlite3_bind_null(statement, 3)
            }
            sqlite3_bind_int64(statement, 4, now)
            sqlite3_step(statement)
        }
    }

    // 单事务原子合并云端曲目元数据与红心增删，彻底消除逐行自动提交引发的 WAL 膨胀与主线程卡顿
    public func reconcileCloudFavorites(
        tracks: [StoreTrack],
        addFavorites: [(uniqueId: String, createdAt: Int64)],
        removeFavoriteIDs: [String]
    ) {
        guard !tracks.isEmpty || !addFavorites.isEmpty || !removeFavoriteIDs.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        if !tracks.isEmpty {
            _ = withPrepared(Self.upsertTrackSQL) { statement in
                for track in tracks {
                    Self.bind(track: track, into: statement)
                    sqlite3_step(statement)
                    sqlite3_reset(statement)
                    sqlite3_clear_bindings(statement)
                }
            }
        }
        if !removeFavoriteIDs.isEmpty {
            _ = withPrepared("DELETE FROM favorite WHERE unique_id = ?") { statement in
                for uniqueId in removeFavoriteIDs {
                    sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
                    sqlite3_step(statement)
                    sqlite3_reset(statement)
                    sqlite3_clear_bindings(statement)
                }
            }
        }
        if !addFavorites.isEmpty {
            let sql = """
                INSERT OR IGNORE INTO favorite (unique_id, start_seconds, end_seconds, created_at)
                VALUES (?, NULL, NULL, ?)
                """
            _ = withPrepared(sql) { statement in
                for entry in addFavorites {
                    sqlite3_bind_text(statement, 1, entry.uniqueId, -1, Self.transient)
                    sqlite3_bind_int64(statement, 2, entry.createdAt)
                    sqlite3_step(statement)
                    sqlite3_reset(statement)
                    sqlite3_clear_bindings(statement)
                }
            }
        }
        sqlRun(handle, "COMMIT")
    }

    // 更新已有收藏曲目的选段区间
    @discardableResult
    public func setFavoriteSegment(_ segment: ClosedRange<Int>?, uniqueId: String,
                                   at now: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            INSERT INTO favorite (unique_id, start_seconds, end_seconds, created_at) VALUES (?, ?, ?, ?)
            ON CONFLICT (unique_id) DO UPDATE
            SET start_seconds = excluded.start_seconds, end_seconds = excluded.end_seconds
            """
        return withPrepared(sql) { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            if let segment {
                sqlite3_bind_int(statement, 2, Int32(segment.lowerBound))
                sqlite3_bind_int(statement, 3, Int32(segment.upperBound))
            } else {
                sqlite3_bind_null(statement, 2)
                sqlite3_bind_null(statement, 3)
            }
            sqlite3_bind_int64(statement, 4, now)
            return sqlite3_step(statement) == SQLITE_DONE
        } ?? false
    }

    private func isFavoriteLocked(_ uniqueId: String) -> Bool {
        withPrepared("SELECT 1 FROM favorite WHERE unique_id = ?") { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            return sqlite3_step(statement) == SQLITE_ROW
        } ?? false
    }

    private func removeFavoriteLocked(_ uniqueId: String) {
        _ = withPrepared("DELETE FROM favorite WHERE unique_id = ?") { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            sqlite3_step(statement)
        }
    }

    // MARK: - 本地歌单

    // 创建不重名的本地歌单
    public func createPlaylist(name: String,
                               at now: Int64 = Int64(Date().timeIntervalSince1970)) -> StoredPlaylist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("INSERT INTO playlist (name, created_at) VALUES (?, ?)") { statement -> StoredPlaylist? in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
            sqlite3_bind_int64(statement, 2, now)
            guard sqlite3_step(statement) == SQLITE_DONE else { return nil }
            return StoredPlaylist(id: sqlite3_last_insert_rowid(handle), name: trimmed,
                                  createdAt: now, trackCount: 0)
        } ?? nil
    }

    public func renamePlaylist(id: Int64, name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("UPDATE playlist SET name = ? WHERE id = ?") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
            sqlite3_bind_int64(statement, 2, id)
            return sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(handle) > 0
        } ?? false
    }

    public func deletePlaylist(id: Int64) {
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        _ = withPrepared("DELETE FROM playlist_track WHERE playlist_id = ?") { statement in
            sqlite3_bind_int64(statement, 1, id)
            sqlite3_step(statement)
        }
        _ = withPrepared("DELETE FROM playlist WHERE id = ?") { statement in
            sqlite3_bind_int64(statement, 1, id)
            sqlite3_step(statement)
        }
        sqlRun(handle, "COMMIT")
    }

    public func playlists() -> [StoredPlaylist] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT p.id, p.name, p.created_at,
                   (SELECT COUNT(*) FROM playlist_track pt WHERE pt.playlist_id = p.id),
                   p.cover_path
            FROM playlist p ORDER BY p.created_at
            """
        return withPrepared(sql) { statement in
            var rows: [StoredPlaylist] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                rows.append(StoredPlaylist(
                    id: sqlite3_column_int64(statement, 0),
                    name: Self.text(statement, 1),
                    createdAt: sqlite3_column_int64(statement, 2),
                    trackCount: Int(sqlite3_column_int(statement, 3)),
                    coverPath: sqlite3_column_type(statement, 4) == SQLITE_NULL
                        ? nil : Self.text(statement, 4)
                ))
            }
            return rows
        } ?? []
    }

    // 更新或清空歌单自定义封面路径
    public func setPlaylistCover(id: Int64, path: String?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("UPDATE playlist SET cover_path = ? WHERE id = ?") { statement in
            switch path {
            case let path?:
                sqlite3_bind_text(statement, 1, path, -1, Self.transient)
            case nil:
                sqlite3_bind_null(statement, 1)
            }
            sqlite3_bind_int64(statement, 2, id)
            return sqlite3_step(statement) == SQLITE_DONE
        } ?? false
    }

    // 读取指定歌单已保存的自定义封面路径
    public func playlistCoverPath(id: Int64) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("SELECT cover_path FROM playlist WHERE id = ?") { statement -> String? in
            sqlite3_bind_int64(statement, 1, id)
            guard sqlite3_step(statement) == SQLITE_ROW,
                  sqlite3_column_type(statement, 0) != SQLITE_NULL else { return nil }
            return Self.text(statement, 0)
        } ?? nil
    }

    // 将曲目幂等追加至指定本地歌单末尾
    @discardableResult
    public func add(track: StoreTrack, to playlistId: Int64,
                    at now: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        insert(track: track)
        let sql = """
            INSERT INTO playlist_track (playlist_id, unique_id, position, added_at)
            VALUES (?, ?, (SELECT COALESCE(MAX(position), 0) + 1 FROM playlist_track
                           WHERE playlist_id = ?), ?)
            ON CONFLICT (playlist_id, unique_id) DO NOTHING
            """
        return withPrepared(sql) { statement in
            sqlite3_bind_int64(statement, 1, playlistId)
            sqlite3_bind_text(statement, 2, track.uniqueId, -1, Self.transient)
            sqlite3_bind_int64(statement, 3, playlistId)
            sqlite3_bind_int64(statement, 4, now)
            guard sqlite3_step(statement) == SQLITE_DONE else { return false }
            return sqlite3_changes(handle) > 0
        } ?? false
    }

    public func removeTrack(uniqueId: String, from playlistId: Int64) {
        lock.lock()
        defer { lock.unlock() }
        _ = withPrepared("DELETE FROM playlist_track WHERE playlist_id = ? AND unique_id = ?") { statement in
            sqlite3_bind_int64(statement, 1, playlistId)
            sqlite3_bind_text(statement, 2, uniqueId, -1, Self.transient)
            sqlite3_step(statement)
        }
    }

    public func playlists(containing uniqueId: String) -> [Int64] {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT playlist_id FROM playlist_track WHERE unique_id = ? ORDER BY playlist_id"
        return withPrepared(sql) { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            var ids: [Int64] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                ids.append(sqlite3_column_int64(statement, 0))
            }
            return ids
        } ?? []
    }

    // 按用户排列顺序读取指定歌单内的全部曲目
    public func playlistTracks(playlistId: Int64) -> [StoreTrack] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT \(Self.aliasedColumns)
            FROM playlist_track pt JOIN track t ON t.unique_id = pt.unique_id
            WHERE pt.playlist_id = ?
            ORDER BY pt.position
            """
        return withPrepared(sql) { statement in
            sqlite3_bind_int64(statement, 1, playlistId)
            var rows: [StoreTrack] = []
            while sqlite3_step(statement) == SQLITE_ROW { rows.append(Self.read(statement)) }
            return rows
        } ?? []
    }

    // MARK: - 离线缓存与统计

    // 单锁聚合读取资料库曲目数、离线统计与累计听歌时长
    public func summaryStats() -> SummaryStats {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT COUNT(*),
                   COALESCE(SUM(CASE WHEN local_path IS NOT NULL THEN 1 ELSE 0 END), 0),
                   COALESCE(SUM(CASE WHEN local_path IS NOT NULL THEN size ELSE 0 END), 0),
                   COALESCE(SUM(CASE WHEN play_count > 0 THEN 1 ELSE 0 END), 0),
                   COALESCE(SUM(CASE WHEN play_count > 0 AND duration IS NOT NULL THEN play_count * duration ELSE 0 END), 0)
            FROM track
            """
        return withPrepared(sql) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else {
                return SummaryStats(trackCount: 0, downloadedCount: 0, downloadedBytes: 0, songsHeardCount: 0, totalListenTime: 0)
            }
            return SummaryStats(
                trackCount: Int(sqlite3_column_int(statement, 0)),
                downloadedCount: Int(sqlite3_column_int(statement, 1)),
                downloadedBytes: sqlite3_column_int64(statement, 2),
                songsHeardCount: Int(sqlite3_column_int(statement, 3)),
                totalListenTime: Int(sqlite3_column_int(statement, 4))
            )
        } ?? SummaryStats(trackCount: 0, downloadedCount: 0, downloadedBytes: 0, songsHeardCount: 0, totalListenTime: 0)
    }

    // 统计已保存离线路径的曲目数量
    public func downloadedCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("SELECT COUNT(*) FROM track WHERE local_path IS NOT NULL") { statement in
            sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int(statement, 0)) : 0
        } ?? 0
    }

    // 仅查询包含本地路径的曲目主键与路径对，跳过缩略图二进制列分配
    public func localPaths() -> [(uniqueId: String, path: String)] {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT unique_id, local_path FROM track WHERE local_path IS NOT NULL"
        return withPrepared(sql) { statement in
            var found: [(String, String)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                found.append((Self.text(statement, 0), Self.text(statement, 1)))
            }
            return found
        } ?? []
    }

    // 记录曲目播放时间并递增累计播放次数
    public func markPlayed(_ row: StoreTrack, at seconds: Int64) {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            INSERT INTO track (unique_id, chat_id, message_id, file_id, title, performer,
                               file_name, size, date, last_played_at, play_count, first_played_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
            ON CONFLICT(unique_id) DO UPDATE SET
                last_played_at = excluded.last_played_at,
                play_count = play_count + 1,
                first_played_at = COALESCE(first_played_at, excluded.first_played_at)
            """
        _ = withPrepared(sql) { statement in
            sqlite3_bind_text(statement, 1, row.uniqueId, -1, Self.transient)
            sqlite3_bind_int64(statement, 2, row.chatId)
            sqlite3_bind_int64(statement, 3, row.messageId)
            sqlite3_bind_int(statement, 4, Int32(row.fileId))
            sqlite3_bind_text(statement, 5, row.title, -1, Self.transient)
            sqlite3_bind_text(statement, 6, row.performer, -1, Self.transient)
            sqlite3_bind_text(statement, 7, row.fileName, -1, Self.transient)
            sqlite3_bind_int64(statement, 8, row.size)
            sqlite3_bind_int64(statement, 9, row.date)
            sqlite3_bind_int64(statement, 10, seconds)
            sqlite3_bind_int64(statement, 11, seconds)
            sqlite3_step(statement)
        }
    }

    // 利用局部降序索引读取最近播放曲目列表
    public func recentlyPlayed(limit: Int) -> [StoreTrack] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT \(Self.columns) FROM track
            WHERE last_played_at IS NOT NULL
            ORDER BY last_played_at DESC LIMIT ?
            """
        return withPrepared(sql) { statement in
            sqlite3_bind_int(statement, 1, Int32(limit))
            var rows: [StoreTrack] = []
            rows.reserveCapacity(min(max(limit, 0), 128))
            while sqlite3_step(statement) == SQLITE_ROW { rows.append(Self.read(statement)) }
            return rows
        } ?? []
    }

    public func clearRecentPlayed(uniqueId: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let uniqueId {
            _ = withPrepared("UPDATE track SET last_played_at = NULL WHERE unique_id = ?") { statement in
                sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
                sqlite3_step(statement)
            }
        } else {
            _ = withPrepared("UPDATE track SET last_played_at = NULL WHERE last_played_at IS NOT NULL") { statement in
                sqlite3_step(statement)
            }
        }
    }

    // 读取累计或近七日播放次数最高的曲目排行
    public func topSongs(limit: Int, week: Bool) -> [(StoreTrack, Int)] {
        lock.lock()
        defer { lock.unlock() }
        let whereClause = week
            ? "WHERE play_count > 0 AND first_played_at >= ?"
            : "WHERE play_count > 0"
        let sql = """
            SELECT \(Self.columns), play_count FROM track
            \(whereClause)
            ORDER BY play_count DESC LIMIT ?
            """
        return withPrepared(sql) { statement in
            if week {
                let weekAgo = Int64(Date().timeIntervalSince1970) - 7 * 24 * 60 * 60
                sqlite3_bind_int64(statement, 1, weekAgo)
                sqlite3_bind_int(statement, 2, Int32(limit))
            } else {
                sqlite3_bind_int(statement, 1, Int32(limit))
            }
            var rows: [(StoreTrack, Int)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                let track = Self.read(statement)
                let count = Int(sqlite3_column_int(statement, 15))
                rows.append((track, count))
            }
            return rows
        } ?? []
    }

    // 统计至少播放过一次的不同曲目总数
    public func songsHeardCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("SELECT COUNT(*) FROM track WHERE play_count > 0") { statement in
            sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int(statement, 0)) : 0
        } ?? 0
    }

    // 汇总全部已播放曲目的累计收听总秒数
    public func totalListenTime() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT COALESCE(SUM(play_count * duration), 0) FROM track
            WHERE play_count > 0 AND duration IS NOT NULL
            """
        return withPrepared(sql) { statement in
            sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int(statement, 0)) : 0
        } ?? 0
    }

    // MARK: - 云端曲库标记

    // 批量写入云端曲目并保留原所属会话与本地缓存信息
    public func saveCloud(_ tracks: [StoreTrack]) {
        guard !tracks.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            INSERT INTO track (\(Self.columns), in_cloud)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
            ON CONFLICT(unique_id) DO UPDATE SET
                in_cloud = 1,
                file_id = excluded.file_id,
                message_id = excluded.message_id,
                title = CASE WHEN track.title = '' THEN excluded.title ELSE track.title END,
                duration = COALESCE(excluded.duration, track.duration),
                local_path = COALESCE(excluded.local_path, track.local_path),
                mini_artwork = COALESCE(excluded.mini_artwork, track.mini_artwork),
                cover_file_id = COALESCE(excluded.cover_file_id, track.cover_file_id),
                cover_unique_id = COALESCE(excluded.cover_unique_id, track.cover_unique_id),
                mime_type = CASE WHEN track.mime_type = '' THEN excluded.mime_type
                                 ELSE track.mime_type END
            """
        sqlRun(handle, "BEGIN")
        _ = withPrepared(sql) { statement in
            for track in tracks {
                Self.bind(track: track, into: statement)
                sqlite3_step(statement)
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
        }
        sqlRun(handle, "COMMIT")
    }

    // 按日期倒序读取带有云端标记的曲目列表
    public func cloudTracks() -> [StoreTrack] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
            SELECT \(Self.columns) FROM track WHERE in_cloud = 1
            ORDER BY date DESC, message_id DESC
            """
        return withPrepared(sql) { statement in
            var rows: [StoreTrack] = []
            while sqlite3_step(statement) == SQLITE_ROW { rows.append(Self.read(statement)) }
            return rows
        } ?? []
    }

    // 判断指定曲目是否已带有云端收藏标记
    public func isInCloud(uniqueId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return withPrepared("SELECT 1 FROM track WHERE unique_id = ? AND in_cloud = 1") { statement in
            sqlite3_bind_text(statement, 1, uniqueId, -1, Self.transient)
            return sqlite3_step(statement) == SQLITE_ROW
        } ?? false
    }

    // 清除指定消息游标以上且不在保留集中的云端标记
    public func clearCloud(newerThan: Int64, except uniqueIds: [String]) {
        lock.lock()
        defer { lock.unlock() }
        let keep = Set(uniqueIds)
        clearCloudFlagsLocked(cloudRowsLocked().filter { $0.id > newerThan && !keep.contains($0.key) }
                                                     .map(\.key))
    }

    // 按已删除消息编号批量清除曲目云端标记
    public func clearCloud(messageIds: [Int64]) {
        guard !messageIds.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var index = 0
        while index < messageIds.count {
            let chunk = Array(messageIds[index..<min(index + 500, messageIds.count)])
            index += chunk.count
            let marks = repeatElement("?", count: chunk.count).joined(separator: ", ")
            guard let statement = prepareTransient(
                "UPDATE track SET in_cloud = 0 WHERE message_id IN (\(marks))"
            ) else { return }
            for (offset, id) in chunk.enumerated() {
                sqlite3_bind_int64(statement, Int32(1 + offset), id)
            }
            sqlite3_step(statement)
            sqlite3_finalize(statement)
        }
    }

    // 清除不在完整保留集合中的所有云端标记
    public func clearCloud(except uniqueIds: [String]) {
        lock.lock()
        defer { lock.unlock() }
        let keep = Set(uniqueIds)
        clearCloudFlagsLocked(cloudRowsLocked().filter { !keep.contains($0.key) }.map(\.key))
    }

    private func clearCloudFlagsLocked(_ gone: [String]) {
        guard !gone.isEmpty else { return }
        var index = 0
        while index < gone.count {
            let chunk = Array(gone[index..<min(index + 500, gone.count)])
            index += chunk.count
            let marks = repeatElement("?", count: chunk.count).joined(separator: ", ")
            guard let statement = prepareTransient(
                "UPDATE track SET in_cloud = 0 WHERE unique_id IN (\(marks))"
            ) else { return }
            for (offset, key) in chunk.enumerated() {
                sqlite3_bind_text(statement, Int32(1 + offset), key, -1, Self.transient)
            }
            sqlite3_step(statement)
            sqlite3_finalize(statement)
        }
    }

    // 读取当前所有云端曲目的主键与消息编号映射
    private func cloudRowsLocked() -> [(key: String, id: Int64)] {
        withPrepared("SELECT unique_id, message_id FROM track WHERE in_cloud = 1") { statement in
            var found: [(String, Int64)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                found.append((Self.text(statement, 0), sqlite3_column_int64(statement, 1)))
            }
            return found
        } ?? []
    }

    // 分块更新指定曲目列表的云端标记状态
    public func setCloud(_ on: Bool, uniqueIds: [String]) {
        guard !uniqueIds.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var index = 0
        while index < uniqueIds.count {
            let chunk = Array(uniqueIds[index..<min(index + 500, uniqueIds.count)])
            index += chunk.count
            let marks = repeatElement("?", count: chunk.count).joined(separator: ", ")
            guard let statement = prepareTransient(
                "UPDATE track SET in_cloud = ? WHERE unique_id IN (\(marks))"
            ) else { return }
            sqlite3_bind_int(statement, 1, on ? 1 : 0)
            for (offset, key) in chunk.enumerated() {
                sqlite3_bind_text(statement, Int32(2 + offset), key, -1, Self.transient)
            }
            sqlite3_step(statement)
            sqlite3_finalize(statement)
        }
    }

    // 读取供缓存淘汰策略评估的曲目体积与最近播放记录
    public func cacheRows() -> [(uniqueId: String, fileId: Int, size: Int64,
                                isComplete: Bool, lastPlayedAt: Int64?)] {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT unique_id, file_id, size, local_path, last_played_at FROM track"
        return withPrepared(sql) { statement in
            var found: [(String, Int, Int64, Bool, Int64?)] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                let path = sqlite3_column_text(statement, 3)
                let complete = path != nil && !Self.text(statement, 3).isEmpty
                let played = sqlite3_column_type(statement, 4) == SQLITE_NULL
                    ? nil : sqlite3_column_int64(statement, 4)
                found.append((Self.text(statement, 0), Int(sqlite3_column_int(statement, 1)),
                              sqlite3_column_int64(statement, 2), complete, played))
            }
            return found
        } ?? []
    }

    public func trackCount(chatId: Int64? = nil) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let sql = chatId == nil
            ? "SELECT COUNT(*) FROM track"
            : "SELECT COUNT(*) FROM track WHERE chat_id = ?"
        return withPrepared(sql) { statement in
            if let chatId { sqlite3_bind_int64(statement, 1, chatId) }
            return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int(statement, 0)) : 0
        } ?? 0
    }

    // 汇总所有已缓存本地路径曲目的总字节数
    public func downloadedBytes() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT COALESCE(SUM(size), 0) FROM track WHERE local_path IS NOT NULL"
        return withPrepared(sql) { statement in
            sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int64(statement, 0) : 0
        } ?? 0
    }

    // 清空本地资料库全部表内容但保留打开的数据库文件与表结构
    public func wipeLibrary() {
        lock.lock()
        defer { lock.unlock() }
        sqlRun(handle, "BEGIN")
        for table in ["playlist_track", "playlist", "favorite", "track", "channel"] {
            sqlRun(handle, "DELETE FROM \(table)")
        }
        sqlRun(handle, "COMMIT")
    }

    // MARK: - 底层预编译与字段读取

    private static let columns = """
    unique_id, chat_id, message_id, file_id, cover_file_id, title, performer, file_name, \
    duration, size, date, local_path, mini_artwork, cover_unique_id, mime_type
    """

    private static let aliasedColumns = """
    t.unique_id, t.chat_id, t.message_id, t.file_id, t.cover_file_id, t.title, t.performer, \
    t.file_name, t.duration, t.size, t.date, t.local_path, t.mini_artwork, t.cover_unique_id, \
    t.mime_type
    """

    // 指示数据库引擎在绑定时立即拷贝字符串缓冲
    private static let transient: sqlite3_destructor_type = unsafeBitCast(
        -1, to: sqlite3_destructor_type.self
    )

    // 借用或编译持久化预编译语句并在执行完毕后重置归还缓存池
    private func withPrepared<T>(_ sql: String, _ body: (OpaquePointer) -> T) -> T? {
        guard let handle else { return nil }
        let statement: OpaquePointer
        if let cached = statementCache.removeValue(forKey: sql) {
            statement = cached
        } else {
            var created: OpaquePointer?
            let flags = UInt32(SQLITE_PREPARE_PERSISTENT)
            guard sqlite3_prepare_v3(handle, sql, -1, flags, &created, nil) == SQLITE_OK,
                  let created
            else {
                Self.log(sql, in: handle)
                failure = QipaoL10n.s("资料库查询预处理失败：\(sql)")
                return nil
            }
            statement = created
        }

        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            if statementCache.count < Self.maxCachedStatements, statementCache[sql] == nil {
                statementCache[sql] = statement
            } else {
                sqlite3_finalize(statement)
            }
        }
        return body(statement)
    }

    // 编译动态变长参数的一次性查询语句
    private func prepareTransient(_ sql: String) -> OpaquePointer? {
        guard let handle else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement
        else {
            Self.log(sql, in: handle)
            failure = QipaoL10n.s("资料库查询预处理失败：\(sql)")
            return nil
        }
        return statement
    }

    private static func log(_ sql: String, in handle: OpaquePointer?) {
        #if DEBUG
        let text = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "no database"
        FileHandle.standardError.write(Data("[store] \(text) while preparing: \(sql)\n".utf8))
        #endif
    }

    private static func text(_ statement: OpaquePointer?, _ index: Int32) -> String {
        guard let statement, let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: pointer)
    }

    private static func read(_ statement: OpaquePointer, offset: Int32 = 0) -> StoreTrack {
        let artwork: Data?
        if sqlite3_column_type(statement, offset + 12) == SQLITE_BLOB,
           let bytes = sqlite3_column_blob(statement, offset + 12)
        {
            artwork = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, offset + 12)))
        } else {
            artwork = nil
        }
        return StoreTrack(
            uniqueId: text(statement, offset),
            chatId: sqlite3_column_int64(statement, offset + 1),
            messageId: sqlite3_column_int64(statement, offset + 2),
            fileId: Int(sqlite3_column_int(statement, offset + 3)),
            coverFileId: sqlite3_column_type(statement, offset + 4) == SQLITE_NULL
                ? nil : Int(sqlite3_column_int(statement, offset + 4)),
            title: text(statement, offset + 5),
            performer: text(statement, offset + 6),
            fileName: text(statement, offset + 7),
            duration: sqlite3_column_type(statement, offset + 8) == SQLITE_NULL
                ? nil : Int(sqlite3_column_int(statement, offset + 8)),
            size: sqlite3_column_int64(statement, offset + 9),
            date: sqlite3_column_int64(statement, offset + 10),
            localPath: optionalText(statement, offset + 11),
            miniArtwork: artwork,
            coverUniqueId: optionalText(statement, offset + 13),
            mimeType: text(statement, offset + 14)
        )
    }

    // 读取可空文本列并将空串归一为空值
    private static func optionalText(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard let statement, sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        let value = text(statement, index)
        return value.isEmpty ? nil : value
    }

    // 读取可空整型列
    private static func optionalInt(_ statement: OpaquePointer?, _ index: Int32) -> Int? {
        guard let statement, sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int(statement, index))
    }

    // 将可选字符串绑定为文本或空值
    private static func bindOptional(_ statement: OpaquePointer?, _ index: Int32,
                                     _ value: String?) {
        if let value {
            sqlite3_bind_text(statement, index, value, -1, Self.transient)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    // 将可选六十四位整数绑定为数值或空值
    private static func bindOptional(_ statement: OpaquePointer?, _ index: Int32,
                                     _ value: Int64?) {
        if let value {
            sqlite3_bind_int64(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }
}

// 保护并发建表错误缓冲区的进程级互斥锁
private let schemaProblemsLock = NSLock()
// 由互斥锁严格串行访问的建表错误信息列表
private nonisolated(unsafe) var schemaProblems: [String] = []

private func drainSchemaProblems() -> [String] {
    schemaProblemsLock.withLock {
        let found = schemaProblems
        schemaProblems = []
        return found
    }
}

private func sqlRun(_ handle: OpaquePointer?, _ sql: String) {
    guard let handle else { return }
    var message: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(handle, sql, nil, nil, &message) != SQLITE_OK {
        let text = message.map { String(cString: $0) } ?? sql
        if let message { sqlite3_free(message) }
        schemaProblemsLock.withLock { schemaProblems.append(text) }
    }
}

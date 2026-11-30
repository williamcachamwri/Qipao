import Foundation

/// 云端歌单列表查询、详情分页、增删改查与曲目排序管理服务
public final class QipaoPlaylistService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// 获取当前用户创建及收藏的全部云端歌单列表
    public func getMyPlaylists(cursor: String = "0", count: Int = 60) async throws -> [QipaoPlaylist] {
        let resp: QipaoMyPlaylistsResponse = try await client.get(
            "/luna/pc/me/playlist",
            query: ["cursor": cursor, "count": String(count)]
        )
        return resp.playlists ?? []
    }

    /// 分页获取指定云端歌单的详情元数据与曲目列表
    public func getPlaylistDetail(
        playlistID: String,
        cursor: String = "0",
        count: Int = 100
    ) async throws -> QipaoPlaylistDetailResponse {
        try await client.get(
            "/luna/pc/playlist/detail",
            query: [
                "playlist_id": playlistID,
                "cursor": cursor,
                "count": String(count)
            ]
        )
    }

    /// 在汽水云端新建用户歌单
    public func createPlaylist(
        name: String,
        isPrivate: Bool = false,
        initialTrackIDs: [String] = []
    ) async throws -> QipaoPlaylist? {
        var body: [String: Any] = [
            "name": name,
            "is_private": isPrivate
        ]
        if !initialTrackIDs.isEmpty {
            body["track_ids"] = initialTrackIDs
            body["media"] = initialTrackIDs.map { ["id": $0, "type": "track"] }
        }
        let resp: QipaoCreatePlaylistResponse = try await client.postDictionary(
            "/luna/pc/me/playlist",
            body: body
        )
        return resp.playlist
    }

    /// 更新云端歌单的标题、简介、隐私状态或封面资源
    public func updatePlaylist(
        playlistID: String,
        name: String,
        description: String? = nil,
        isPrivate: Bool? = nil,
        coverURI: String? = nil
    ) async throws {
        var body: [String: Any] = [
            "playlist_id": playlistID,
            "name": name
        ]
        if let description { body["description"] = description }
        if let isPrivate { body["is_private"] = isPrivate }
        if let coverURI, !coverURI.isEmpty { body["cover_uri"] = coverURI }
        _ = try await client.postDictionary("/luna/pc/me/playlist/update", body: body) as QipaoEmptyResponse
    }

    /// 将一首或多首单曲及视频追加至指定云端歌单
    public func appendTracks(playlistID: String, trackIDs: [String], mediaType: String = "track") async throws {
        guard !trackIDs.isEmpty else { return }
        let normalizedType = QipaoCatalogService.wireMediaType(mediaType)
        let body: [String: Any] = [
            "playlist_id": playlistID,
            "media": trackIDs.map { ["id": $0, "type": normalizedType] }
        ]
        _ = try await client.postDictionary("/luna/pc/me/playlist/media/append", body: body) as QipaoEmptyResponse
    }

    /// 从指定云端歌单移除一首或多首单曲及视频
    public func removeTracks(playlistID: String, trackIDs: [String], mediaType: String = "track") async throws {
        guard !trackIDs.isEmpty else { return }
        let normalizedType = QipaoCatalogService.wireMediaType(mediaType)
        let body: [String: Any] = [
            "playlist_id": playlistID,
            "media": trackIDs.map { ["id": $0, "type": normalizedType] }
        ]
        _ = try await client.postDictionary("/luna/pc/me/playlist/media/delete", body: body) as QipaoEmptyResponse
    }

    /// 批量删除用户自建的云端歌单
    public func deletePlaylists(playlistIDs: [String]) async throws {
        guard !playlistIDs.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/pc/me/playlist/delete",
            body: ["playlist_ids": playlistIDs]
        ) as QipaoEmptyResponse
    }

    /// 收藏或取消收藏公开云端歌单
    public func setPlaylistCollected(playlistID: String, collected: Bool) async throws {
        let path = collected ? "/luna/pc/me/collection/playlist" : "/luna/pc/me/collection/playlist/delete"
        _ = try await client.postDictionary(path, body: ["playlist_ids": [playlistID]]) as QipaoEmptyResponse
    }

    /// 将自建歌单的拖拽或智能排序结果持久化同步至汽水云端
    @discardableResult
    public func sortTracks(
        playlistID: String,
        items: [(id: String, mediaType: String)]
    ) async throws -> QipaoPlaylist? {
        guard !playlistID.isEmpty, !items.isEmpty else { return nil }
        struct SortResp: Decodable {
            var playlist: QipaoPlaylist?
            var playlistInfo: QipaoPlaylist?
            enum CodingKeys: String, CodingKey {
                case playlist
                case playlistInfo = "playlist_info"
            }
        }
        let mediaPayload = items.map { item -> [String: String] in
            let mt = item.mediaType.trimmingCharacters(in: .whitespacesAndNewlines)
            let wireType = (mt == "ugc_video" || mt == "mv" || mt == "ugc_clip") ? mt : "track"
            return ["id": item.id, "type": wireType]
        }
        let resp: SortResp = try await client.postDictionary(
            "/luna/me/playlist/media/sort",
            body: [
                "playlistId": playlistID,
                "playlist_id": playlistID,
                "media": mediaPayload
            ]
        )
        return resp.playlist ?? resp.playlistInfo
    }
}

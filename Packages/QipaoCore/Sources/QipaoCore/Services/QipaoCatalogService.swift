import Foundation

/// 专辑详情、歌手主页、红心同步、分享口令与不感兴趣反馈服务
public final class QipaoCatalogService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// 获取专辑详情与完整曲目列表
    public func getAlbumDetail(albumID: String) async throws -> QipaoAlbumDetailResponse {
        try await client.get("/luna/pc/albums/\(albumID)")
    }

    /// 获取歌手完整档案、代表作单曲、专辑与热门音乐短片
    public func getArtistDetail(artistID: String) async throws -> QipaoArtistDetailResponse {
        if let rich: QipaoArtistDetailResponse = try? await client.get("/luna/artists/\(artistID)") {
            return rich
        }
        return try await client.get("/luna/pc/artists/\(artistID)")
    }

    /// 分页获取歌手名下全部单曲（支持最热与最新排序）
    public func listArtistTracks(
        artistID: String,
        cursor: String = "0",
        count: Int = 50,
        sortType: Int = 0
    ) async throws -> QipaoArtistTracksResponse {
        try await client.get(
            "/luna/pc/artists/\(artistID)/tracks",
            query: [
                "cursor": cursor,
                "count": String(count),
                "sort_type": String(sortType)
            ]
        )
    }

    /// 分页获取歌手名下全部专辑列表
    public func listArtistAlbums(
        artistID: String,
        cursor: String = "0",
        count: Int = 30
    ) async throws -> QipaoArtistAlbumsResponse {
        try await client.get(
            "/luna/pc/artists/\(artistID)/albums",
            query: ["cursor": cursor, "count": String(count)]
        )
    }

    /// 将媒体类型字符串规范化为云端收藏与歌单接口要求的枚举值
    public static func wireMediaType(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ugc_video", "video": return "ugc_video"
        case "mv": return "mv"
        case "ugc_clip": return "ugc_clip"
        default: return "track"
        }
    }

    /// 同步单曲、片段或视频红心状态至云端我喜欢的音乐歌单
    public func setTrackLiked(trackID: String, mediaType: String = "track", liked: Bool) async throws {
        guard !trackID.isEmpty else { return }
        let wireType = Self.wireMediaType(mediaType)
        let path = liked ? "/luna/pc/me/collection/media" : "/luna/pc/me/collection/media/delete"
        _ = try await client.postDictionary(
            path,
            body: ["media": [["id": trackID, "type": wireType]]]
        ) as QipaoEmptyResponse
    }

    /// 收藏或取消收藏云端专辑
    public func setAlbumCollected(albumID: String, collected: Bool) async throws {
        let path = collected ? "/luna/pc/me/collection/album" : "/luna/pc/me/collection/album/delete"
        _ = try await client.postDictionary(path, body: ["album_ids": [albumID]]) as QipaoEmptyResponse
    }

    /// 关注或取消关注云端歌手
    public func setArtistCollected(artistID: String, collected: Bool) async throws {
        let path = collected ? "/luna/pc/me/collection/artist" : "/luna/pc/me/collection/artist/delete"
        _ = try await client.postDictionary(path, body: ["artist_ids": [artistID]]) as QipaoEmptyResponse
    }

    /// 生成单曲、歌单、专辑或歌手的官方汽水分享口令与链接
    public func getShareInfo(itemType: String, itemID: String) async throws -> QipaoShareInfoResponse {
        let resp: QipaoShareInfoResponse = try await client.get(
            "/luna/pc/share_info",
            query: [
                "item_type": itemType,
                "item_id": itemID,
                "scene": "pc_share"
            ]
        )
        Task(priority: .utility) { [client] in
            let _: QipaoEmptyResponse? = try? await client.postDictionary(
                "/luna/pc/count/shared",
                body: [
                    "items": [["item_id": itemID, "item_type": itemType]],
                    "share_platform": "copy_link"
                ]
            )
        }
        return resp
    }

    /// 提交单曲或视频不感兴趣反馈以优化个性化推荐模型
    public func dislikeMedia(itemID: String, mediaType: String = "track", authorIDs: [String] = []) async throws {
        let dislikeType: Int = {
            switch mediaType {
            case "mv": return 3
            case "ugc_video": return 2
            case "ugc_clip": return 4
            default: return 1
            }
        }()
        let body: [String: Any] = [
            "item_id": itemID,
            "author_ids": authorIDs,
            "dislike_item_type": dislikeType,
            "action_type": 1
        ]
        _ = try await client.postDictionary("/luna/dislike", body: body) as QipaoEmptyResponse
    }
}

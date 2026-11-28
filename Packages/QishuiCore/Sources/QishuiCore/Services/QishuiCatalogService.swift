import Foundation

/// Album, artist, and favorite-song (`CollectTracks` / `MDeleteCollectedTracks`) catalog endpoints.
public final class QishuiCatalogService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/albums/{album_id}` — fetches album details and tracklist.
    public func getAlbumDetail(albumID: String) async throws -> QishuiAlbumDetailResponse {
        try await client.get("/luna/pc/albums/\(albumID)")
    }

    /// `GET /luna/artists/{artist_id}` — fetches full mobile artist profile (`artist_profile`, `stats.count_collected`, `hot_mvs`), top tracks, and albums.
    public func getArtistDetail(artistID: String) async throws -> QishuiArtistDetailResponse {
        if let rich: QishuiArtistDetailResponse = try? await client.get("/luna/artists/\(artistID)") {
            return rich
        }
        return try await client.get("/luna/pc/artists/\(artistID)")
    }

    /// `GET /luna/pc/artists/{artist_id}/tracks` — fetches paginated songs by an artist (`sortType`: `0` = 最热, `1` = 最新).
    public func listArtistTracks(
        artistID: String,
        cursor: String = "0",
        count: Int = 50,
        sortType: Int = 0
    ) async throws -> QishuiArtistTracksResponse {
        try await client.get(
            "/luna/pc/artists/\(artistID)/tracks",
            query: [
                "cursor": cursor,
                "count": String(count),
                "sort_type": String(sortType)
            ]
        )
    }

    /// `GET /luna/pc/artists/{artist_id}/albums` — fetches paginated albums by an artist.
    public func listArtistAlbums(
        artistID: String,
        cursor: String = "0",
        count: Int = 30
    ) async throws -> QishuiArtistAlbumsResponse {
        try await client.get(
            "/luna/pc/artists/\(artistID)/albums",
            query: ["cursor": cursor, "count": String(count)]
        )
    }

    /// `POST /luna/me/collection/track` or `/luna/me/collection/track/delete` — likes or unlikes a track on Qishui cloud.
    public func setTrackLiked(trackID: String, liked: Bool) async throws {
        let path = liked ? "/luna/pc/me/collection/track" : "/luna/pc/me/collection/track/delete"
        _ = try await client.postDictionary(path, body: ["track_ids": [trackID]]) as QishuiEmptyResponse
    }

    /// `POST /luna/pc/me/collection/album` or `/delete` — collects or uncollects an album on Qishui cloud.
    public func setAlbumCollected(albumID: String, collected: Bool) async throws {
        let path = collected ? "/luna/pc/me/collection/album" : "/luna/pc/me/collection/album/delete"
        _ = try await client.postDictionary(path, body: ["album_ids": [albumID]]) as QishuiEmptyResponse
    }

    /// `POST /luna/pc/me/collection/artist` or `/delete` — follows/collects or unfollows an artist on Qishui cloud.
    public func setArtistCollected(artistID: String, collected: Bool) async throws {
        let path = collected ? "/luna/pc/me/collection/artist" : "/luna/pc/me/collection/artist/delete"
        _ = try await client.postDictionary(path, body: ["artist_ids": [artistID]]) as QishuiEmptyResponse
    }

    /// `GET /luna/pc/share_info` — generates official Qishui share command & URL (`itemType`: `"track"`, `"playlist"`, `"album"`, `"artist"`).
    public func getShareInfo(itemType: String, itemID: String) async throws -> QishuiShareInfoResponse {
        let resp: QishuiShareInfoResponse = try await client.get(
            "/luna/pc/share_info",
            query: [
                "item_type": itemType,
                "item_id": itemID,
                "scene": "pc_share"
            ]
        )
        Task.detached(priority: .utility) { [client] in
            let _: QishuiEmptyResponse? = try? await client.postDictionary(
                "/luna/pc/count/shared",
                body: [
                    "items": [["item_id": itemID, "item_type": itemType]],
                    "share_platform": "copy_link"
                ]
            )
        }
        return resp
    }

    /// `POST /luna/dislike` — marks a song or video as disliked (`1`=track, `2`=ugc_video, `3`=mv, `4`=ugc_clip) to train Qishui recommendations.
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
        _ = try await client.postDictionary("/luna/dislike", body: body) as QishuiEmptyResponse
    }
}

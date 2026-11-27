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

    /// `GET /luna/pc/artists/{artist_id}` — fetches artist profile, top tracks, and albums.
    public func getArtistDetail(artistID: String) async throws -> QishuiArtistDetailResponse {
        try await client.get("/luna/pc/artists/\(artistID)")
    }

    /// `GET /luna/pc/artists/{artist_id}/tracks` — fetches paginated songs by an artist.
    public func listArtistTracks(
        artistID: String,
        cursor: String = "0",
        count: Int = 50
    ) async throws -> QishuiArtistTracksResponse {
        try await client.get(
            "/luna/pc/artists/\(artistID)/tracks",
            query: ["cursor": cursor, "count": String(count)]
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
        let path = liked ? "/luna/me/collection/track" : "/luna/me/collection/track/delete"
        _ = try await client.postDictionary(path, body: ["track_ids": [trackID]]) as QishuiEmptyResponse
    }
}

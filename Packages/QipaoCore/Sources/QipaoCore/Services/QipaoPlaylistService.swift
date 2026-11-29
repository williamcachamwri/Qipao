import Foundation

/// Cloud playlist management (`/luna/pc/me/playlist`, `/luna/pc/playlist/detail`, CRUD & track membership).
public final class QipaoPlaylistService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/me/playlist` — lists the user's created and collected playlists (including Liked Songs).
    public func getMyPlaylists(cursor: String = "0", count: Int = 60) async throws -> [QipaoPlaylist] {
        let resp: QipaoMyPlaylistsResponse = try await client.get(
            "/luna/pc/me/playlist",
            query: ["cursor": cursor, "count": String(count)]
        )
        return resp.playlists ?? []
    }

    /// `GET /luna/pc/playlist/detail` — fetches playlist metadata and paginated songs.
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

    /// `POST /luna/pc/me/playlist` — creates a new cloud playlist on Qipao.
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

    /// `POST /luna/pc/me/playlist/update` — renames or updates description/privacy/cover of a cloud playlist.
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

    /// `POST /luna/pc/me/playlist/media/append` — appends tracks or videos into a cloud playlist.
    public func appendTracks(playlistID: String, trackIDs: [String], mediaType: String = "track") async throws {
        guard !trackIDs.isEmpty else { return }
        let normalizedType = QipaoCatalogService.wireMediaType(mediaType)
        let body: [String: Any] = [
            "playlist_id": playlistID,
            "media": trackIDs.map { ["id": $0, "type": normalizedType] }
        ]
        _ = try await client.postDictionary("/luna/pc/me/playlist/media/append", body: body) as QipaoEmptyResponse
    }

    /// `POST /luna/pc/me/playlist/media/delete` — removes tracks or videos from a cloud playlist.
    public func removeTracks(playlistID: String, trackIDs: [String], mediaType: String = "track") async throws {
        guard !trackIDs.isEmpty else { return }
        let normalizedType = QipaoCatalogService.wireMediaType(mediaType)
        let body: [String: Any] = [
            "playlist_id": playlistID,
            "media": trackIDs.map { ["id": $0, "type": normalizedType] }
        ]
        _ = try await client.postDictionary("/luna/pc/me/playlist/media/delete", body: body) as QipaoEmptyResponse
    }

    /// `POST /luna/pc/me/playlist/delete` — deletes one or more user-created playlists.
    public func deletePlaylists(playlistIDs: [String]) async throws {
        guard !playlistIDs.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/pc/me/playlist/delete",
            body: ["playlist_ids": playlistIDs]
        ) as QipaoEmptyResponse
    }

    /// `POST /luna/pc/me/collection/playlist` or `/delete` — collects or uncollects a public playlist.
    public func setPlaylistCollected(playlistID: String, collected: Bool) async throws {
        let path = collected ? "/luna/pc/me/collection/playlist" : "/luna/pc/me/collection/playlist/delete"
        _ = try await client.postDictionary(path, body: ["playlist_ids": [playlistID]]) as QipaoEmptyResponse
    }

    /// `POST /luna/me/playlist/media/sort` (`STNetProto.PlayListSortTracksRequest`) — persists custom drag-and-drop
    /// or sorted track order of an owned playlist directly to Qishui Cloud.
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

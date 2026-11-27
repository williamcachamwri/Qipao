import Foundation

/// Home recommendations, daily mix radio, charts, and discover shelves (`/luna/pc/discover`, `/luna/pc/feed/*`).
public final class QishuiFeedService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `POST /luna/pc/discover` — fetches featured playlists, daily recommendations, and Qishui top charts.
    public func fetchDiscover(firstRequest: Bool = true) async throws -> QishuiDiscoverResponse {
        try await client.postDictionary(
            "/luna/pc/discover",
            body: ["first_request": firstRequest]
        )
    }

    /// `POST /luna/pc/feed/song-tab` — fetches personalized Qishui radio / daily song recommendations.
    public func fetchFeedSongTab(
        count: Int = 18,
        isFirstRequest: Bool = false
    ) async throws -> [QishuiTrack] {
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/feed/song-tab",
            body: [
                "count": count,
                "is_first_request": isFirstRequest,
                "full_media": true
            ]
        )
        return resp.tracks
    }

    /// `POST /luna/pc/feed/radio/tracks` — fetches radio continuation tracks for a station or seed.
    public func fetchRadioTracks(radioID: String = "", cursor: String = "0") async throws -> [QishuiTrack] {
        var payload: [String: Any] = [
            "cursor": cursor,
            "full_media": true
        ]
        if !radioID.isEmpty {
            payload["radio_id"] = radioID
        }
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/feed/radio/tracks",
            body: payload
        )
        return resp.tracks
    }

    /// `POST /luna/pc/media/related` — fetches related songs for infinite autoplay / radio continuation.
    public func fetchRelatedTracks(seedTrackID: String) async throws -> [QishuiTrack] {
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/media/related",
            body: [
                "media_list": [["id": seedTrackID, "type": "track"]],
                "full_media": true
            ]
        )
        return resp.tracks
    }
}

import Foundation

/// Home recommendations, scene/mood modes (`FeedMode`), discover mix radios, playlist square, and charts.
public final class QishuiFeedService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `POST /luna/pc/discover` — fetches featured playlists, mood radios, and Qishui top charts.
    public func fetchDiscover(firstRequest: Bool = true) async throws -> QishuiDiscoverResponse {
        try await client.postDictionary(
            "/luna/pc/discover",
            body: [
                "first_request": firstRequest,
                "pc_new_discover_request": true
            ]
        )
    }

    /// `POST /luna/pc/feed/mode` — fetches all official Qishui scene & mood modes (`深夜 EMO`, `DJ模式`, `动感健身`, `助眠模式`, etc.).
    public func fetchFeedModes() async throws -> [QishuiSceneModeItem] {
        let resp: QishuiFeedModeResponse = try await client.postDictionary(
            "/luna/pc/feed/mode",
            body: [:]
        )
        return resp.allSceneModes
    }

    /// `POST /luna/pc/discover/mix` — fetches additional mood/genre radio stations (`探索更多新模式`).
    public func fetchDiscoverMix(excludedRadioIDs: [String] = []) async throws -> [QishuiDiscoverRadio] {
        let resp: QishuiDiscoverMixResponse = try await client.postDictionary(
            "/luna/pc/discover/mix",
            body: [
                "block_type": "discover_playlist_mix",
                "sub_channel_id": -2,
                "exposure_radio_list": excludedRadioIDs
            ]
        )
        return resp.radios
    }

    /// `POST /luna/pc/feed/playlist-square` — fetches playlist categories (`每日推荐`, `流行`, `说唱`, `欧美`, etc.) and playlists.
    public func fetchPlaylistSquare(
        categoryID: Int = 0,
        includeCategories: Bool = false
    ) async throws -> QishuiPlaylistSquareResponse {
        var includes: [String] = []
        if includeCategories {
            includes.append("playlist_square_include_category")
        }
        return try await client.postDictionary(
            "/luna/pc/feed/playlist-square",
            body: [
                "includes": includes,
                "category_id": categoryID
            ]
        )
    }

    /// `POST /luna/pc/feed/song-tab` — fetches personalized Qishui radio or a specific `QishuiSceneModeItem` (`熟悉模式`, `新鲜模式`, `深夜 EMO`, etc.).
    public func fetchFeedSongTab(
        count: Int = 18,
        isFirstRequest: Bool = false,
        sceneMode: QishuiSceneModeItem? = nil
    ) async throws -> [QishuiTrack] {
        var body: [String: Any] = [
            "count": count,
            "is_first_request": isFirstRequest,
            "full_media": true
        ]
        if let sceneMode {
            if sceneMode.sceneModeID == -1 {
                body["feed_preference"] = ["preference_mode": sceneMode.subQueueType]
            } else {
                body["feed_preference"] = ["scene_mode_id": sceneMode.sceneModeID]
            }
        }
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/feed/song-tab",
            body: body
        )
        return resp.tracks
    }

    /// `POST /luna/pc/feed/radio/tracks` — fetches tracks for a `QishuiDiscoverRadio` station (`flow_type = 2`).
    public func fetchRadioTracks(radioID: String = "", cursor: String = "", flowType: Int = 2) async throws -> [QishuiTrack] {
        var payload: [String: Any] = [
            "cursor": cursor,
            "flow_type": flowType,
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

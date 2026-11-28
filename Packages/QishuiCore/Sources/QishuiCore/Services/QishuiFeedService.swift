import Foundation

/// Home recommendations, personalized infinite stream (`FeedSongTab`), scene/mood modes (`FeedMode`),
/// discover mix radios, playlist square, and seed-based song/artist radio (`GetRelatedMedia`).
public final class QishuiFeedService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    public static func normalizedMediaType(_ raw: String) -> String {
        (raw == "ugc_video" || raw == "mv" || raw == "video") ? "video" : "track"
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

    /// `POST /luna/pc/feed/song-tab` — fetches personalized Qishui stream or a specific `QishuiSceneModeItem`,
    /// passing `played_media` and `total_request_count` so Qishui's recommendation engine never repeats tracks.
    public func fetchFeedSongTab(
        count: Int = 18,
        isFirstRequest: Bool = false,
        sceneMode: QishuiSceneModeItem? = nil,
        playedMedia: [(id: String, type: String)] = [],
        totalRequestCount: Int = 1
    ) async throws -> [QishuiTrack] {
        var body: [String: Any] = [
            "count": count,
            "is_first_request": isFirstRequest,
            "total_request_count": max(1, totalRequestCount),
            "full_media": true
        ]
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(60))
            body["played_tracks"] = capped.map(\.id)
            body["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type)
            ] }
        }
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

    /// `POST /luna/feed/listen-video-tab` — fetches Qishui's official Music Video & Douyin `ugc_video` stream (`听视频`).
    public func fetchListenVideoFeed(
        count: Int = 16,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QishuiTrack] {
        var body: [String: Any] = [
            "count": count,
            "full_media": true
        ]
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(40))
            body["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type)
            ] }
        }
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/feed/listen-video-tab",
            body: body
        )
        return resp.tracks
    }

    /// `POST /luna/pc/feed/radio/tracks` — fetches tracks for a `QishuiDiscoverRadio` station (`flow_type = 2`).
    public func fetchRadioTracks(
        radioID: String = "",
        cursor: String = "",
        flowType: Int = 2,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QishuiTrack] {
        var payload: [String: Any] = [
            "cursor": cursor,
            "flow_type": flowType,
            "full_media": true
        ]
        if !radioID.isEmpty {
            payload["radio_id"] = radioID
        }
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(50))
            payload["played_tracks"] = capped.map(\.id)
            payload["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type)
            ] }
        }
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/feed/radio/tracks",
            body: payload
        )
        return resp.tracks
    }

    /// `POST /luna/pc/media/related` — fetches related songs for endless autoplay, Song Radio (`相似歌曲漫游`), or Artist Radio (`歌手电台`).
    public func fetchRelatedTracks(
        seedTrackID: String? = nil,
        seedMediaType: String = "track",
        artistIDs: [String] = [],
        playedMedia: [(id: String, type: String)] = [],
        sceneName: String = "track_radio"
    ) async throws -> [QishuiTrack] {
        var body: [String: Any] = [
            "scene_name": sceneName,
            "full_media": true
        ]
        if let seedTrackID, !seedTrackID.isEmpty {
            body["media_list"] = [[
                "id": seedTrackID,
                "type": Self.normalizedMediaType(seedMediaType)
            ]]
        }
        if !artistIDs.isEmpty {
            body["artist_ids"] = artistIDs
        }
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(50))
            body["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type)
            ] }
        }
        let resp: QishuiFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/media/related",
            body: body
        )
        return resp.tracks
    }
}

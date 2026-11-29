import Foundation

/// Home recommendations, personalized infinite stream (`FeedSongTab`), scene/mood modes (`FeedMode`),
/// discover mix radios, playlist square, and seed-based song/artist radio (`GetRelatedMedia`).
public final class QipaoFeedService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    public static func normalizedMediaType(_ raw: String) -> String {
        (raw == "ugc_video" || raw == "mv" || raw == "video") ? "video" : "track"
    }

    /// `POST /luna/pc/discover` — fetches featured playlists, mood radios, and Qipao top charts.
    public func fetchDiscover(firstRequest: Bool = true) async throws -> QipaoDiscoverResponse {
        try await client.postDictionary(
            "/luna/pc/discover",
            body: [
                "first_request": firstRequest,
                "pc_new_discover_request": true
            ]
        )
    }

    /// `POST /luna/pc/feed/mode` — fetches all official Qipao scene & mood modes (`深夜 EMO`, `DJ模式`, `动感健身`, `助眠模式`, etc.).
    public func fetchFeedModes() async throws -> [QipaoSceneModeItem] {
        let resp: QipaoFeedModeResponse = try await client.postDictionary(
            "/luna/pc/feed/mode",
            body: [:]
        )
        return resp.allSceneModes
    }

    /// `POST /luna/pc/discover/mix` — fetches additional mood/genre radio stations (`探索更多新模式`).
    public func fetchDiscoverMix(excludedRadioIDs: [String] = []) async throws -> [QipaoDiscoverRadio] {
        let resp: QipaoDiscoverMixResponse = try await client.postDictionary(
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
    ) async throws -> QipaoPlaylistSquareResponse {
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

    /// Fetches personalized Qipao stream (`FeedSongTab`).
    ///
    /// On iPhone (`com.soda.music` `20.4.0`), `STNetProto.FeedSongTabRequest` sends `feed_mode: "mix"` to mix
    /// `track` and `video_track_mix` (`music_video`) items in one stream. Because `LunaPC` (`aid=386088`) forces
    /// `/luna/pc/feed/song-tab` to audio-only on the server while allowing iPhone's `POST /luna/feed/video_playlist`
    /// (`STNetProto.FeedVideoPlaylistRequest`), `feedMode == .mix` concurrently fetches `/luna/pc/feed/song-tab` and
    /// `/luna/feed/video_playlist` and interleaves `music_video` items organically just like iPhone's `推荐` stream.
    public func fetchFeedSongTab(
        count: Int = 18,
        isFirstRequest: Bool = false,
        sceneMode: QipaoSceneModeItem? = nil,
        feedMode: QipaoFeedContentMode = .mix,
        playedMedia: [(id: String, type: String)] = [],
        totalRequestCount: Int = 1
    ) async throws -> [QipaoTrack] {
        let shouldMixVideos = (feedMode == .mix) && Self.supportsVideoMixing(sceneMode: sceneMode)
        let videoTargetCount = shouldMixVideos ? max(3, count / 3) : 0
        let trackTargetCount = max(1, count - videoTargetCount)

        var body: [String: Any] = [
            "count": trackTargetCount,
            "is_first_request": isFirstRequest,
            "total_request_count": max(1, totalRequestCount),
            "feed_mode": feedMode.rawValue,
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

        if !shouldMixVideos {
            let resp: QipaoFeedSongTabResponse = try await client.postDictionary(
                "/luna/pc/feed/song-tab",
                body: body
            )
            return resp.tracks
        }

        async let songRespTask: QipaoFeedSongTabResponse = client.postDictionary(
            "/luna/pc/feed/song-tab",
            body: body
        )
        async let videoTracksTask: [QipaoTrack] = (try? fetchVideoPlaylistFeed(
            count: max(4, videoTargetCount + 2),
            playedMedia: playedMedia
        )) ?? []

        let songResp = try await songRespTask
        let videoTracks = await videoTracksTask
        let excludedIDs = Set(playedMedia.map(\.id))
        let unseenVideos = videoTracks.filter { !excludedIDs.contains($0.id) }
        let songLengthVideos = unseenVideos.filter { ($0.durationMs ?? 0) <= 660_000 }
        let chosenVideos = songLengthVideos.isEmpty ? unseenVideos : songLengthVideos
        return Self.interleaveMixedFeed(
            tracks: songResp.tracks,
            videos: Array(chosenVideos.prefix(max(3, videoTargetCount))),
            stride: 2
        )
    }

    /// Returns `false` for sleep/focus scene modes where visual music videos would be unwanted.
    public static func supportsVideoMixing(sceneMode: QipaoSceneModeItem?) -> Bool {
        guard let sceneMode else { return true }
        let title = sceneMode.title
        if title.contains("助眠") || title.contains("专注") || title.contains("学习") || title.contains("冥想") {
            return false
        }
        return true
    }

    /// Interleaves `music_video` (`video_track_mix`) items into regular audio `tracks` at a natural ~1:2 iPhone cadence
    /// (`[T0, V0, T1, T2, V1, T3, T4, V2, ...]`) so both tracks and music videos are immediately visible on Home & `漫游`.
    public static func interleaveMixedFeed(
        tracks: [QipaoTrack],
        videos: [QipaoTrack],
        stride: Int = 2
    ) -> [QipaoTrack] {
        guard !videos.isEmpty else { return tracks }
        guard !tracks.isEmpty else { return videos }

        let safeStride = max(1, stride)
        var seen = Set<String>()
        var cleanTracks: [QipaoTrack] = []
        for t in tracks where !t.id.isEmpty && seen.insert(t.id).inserted {
            cleanTracks.append(t)
        }
        var cleanVideos: [QipaoTrack] = []
        for v in videos where !v.id.isEmpty && seen.insert(v.id).inserted {
            cleanVideos.append(v)
        }
        guard !cleanVideos.isEmpty else { return cleanTracks }

        var merged: [QipaoTrack] = []
        merged.reserveCapacity(cleanTracks.count + cleanVideos.count)
        var videoIdx = 0
        for (idx, track) in cleanTracks.enumerated() {
            merged.append(track)
            // Insert first video right after Track 0 (`[T0, V0]`), then every `safeStride` tracks (`[T1, T2, V1, ...]`)
            let shouldInsertVideo = (idx == 0) || (idx > 0 && idx % safeStride == 0)
            if shouldInsertVideo, videoIdx < cleanVideos.count {
                merged.append(cleanVideos[videoIdx])
                videoIdx += 1
            }
        }
        while videoIdx < cleanVideos.count {
            merged.append(cleanVideos[videoIdx])
            videoIdx += 1
        }
        return merged
    }

    /// `POST /luna/feed/video_playlist` (`STNetProto.FeedVideoPlaylistRequest` from iPhone `20.4.0`) —
    /// fetches song-length `music_video` (`video_track_mix`) items with automatic fallback to `/luna/feed/listen-video-tab`.
    public func fetchVideoPlaylistFeed(
        count: Int = 10,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
        let nowSec = Int(Date().timeIntervalSince1970)
        var body: [String: Any] = [
            "count": max(1, count)
        ]
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(120))
            body["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type),
                "played_mills": 180_000,
                "play_timestamp": nowSec
            ] }
        }
        if let playlistResp: QipaoFeedVideoPlaylistResponse = try? await client.postDictionary(
            "/luna/feed/video_playlist",
            body: body
        ), !playlistResp.tracks.isEmpty {
            return playlistResp.tracks
        }
        return try await fetchListenVideoTabOnly(count: count, playedMedia: playedMedia)
    }

    /// `GET /luna/v2/feed/listen-video/module?scene=0` — fetches official Qishui `听视频` categories and curated modules.
    public func fetchListenVideoModules() async throws -> QipaoListenVideoModuleResponse {
        if let v2: QipaoListenVideoModuleResponse = try? await client.get(
            "/luna/v2/feed/listen-video/module",
            query: ["scene": "0"]
        ), (!v2.categories.isEmpty || !v2.modules.isEmpty) {
            return v2
        }
        return try await client.get(
            "/luna/feed/listen-video-tab/module",
            query: ["scene": "0"]
        )
    }

    /// `POST /luna/feed/listen-video-tab` — fetches `听视频` / `听抖音` long-form & themed videos, optionally filtered by `categoryID`
    /// inside `feed_extra.category_id` (`STNetProto.FeedExtra`), chaining sub-batches when needed so pagination always yields unseen items.
    public func fetchListenVideoCategoryFeed(
        categoryID: Int64? = nil,
        count: Int = 14,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
        let targetNewCount = max(4, count)
        var excluded = playedMedia
        var excludedIDs = Set(playedMedia.map(\.id))
        var accumulated: [QipaoTrack] = []

        for round in 1...2 {
            let batch = try await fetchListenVideoTabOnly(
                count: max(12, count),
                categoryID: categoryID,
                playedMedia: excluded,
                totalRequestCount: round
            )
            var addedThisRound = 0
            for item in batch where !item.id.isEmpty {
                if excludedIDs.insert(item.id).inserted {
                    accumulated.append(item)
                    excluded.append((id: item.id, type: item.effectiveMediaType))
                    addedThisRound += 1
                }
            }
            if accumulated.count >= targetNewCount || addedThisRound == 0 {
                break
            }
        }
        // Supplement from `/luna/feed/video-tab` if a narrow category's batch yielded fewer than 3 unseen videos
        if accumulated.count < 3, let moreDouyin = try? await fetchDouyinVideoTabFeed(count: max(8, count), playedMedia: excluded) {
            for item in moreDouyin where !item.id.isEmpty && excludedIDs.insert(item.id).inserted {
                accumulated.append(item)
                if accumulated.count >= targetNewCount { break }
            }
        }
        return accumulated
    }

    /// `POST /luna/feed/video-tab` (`STNetProto.FeedVideoTabRequest`) — fetches official Douyin `听抖音` video stream
    /// (`video_track_mix` items with `#hashtag` captions, Douyin creator profiles, cover art, and inline `player_infos`).
    public func fetchDouyinVideoTabFeed(
        count: Int = 14,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
        let nowSec = Int(Date().timeIntervalSince1970)
        var body: [String: Any] = [
            "count": max(1, count),
            "full_media": true
        ]
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(120))
            body["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type),
                "played_mills": 180_000,
                "play_timestamp": nowSec
            ] }
        }
        let resp: QipaoFeedSongTabResponse = try await client.postDictionary(
            "/luna/feed/video-tab",
            body: body
        )
        return resp.tracks
    }

    /// Fetches the complete `听抖音` recommended feed combining `/luna/feed/video-tab` (Douyin short/medium music & lifestyle videos)
    /// and `/luna/feed/listen-video-tab` (long-form compilations, commentary & audio-visual mixes) without duplicates.
    public func fetchListenDouyinFeed(
        count: Int = 18,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
        let half = max(8, (count + 1) / 2)
        async let douyinTabTask = try? fetchDouyinVideoTabFeed(count: half, playedMedia: playedMedia)
        async let listenTabTask = try? fetchListenVideoTabOnly(count: half, categoryID: nil, playedMedia: playedMedia)
        let douyinVideos = await douyinTabTask ?? []
        let listenVideos = await listenTabTask ?? []

        var seen = Set<String>()
        var combined: [QipaoTrack] = []
        let maxCount = max(douyinVideos.count, listenVideos.count)
        for idx in 0..<maxCount {
            if idx < douyinVideos.count, !douyinVideos[idx].id.isEmpty, seen.insert(douyinVideos[idx].id).inserted {
                combined.append(douyinVideos[idx])
            }
            if idx < listenVideos.count, !listenVideos[idx].id.isEmpty, seen.insert(listenVideos[idx].id).inserted {
                combined.append(listenVideos[idx])
            }
        }
        if combined.isEmpty {
            return try await fetchVideoPlaylistFeed(count: count, playedMedia: playedMedia)
        }
        return Array(combined.prefix(max(1, count)))
    }

    /// Fetches Qipao's Music Video (`video_playlist`) & Douyin `listen_video` (`listen-video-tab`) stream (`音乐视频与 MV`),
    /// interleaving 1:1 so both song-length MVs and 15–90 minute `听视频` compilations are immediately visible.
    public func fetchListenVideoFeed(
        count: Int = 18,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
        let half = max(6, (count + 1) / 2)
        async let mvTask = try? fetchVideoPlaylistFeed(count: half, playedMedia: playedMedia)
        async let listenTask = try? fetchListenVideoTabOnly(count: half + 2, categoryID: nil, playedMedia: playedMedia)
        let mvs = await mvTask ?? []
        let listenVideos = await listenTask ?? []

        // Prioritize genuine long compilations (`>= 10 min`) from listen-video-tab alongside MVs
        let longFirst = listenVideos.sorted { ($0.durationMs ?? 0) > ($1.durationMs ?? 0) }
        var seen = Set<String>()
        var combined: [QipaoTrack] = []
        let maxPairs = max(mvs.count, longFirst.count)
        for idx in 0..<maxPairs {
            if idx < mvs.count, !mvs[idx].id.isEmpty, seen.insert(mvs[idx].id).inserted {
                combined.append(mvs[idx])
            }
            if idx < longFirst.count, !longFirst[idx].id.isEmpty, seen.insert(longFirst[idx].id).inserted {
                combined.append(longFirst[idx])
            }
        }
        return Array(combined.prefix(max(1, count)))
    }

    private func fetchListenVideoTabOnly(
        count: Int,
        categoryID: Int64? = nil,
        playedMedia: [(id: String, type: String)],
        totalRequestCount: Int = 1
    ) async throws -> [QipaoTrack] {
        let nowSec = Int(Date().timeIntervalSince1970)
        var body: [String: Any] = [
            "count": count,
            "full_media": true,
            "total_request_count": max(1, totalRequestCount)
        ]
        if let categoryID, categoryID > 0 {
            body["feed_extra"] = ["category_id": categoryID]
        }
        if !playedMedia.isEmpty {
            let capped = Array(playedMedia.suffix(120))
            body["played_media"] = capped.map { [
                "id": $0.id,
                "type": Self.normalizedMediaType($0.type),
                "played_mills": 180_000,
                "play_timestamp": nowSec
            ] }
        }
        let resp: QipaoFeedSongTabResponse = try await client.postDictionary(
            "/luna/feed/listen-video-tab",
            body: body
        )
        return resp.tracks
    }

    /// `GET /luna/hashtag/recommend` — fetches official Qishui music community `#话题` topics (`#汽水开放麦`, `#回忆树洞`, etc.).
    public func fetchRecommendedHashtags() async throws -> [QipaoHashtagInfo] {
        let resp: QipaoHashtagRecommendResponse = try await client.get("/luna/hashtag/recommend")
        return resp.recommendHashtags
    }

    /// `GET /luna/hashtag/detail` — fetches topic description, stats, and community-curated tracks & stories for a `#话题`.
    public func fetchHashtagDetail(
        hashtagID: String,
        cursor: String = "0",
        count: Int = 24
    ) async throws -> QipaoHashtagDetailResponse {
        let safeCursor = cursor.isEmpty ? "0" : cursor
        return try await client.get(
            "/luna/hashtag/detail",
            query: [
                "hashtag_id": hashtagID,
                "cursor": safeCursor,
                "count": String(max(1, count))
            ]
        )
    }

    /// `POST /luna/pc/feed/radio/tracks` — fetches tracks for a `QipaoDiscoverRadio` station (`flow_type = 2`).
    public func fetchRadioTracks(
        radioID: String = "",
        cursor: String = "",
        flowType: Int = 2,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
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
        let resp: QipaoFeedSongTabResponse = try await client.postDictionary(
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
    ) async throws -> [QipaoTrack] {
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
        let resp: QipaoFeedSongTabResponse = try await client.postDictionary(
            "/luna/pc/media/related",
            body: body
        )
        return resp.tracks
    }
}

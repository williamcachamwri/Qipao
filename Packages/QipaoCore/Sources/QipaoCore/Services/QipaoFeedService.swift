import Foundation

/// 首页推荐、无限个性化漫游流、场景模式、歌单广场与相似电台服务
public final class QipaoFeedService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    public static func normalizedMediaType(_ raw: String) -> String {
        (raw == "ugc_video" || raw == "mv" || raw == "video") ? "video" : "track"
    }

    /// 拉取发现页精选歌单、心情电台与官方排行榜数据
    public func fetchDiscover(firstRequest: Bool = true) async throws -> QipaoDiscoverResponse {
        try await client.postDictionary(
            "/luna/pc/discover",
            body: [
                "first_request": firstRequest,
                "pc_new_discover_request": true
            ]
        )
    }

    /// 拉取官方个性化听歌场景与心情模式列表
    public func fetchFeedModes() async throws -> [QipaoSceneModeItem] {
        let resp: QipaoFeedModeResponse = try await client.postDictionary(
            "/luna/pc/feed/mode",
            body: [:]
        )
        return resp.allSceneModes
    }

    /// 排除已有电台并加载更多发现页心情与曲风电台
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

    /// 拉取歌单广场分类标签与对应分类下的精选歌单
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

    /// 拉取个性化推荐漫游流并在混排模式下自然穿插音乐视频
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

    /// 判断当前场景模式是否适合穿插音乐视频（助眠与专注模式除外）
    public static func supportsVideoMixing(sceneMode: QipaoSceneModeItem?) -> Bool {
        guard let sceneMode else { return true }
        let title = sceneMode.title
        if title.contains("助眠") || title.contains("专注") || title.contains("学习") || title.contains("冥想") {
            return false
        }
        return true
    }

    /// 按一比二自然节奏将音乐视频穿插进音频推荐序列并注册内联播放流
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
            // 首曲之后立即插入首支视频，随后按固定步长均匀穿插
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

    /// 拉取单曲时长级别的音乐视频混排流并自动去重已播媒体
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

    /// 拉取官方听视频分类标签与精选内容模块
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

    /// 按分类筛选拉取听视频与听抖音长短视频推荐流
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
        // 窄分类单次返回不足三条新视频时从抖音视频流自动补足
        if accumulated.count < 3, let moreDouyin = try? await fetchDouyinVideoTabFeed(count: max(8, count), playedMedia: excluded) {
            for item in moreDouyin where !item.id.isEmpty && excludedIDs.insert(item.id).inserted {
                accumulated.append(item)
                if accumulated.count >= targetNewCount { break }
            }
        }
        return accumulated
    }

    /// 拉取带话题标签与创作者信息的官方听抖音视频流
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

    /// 融合抖音中短视频与精选长合集的听抖音综合推荐流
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

    /// 一比一交替混排单曲音乐短片与长视频合集的音乐视频推荐流
    public func fetchListenVideoFeed(
        count: Int = 18,
        playedMedia: [(id: String, type: String)] = []
    ) async throws -> [QipaoTrack] {
        let half = max(6, (count + 1) / 2)
        async let mvTask = try? fetchVideoPlaylistFeed(count: half, playedMedia: playedMedia)
        async let listenTask = try? fetchListenVideoTabOnly(count: half + 2, categoryID: nil, playedMedia: playedMedia)
        let mvs = await mvTask ?? []
        let listenVideos = await listenTask ?? []

        // 优先置顶十分钟以上的真正长视频合集与音乐短片交替呈现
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

    /// 拉取汽水音乐社区官方推荐话题列表
    public func fetchRecommendedHashtags() async throws -> [QipaoHashtagInfo] {
        let resp: QipaoHashtagRecommendResponse = try await client.get("/luna/hashtag/recommend")
        return resp.recommendHashtags
    }

    /// 拉取指定社区话题的简介、热度统计与精选歌单故事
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

    /// 拉取指定心情或曲风电台的曲目序列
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

    /// 拉取种子歌曲或歌手的相似推荐曲目以驱动无限漫游与歌手电台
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

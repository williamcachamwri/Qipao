import Foundation
import Support

/// Resource breakdown returned on system/cloud playlists (`resource_cnt`: `track_cnt` + `ugc_video_cnt`).
public struct QipaoPlaylistResourceCount: Codable, Equatable, Hashable, Sendable {
    public var trackCount: Int?
    public var ugcVideoCount: Int?
    public var mvCount: Int?
    public var ugcClipCount: Int?

    enum CodingKeys: String, CodingKey {
        case trackCount = "track_cnt"
        case ugcVideoCount = "ugc_video_cnt"
        case mvCount = "mv_cnt"
        case ugcClipCount = "ugc_clip_cnt"
    }

    public init(trackCount: Int? = nil, ugcVideoCount: Int? = nil, mvCount: Int? = nil, ugcClipCount: Int? = nil) {
        self.trackCount = trackCount
        self.ugcVideoCount = ugcVideoCount
        self.mvCount = mvCount
        self.ugcClipCount = ugcClipCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.trackCount = QipaoFlexibleDecode.int(from: c, forKey: .trackCount)
        self.ugcVideoCount = QipaoFlexibleDecode.int(from: c, forKey: .ugcVideoCount)
        self.mvCount = QipaoFlexibleDecode.int(from: c, forKey: .mvCount)
        self.ugcClipCount = QipaoFlexibleDecode.int(from: c, forKey: .ugcClipCount)
    }

    public var totalCount: Int {
        (trackCount ?? 0) + (ugcVideoCount ?? 0) + (mvCount ?? 0) + (ugcClipCount ?? 0)
    }
}

/// Qipao playlist entity (`playlists[]` / `playlist`).
public struct QipaoPlaylist: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var desc: String?
    public var countTracks: Int?
    public var urlCover: QipaoURLInfo?
    public var owner: QipaoUserProfile?
    public var isPrivate: Bool?
    public var type: Int?
    public var stats: QipaoTrackStats?
    public var resourceCount: QipaoPlaylistResourceCount?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case desc
        case countTracks = "count_tracks"
        case urlCover = "url_cover"
        case owner
        case isPrivate = "is_private"
        case type
        case stats
        case resourceCount = "resource_cnt"
    }

    public init(
        id: String,
        title: String,
        desc: String? = nil,
        countTracks: Int? = nil,
        urlCover: QipaoURLInfo? = nil,
        owner: QipaoUserProfile? = nil,
        isPrivate: Bool? = nil,
        type: Int? = nil,
        stats: QipaoTrackStats? = nil,
        resourceCount: QipaoPlaylistResourceCount? = nil
    ) {
        self.id = id
        self.title = title
        self.desc = desc
        self.countTracks = countTracks
        self.urlCover = urlCover
        self.owner = owner
        self.isPrivate = isPrivate
        self.type = type
        self.stats = stats
        self.resourceCount = resourceCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.title = (try? c.decode(String.self, forKey: .title)) ?? ""
        self.desc = try? c.decodeIfPresent(String.self, forKey: .desc)
        let rawCountTracks = QipaoFlexibleDecode.int(from: c, forKey: .countTracks)
        self.urlCover = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .urlCover)
        self.owner = try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .owner)
        self.isPrivate = QipaoFlexibleDecode.bool(from: c, forKey: .isPrivate)
        self.type = QipaoFlexibleDecode.int(from: c, forKey: .type)
        let decodedStats = try? c.decodeIfPresent(QipaoTrackStats.self, forKey: .stats)
        let decodedResCnt = try? c.decodeIfPresent(QipaoPlaylistResourceCount.self, forKey: .resourceCount)
        self.stats = decodedStats
        self.resourceCount = decodedResCnt

        // On `我喜欢的音乐` (`type == 1`), `count_tracks` is a legacy subset counter while `stats.count_visible`
        // (`resource_cnt.track_cnt + ugc_video_cnt`, e.g. `441 + 54 = 495`) holds the true total visible items on Qishui Mobile.
        let resSum = decodedResCnt?.totalCount ?? 0
        let visCnt = decodedStats?.countVisible ?? 0
        let bestVisible = max(visCnt, resSum)
        if bestVisible > 0, (rawCountTracks == nil || bestVisible > (rawCountTracks ?? 0)) {
            self.countTracks = bestVisible
        } else {
            self.countTracks = rawCountTracks
        }
    }

    public var coverURL: URL? {
        urlCover?.resolvedURL(sidePixels: 640)
    }

    /// Qipao marks the user's built-in "我喜欢的音乐" (Liked Songs) playlist with `title == "我喜欢的音乐"` or `type == 1`.
    public var isFavoritePlaylist: Bool {
        title.contains("喜欢") || type == 1
    }

    /// System Douyin-synced playlists (`抖音收藏的音乐` `type == 4` or `抖音收藏` `type == 10`) managed automatically by Douyin sync.
    public var isSystemSyncedPlaylist: Bool {
        type == 4 || type == 10 || title == "抖音收藏的音乐" || title == "抖音收藏"
    }

    /// Translates built-in system playlist titles (`我喜欢的音乐`, `抖音收藏的音乐`) while preserving user-named playlists.
    public var localizedTitle: String {
        if title == "我喜欢的音乐" || title == "抖音收藏的音乐" {
            return QipaoL10n.s(title)
        }
        return title
    }
}

public struct QipaoMyPlaylistsResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var playlists: [QipaoPlaylist]?
    public var totalNum: Int?
    public var hasMore: Bool?
    public var cursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case playlists
        case totalNum = "total_num"
        case hasMore = "has_more"
        case cursor
    }
}

public struct QipaoPlaylistDetailResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var playlist: QipaoPlaylist?
    public var mediaResources: [QipaoMediaEnvelope]?
    public var hasMore: Bool?
    public var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case playlist
        case mediaResources = "media_resources"
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
    }

    public var tracks: [QipaoTrack] {
        (mediaResources ?? []).compactMap(\.resolvedTrack)
    }
}

public struct QipaoCreatePlaylistResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var playlist: QipaoPlaylist?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case playlist
    }
}

/// Collected playlist, album, or artist item returned by `GET /luna/pc/me/collection/mixed` and `GET /luna/pc/user/collection/mixed`.
public struct QipaoMixedCollectionItem: Codable, Equatable, Identifiable, Sendable {
    public var playlist: QipaoPlaylist?
    public var album: QipaoAlbum?
    public var artist: QipaoArtist?

    enum CodingKeys: String, CodingKey {
        case playlist
        case album
        case artist
    }

    public init(playlist: QipaoPlaylist? = nil, album: QipaoAlbum? = nil, artist: QipaoArtist? = nil) {
        self.playlist = playlist
        self.album = album
        self.artist = artist
    }

    public var id: String {
        if let pid = playlist?.id, !pid.isEmpty { return "playlist:\(pid)" }
        if let aid = album?.id, !aid.isEmpty { return "album:\(aid)" }
        if let arid = artist?.id, !arid.isEmpty { return "artist:\(arid)" }
        return UUID().uuidString
    }
}

public struct QipaoMixedCollectionsResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var mixedCollections: [QipaoMixedCollectionItem]?
    public var hasMore: Bool?
    public var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case mixedCollections = "mixed_collections"
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.mixedCollections = try? c.decodeIfPresent([QipaoMixedCollectionItem].self, forKey: .mixedCollections)
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.nextCursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
    }
}

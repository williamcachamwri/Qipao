import Foundation
import Support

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

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case desc
        case countTracks = "count_tracks"
        case urlCover = "url_cover"
        case owner
        case isPrivate = "is_private"
        case type
    }

    public init(
        id: String,
        title: String,
        desc: String? = nil,
        countTracks: Int? = nil,
        urlCover: QipaoURLInfo? = nil,
        owner: QipaoUserProfile? = nil,
        isPrivate: Bool? = nil,
        type: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.desc = desc
        self.countTracks = countTracks
        self.urlCover = urlCover
        self.owner = owner
        self.isPrivate = isPrivate
        self.type = type
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.title = (try? c.decode(String.self, forKey: .title)) ?? ""
        self.desc = try? c.decodeIfPresent(String.self, forKey: .desc)
        self.countTracks = QipaoFlexibleDecode.int(from: c, forKey: .countTracks)
        self.urlCover = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .urlCover)
        self.owner = try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .owner)
        self.isPrivate = QipaoFlexibleDecode.bool(from: c, forKey: .isPrivate)
        self.type = QipaoFlexibleDecode.int(from: c, forKey: .type)
    }

    public var coverURL: URL? {
        urlCover?.resolvedURL(sidePixels: 640)
    }

    /// Qipao marks the user's built-in "我喜欢的音乐" (Liked Songs) playlist with `title == "我喜欢的音乐"` or `type == 1` / first playlist.
    public var isFavoritePlaylist: Bool {
        title.contains("喜欢") || type == 1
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

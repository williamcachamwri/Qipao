import Foundation

/// Qishui playlist entity (`playlists[]` / `playlist`).
public struct QishuiPlaylist: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var desc: String?
    public var countTracks: Int?
    public var urlCover: QishuiURLInfo?
    public var owner: QishuiUserProfile?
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
        urlCover: QishuiURLInfo? = nil,
        owner: QishuiUserProfile? = nil,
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
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.title = (try? c.decode(String.self, forKey: .title)) ?? ""
        self.desc = try? c.decodeIfPresent(String.self, forKey: .desc)
        self.countTracks = try? c.decodeIfPresent(Int.self, forKey: .countTracks)
        self.urlCover = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .urlCover)
        self.owner = try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .owner)
        self.isPrivate = try? c.decodeIfPresent(Bool.self, forKey: .isPrivate)
        self.type = try? c.decodeIfPresent(Int.self, forKey: .type)
    }

    public var coverURL: URL? {
        urlCover?.resolvedURL(sidePixels: 640)
    }

    /// Qishui marks the user's built-in "我喜欢的音乐" (Liked Songs) playlist with `title == "我喜欢的音乐"` or `type == 1` / first playlist.
    public var isFavoritePlaylist: Bool {
        title.contains("喜欢") || type == 1
    }
}

public struct QishuiMyPlaylistsResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var playlists: [QishuiPlaylist]?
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

public struct QishuiPlaylistDetailResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var playlist: QishuiPlaylist?
    public var mediaResources: [QishuiMediaEnvelope]?
    public var hasMore: Bool?
    public var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case playlist
        case mediaResources = "media_resources"
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
    }

    public var tracks: [QishuiTrack] {
        (mediaResources ?? []).compactMap(\.resolvedTrack)
    }
}

public struct QishuiCreatePlaylistResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var playlist: QishuiPlaylist?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case playlist
    }
}

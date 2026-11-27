import Foundation

/// Qishui artist entity (`artists[]` / `/luna/pc/artists/{artist_id}`).
public struct QishuiArtist: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var urlAvatar: QishuiURLInfo?
    public var countTracks: Int?
    public var countAlbums: Int?
    public var briefIntro: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case urlAvatar = "url_avatar"
        case countTracks = "count_tracks"
        case countAlbums = "count_albums"
        case briefIntro = "brief_intro"
    }

    public init(
        id: String,
        name: String,
        urlAvatar: QishuiURLInfo? = nil,
        countTracks: Int? = nil,
        countAlbums: Int? = nil,
        briefIntro: String? = nil
    ) {
        self.id = id
        self.name = name
        self.urlAvatar = urlAvatar
        self.countTracks = countTracks
        self.countAlbums = countAlbums
        self.briefIntro = briefIntro
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.urlAvatar = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .urlAvatar)
        self.countTracks = try? c.decodeIfPresent(Int.self, forKey: .countTracks)
        self.countAlbums = try? c.decodeIfPresent(Int.self, forKey: .countAlbums)
        self.briefIntro = try? c.decodeIfPresent(String.self, forKey: .briefIntro)
    }

    public var avatarURL: URL? {
        urlAvatar?.resolvedURL(sidePixels: 512)
    }
}

public struct QishuiArtistDetailResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var artist: QishuiArtist?
    public var hotTracks: [QishuiTrack]?
    public var albums: [QishuiAlbum]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case artist
        case hotTracks = "hot_tracks"
        case albums
    }
}

public struct QishuiArtistTracksResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var tracks: [QishuiTrack]?
    public var hasMore: Bool?
    public var cursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case tracks
        case hasMore = "has_more"
        case cursor
    }
}

public struct QishuiArtistAlbumsResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var albums: [QishuiAlbum]?
    public var hasMore: Bool?
    public var cursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case albums
        case hasMore = "has_more"
        case cursor
    }
}

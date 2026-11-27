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
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.urlAvatar = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .urlAvatar)
        self.countTracks = QishuiFlexibleDecode.int(from: c, forKey: .countTracks)
        self.countAlbums = QishuiFlexibleDecode.int(from: c, forKey: .countAlbums)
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
    public var hotMVs: [QishuiVideo]?
    public var albums: [QishuiAlbum]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case artist
        case artistInfo = "artist_info"
        case hotTracks = "hot_tracks"
        case hotMVs = "hot_mvs"
        case albums
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.artist = (try? c.decodeIfPresent(QishuiArtist.self, forKey: .artist))
            ?? (try? c.decodeIfPresent(QishuiArtist.self, forKey: .artistInfo))
        self.hotTracks = try? c.decodeIfPresent([QishuiTrack].self, forKey: .hotTracks)
        self.hotMVs = try? c.decodeIfPresent([QishuiVideo].self, forKey: .hotMVs)
        self.albums = try? c.decodeIfPresent([QishuiAlbum].self, forKey: .albums)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(artist, forKey: .artist)
        try c.encodeIfPresent(hotTracks, forKey: .hotTracks)
        try c.encodeIfPresent(hotMVs, forKey: .hotMVs)
        try c.encodeIfPresent(albums, forKey: .albums)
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

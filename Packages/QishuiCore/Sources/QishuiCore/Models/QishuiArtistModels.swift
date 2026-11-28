import Foundation

/// Embedded user uploader metadata on `ugc_video` / `ugc_clip` artist entries (`artist.user_info`).
public struct QishuiArtistUserInfo: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var nickname: String
    public var mediumAvatarURL: QishuiURLInfo?

    enum CodingKeys: String, CodingKey {
        case id
        case nickname
        case mediumAvatarURL = "medium_avatar_url"
    }

    public init(id: String = "", nickname: String = "", mediumAvatarURL: QishuiURLInfo? = nil) {
        self.id = id
        self.nickname = nickname
        self.mediumAvatarURL = mediumAvatarURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.nickname = (try? c.decodeIfPresent(String.self, forKey: .nickname)) ?? ""
        self.mediumAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .mediumAvatarURL)
    }
}

/// Rich artist biographical metadata returned by `GET /luna/artists/{artist_id}` (`artist_info.artist_profile`).
public struct QishuiArtistProfile: Codable, Equatable, Hashable, Sendable {
    public struct Career: Codable, Equatable, Hashable, Sendable {
        public var occupations: [String]?
    }

    public var intro: String?
    public var nationality: String?
    public var fullDisplayName: String?
    public var occupations: [String]?

    enum CodingKeys: String, CodingKey {
        case intro
        case nationality
        case fullDisplayName = "full_display_name"
        case career
    }

    public init(
        intro: String? = nil,
        nationality: String? = nil,
        fullDisplayName: String? = nil,
        occupations: [String]? = nil
    ) {
        self.intro = intro
        self.nationality = nationality
        self.fullDisplayName = fullDisplayName
        self.occupations = occupations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.intro = try? c.decodeIfPresent(String.self, forKey: .intro)
        self.nationality = try? c.decodeIfPresent(String.self, forKey: .nationality)
        self.fullDisplayName = try? c.decodeIfPresent(String.self, forKey: .fullDisplayName)
        let career = try? c.decodeIfPresent(Career.self, forKey: .career)
        self.occupations = career?.occupations
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(intro, forKey: .intro)
        try c.encodeIfPresent(nationality, forKey: .nationality)
        try c.encodeIfPresent(fullDisplayName, forKey: .fullDisplayName)
        if let occupations {
            try c.encode(Career(occupations: occupations), forKey: .career)
        }
    }
}

public struct QishuiArtistStats: Codable, Equatable, Hashable, Sendable {
    public var countCollected: Int?

    enum CodingKeys: String, CodingKey {
        case countCollected = "count_collected"
    }

    public init(countCollected: Int? = nil) {
        self.countCollected = countCollected
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.countCollected = QishuiFlexibleDecode.int(from: c, forKey: .countCollected)
    }
}

/// Qishui artist entity (`artists[]` / `/luna/artists/{artist_id}`).
public struct QishuiArtist: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var urlAvatar: QishuiURLInfo?
    public var countTracks: Int?
    public var countAlbums: Int?
    public var briefIntro: String?
    public var userInfo: QishuiArtistUserInfo?
    public var artistProfile: QishuiArtistProfile?
    public var stats: QishuiArtistStats?
    public var totalListenDurationMs: Int?
    public var consecutiveListenDays: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case urlAvatar = "url_avatar"
        case countTracks = "count_tracks"
        case countAlbums = "count_albums"
        case briefIntro = "brief_intro"
        case userInfo = "user_info"
        case artistProfile = "artist_profile"
        case stats
        case totalListenDurationMs = "total_listen_duration_ms"
        case consecutiveListenDays = "consecutive_listen_days"
    }

    public init(
        id: String,
        name: String,
        urlAvatar: QishuiURLInfo? = nil,
        countTracks: Int? = nil,
        countAlbums: Int? = nil,
        briefIntro: String? = nil,
        userInfo: QishuiArtistUserInfo? = nil,
        artistProfile: QishuiArtistProfile? = nil,
        stats: QishuiArtistStats? = nil,
        totalListenDurationMs: Int? = nil,
        consecutiveListenDays: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.urlAvatar = urlAvatar
        self.countTracks = countTracks
        self.countAlbums = countAlbums
        self.briefIntro = briefIntro
        self.userInfo = userInfo
        self.artistProfile = artistProfile
        self.stats = stats
        self.totalListenDurationMs = totalListenDurationMs
        self.consecutiveListenDays = consecutiveListenDays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedUser = try? c.decodeIfPresent(QishuiArtistUserInfo.self, forKey: .userInfo)
        self.userInfo = decodedUser
        let rawID = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.id = rawID.isEmpty ? (decodedUser?.id ?? "") : rawID
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = rawName.isEmpty ? (decodedUser?.nickname ?? "") : rawName
        self.urlAvatar = (try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .urlAvatar)) ?? decodedUser?.mediumAvatarURL
        self.countTracks = QishuiFlexibleDecode.int(from: c, forKey: .countTracks)
        self.countAlbums = QishuiFlexibleDecode.int(from: c, forKey: .countAlbums)
        self.briefIntro = try? c.decodeIfPresent(String.self, forKey: .briefIntro)
        self.artistProfile = try? c.decodeIfPresent(QishuiArtistProfile.self, forKey: .artistProfile)
        self.stats = try? c.decodeIfPresent(QishuiArtistStats.self, forKey: .stats)
        self.totalListenDurationMs = QishuiFlexibleDecode.int(from: c, forKey: .totalListenDurationMs)
        self.consecutiveListenDays = QishuiFlexibleDecode.int(from: c, forKey: .consecutiveListenDays)
    }

    public var avatarURL: URL? {
        urlAvatar?.resolvedURL(sidePixels: 512)
    }

    public var resolvedIntro: String? {
        if let profileIntro = artistProfile?.intro?.trimmingCharacters(in: .whitespacesAndNewlines),
           !profileIntro.isEmpty {
            return profileIntro
        }
        if let brief = briefIntro?.trimmingCharacters(in: .whitespacesAndNewlines),
           !brief.isEmpty {
            return brief
        }
        return nil
    }

    public var followerCount: Int? {
        stats?.countCollected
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
        case nextCursor = "next_cursor"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.tracks = try? c.decodeIfPresent([QishuiTrack].self, forKey: .tracks)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QishuiFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QishuiFlexibleDecode.string(from: c, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(tracks, forKey: .tracks)
        try c.encodeIfPresent(hasMore, forKey: .hasMore)
        try c.encodeIfPresent(cursor, forKey: .cursor)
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
        case nextCursor = "next_cursor"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.albums = try? c.decodeIfPresent([QishuiAlbum].self, forKey: .albums)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QishuiFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QishuiFlexibleDecode.string(from: c, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(albums, forKey: .albums)
        try c.encodeIfPresent(hasMore, forKey: .hasMore)
        try c.encodeIfPresent(cursor, forKey: .cursor)
    }
}

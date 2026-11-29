import Foundation

/// Embedded user uploader metadata on `ugc_video` / `ugc_clip` artist entries (`artist.user_info`).
public struct QipaoArtistUserInfo: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var artistID: String?
    public var nickname: String
    public var mediumAvatarURL: QipaoURLInfo?
    public var thumbAvatarURL: QipaoURLInfo?

    enum CodingKeys: String, CodingKey {
        case id
        case artistID = "artist_id"
        case nickname
        case mediumAvatarURL = "medium_avatar_url"
        case thumbAvatarURL = "thumb_avatar_url"
    }

    public init(
        id: String = "",
        artistID: String? = nil,
        nickname: String = "",
        mediumAvatarURL: QipaoURLInfo? = nil,
        thumbAvatarURL: QipaoURLInfo? = nil
    ) {
        self.id = id
        self.artistID = artistID
        self.nickname = nickname
        self.mediumAvatarURL = mediumAvatarURL
        self.thumbAvatarURL = thumbAvatarURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.artistID = QipaoFlexibleDecode.string(from: c, forKey: .artistID)
        self.nickname = (try? c.decodeIfPresent(String.self, forKey: .nickname)) ?? ""
        self.mediumAvatarURL = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .mediumAvatarURL)
        self.thumbAvatarURL = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .thumbAvatarURL)
    }
}

/// Rich artist biographical metadata returned by `GET /luna/artists/{artist_id}` (`artist_info.artist_profile`).
public struct QipaoArtistProfile: Codable, Equatable, Hashable, Sendable {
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

public struct QipaoArtistStats: Codable, Equatable, Hashable, Sendable {
    public var countCollected: Int?

    enum CodingKeys: String, CodingKey {
        case countCollected = "count_collected"
    }

    public init(countCollected: Int? = nil) {
        self.countCollected = countCollected
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.countCollected = QipaoFlexibleDecode.int(from: c, forKey: .countCollected)
    }
}

/// Qipao artist entity (`artists[]` / `/luna/artists/{artist_id}`).
public struct QipaoArtist: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var urlAvatar: QipaoURLInfo?
    public var countTracks: Int?
    public var countAlbums: Int?
    public var briefIntro: String?
    public var userInfo: QipaoArtistUserInfo?
    public var artistProfile: QipaoArtistProfile?
    public var stats: QipaoArtistStats?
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
        urlAvatar: QipaoURLInfo? = nil,
        countTracks: Int? = nil,
        countAlbums: Int? = nil,
        briefIntro: String? = nil,
        userInfo: QipaoArtistUserInfo? = nil,
        artistProfile: QipaoArtistProfile? = nil,
        stats: QipaoArtistStats? = nil,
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
        let decodedUser = try? c.decodeIfPresent(QipaoArtistUserInfo.self, forKey: .userInfo)
        self.userInfo = decodedUser
        let rawID = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        let fallbackArtistID = decodedUser?.artistID ?? ""
        self.id = !rawID.isEmpty ? rawID : (!fallbackArtistID.isEmpty ? fallbackArtistID : (decodedUser?.id ?? ""))
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = rawName.isEmpty ? (decodedUser?.nickname ?? "") : rawName
        self.urlAvatar = (try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .urlAvatar))
            ?? decodedUser?.mediumAvatarURL
            ?? decodedUser?.thumbAvatarURL
        self.countTracks = QipaoFlexibleDecode.int(from: c, forKey: .countTracks)
        self.countAlbums = QipaoFlexibleDecode.int(from: c, forKey: .countAlbums)
        self.briefIntro = try? c.decodeIfPresent(String.self, forKey: .briefIntro)
        self.artistProfile = try? c.decodeIfPresent(QipaoArtistProfile.self, forKey: .artistProfile)
        self.stats = try? c.decodeIfPresent(QipaoArtistStats.self, forKey: .stats)
        self.totalListenDurationMs = QipaoFlexibleDecode.int(from: c, forKey: .totalListenDurationMs)
        self.consecutiveListenDays = QipaoFlexibleDecode.int(from: c, forKey: .consecutiveListenDays)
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

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return userInfo?.nickname.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// True when this creator comes from a Douyin/Qishui UGC video user account without a dedicated music-artist catalog ID.
    public var isPureUserCreator: Bool {
        guard let u = userInfo, !u.id.isEmpty else { return false }
        let hasArtistID = !(u.artistID ?? "").isEmpty || (id != u.id && !id.isEmpty)
        return !hasArtistID && (countTracks ?? 0) == 0 && artistProfile == nil
    }

    public func asUserProfile() -> QipaoUserProfile {
        let uid = (userInfo?.id.isEmpty == false) ? userInfo!.id : id
        return QipaoUserProfile(
            id: uid,
            nickname: displayName,
            mediumAvatarURL: userInfo?.mediumAvatarURL ?? urlAvatar,
            thumbAvatarURL: userInfo?.thumbAvatarURL ?? urlAvatar
        )
    }
}

public struct QipaoArtistDetailResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var artist: QipaoArtist?
    public var hotTracks: [QipaoTrack]?
    public var hotMVs: [QipaoVideo]?
    public var albums: [QipaoAlbum]?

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
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.artist = (try? c.decodeIfPresent(QipaoArtist.self, forKey: .artist))
            ?? (try? c.decodeIfPresent(QipaoArtist.self, forKey: .artistInfo))
        self.hotTracks = try? c.decodeIfPresent([QipaoTrack].self, forKey: .hotTracks)
        self.hotMVs = try? c.decodeIfPresent([QipaoVideo].self, forKey: .hotMVs)
        self.albums = try? c.decodeIfPresent([QipaoAlbum].self, forKey: .albums)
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

public struct QipaoArtistTracksResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var tracks: [QipaoTrack]?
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
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.tracks = try? c.decodeIfPresent([QipaoTrack].self, forKey: .tracks)
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QipaoFlexibleDecode.string(from: c, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(tracks, forKey: .tracks)
        try c.encodeIfPresent(hasMore, forKey: .hasMore)
        try c.encodeIfPresent(cursor, forKey: .cursor)
    }
}

public struct QipaoArtistAlbumsResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var albums: [QipaoAlbum]?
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
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.albums = try? c.decodeIfPresent([QipaoAlbum].self, forKey: .albums)
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QipaoFlexibleDecode.string(from: c, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(albums, forKey: .albums)
        try c.encodeIfPresent(hasMore, forKey: .hasMore)
        try c.encodeIfPresent(cursor, forKey: .cursor)
    }
}

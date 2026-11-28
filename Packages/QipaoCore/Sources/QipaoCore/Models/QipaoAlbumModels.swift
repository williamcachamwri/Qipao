import Foundation

/// Qipao album entity (`album` / `/luna/pc/albums/{album_id}`).
public struct QipaoAlbum: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var releaseDate: Int64?
    public var urlCover: QipaoURLInfo?
    public var urlPlayerBg: QipaoURLInfo?
    public var backgroundColor: String?
    public var artists: [QipaoArtist]?
    public var countTracks: Int?
    public var desc: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case releaseDate = "release_date"
        case urlCover = "url_cover"
        case urlPlayerBg = "url_player_bg"
        case backgroundColor = "background_color"
        case artists
        case countTracks = "count_tracks"
        case desc
    }

    public init(
        id: String,
        name: String,
        releaseDate: Int64? = nil,
        urlCover: QipaoURLInfo? = nil,
        urlPlayerBg: QipaoURLInfo? = nil,
        backgroundColor: String? = nil,
        artists: [QipaoArtist]? = nil,
        countTracks: Int? = nil,
        desc: String? = nil
    ) {
        self.id = id
        self.name = name
        self.releaseDate = releaseDate
        self.urlCover = urlCover
        self.urlPlayerBg = urlPlayerBg
        self.backgroundColor = backgroundColor
        self.artists = artists
        self.countTracks = countTracks
        self.desc = desc
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.releaseDate = QipaoFlexibleDecode.int64(from: c, forKey: .releaseDate)
        self.urlCover = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .urlCover)
        self.urlPlayerBg = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .urlPlayerBg)
        self.backgroundColor = try? c.decodeIfPresent(String.self, forKey: .backgroundColor)
        self.artists = try? c.decodeIfPresent([QipaoArtist].self, forKey: .artists)
        self.countTracks = QipaoFlexibleDecode.int(from: c, forKey: .countTracks)
        self.desc = try? c.decodeIfPresent(String.self, forKey: .desc)
    }

    public var coverURL: URL? {
        urlCover?.resolvedURL(sidePixels: 640)
    }

    public var artistDisplayName: String {
        let names = (artists ?? []).map(\.name).filter { !$0.isEmpty }
        return names.joined(separator: " / ")
    }
}

public struct QipaoAlbumDetailResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var album: QipaoAlbum?
    public var tracks: [QipaoTrack]?
    public var mvs: [QipaoVideo]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case album
        case tracks
        case mvs
    }

    public var allPlayableTracks: [QipaoTrack] {
        let mvTracks = (mvs ?? []).compactMap { $0.asPlayableTrack() }
        return (tracks ?? []) + mvTracks
    }
}

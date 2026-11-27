import Foundation

/// Qishui album entity (`album` / `/luna/pc/albums/{album_id}`).
public struct QishuiAlbum: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var releaseDate: Int64?
    public var urlCover: QishuiURLInfo?
    public var urlPlayerBg: QishuiURLInfo?
    public var backgroundColor: String?
    public var artists: [QishuiArtist]?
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
        urlCover: QishuiURLInfo? = nil,
        urlPlayerBg: QishuiURLInfo? = nil,
        backgroundColor: String? = nil,
        artists: [QishuiArtist]? = nil,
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
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.releaseDate = QishuiFlexibleDecode.int64(from: c, forKey: .releaseDate)
        self.urlCover = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .urlCover)
        self.urlPlayerBg = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .urlPlayerBg)
        self.backgroundColor = try? c.decodeIfPresent(String.self, forKey: .backgroundColor)
        self.artists = try? c.decodeIfPresent([QishuiArtist].self, forKey: .artists)
        self.countTracks = QishuiFlexibleDecode.int(from: c, forKey: .countTracks)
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

public struct QishuiAlbumDetailResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var album: QishuiAlbum?
    public var tracks: [QishuiTrack]?
    public var mvs: [QishuiVideo]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case album
        case tracks
        case mvs
    }

    public var allPlayableTracks: [QishuiTrack] {
        let mvTracks = (mvs ?? []).compactMap { $0.asPlayableTrack() }
        return (tracks ?? []) + mvTracks
    }
}

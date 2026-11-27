import Foundation

/// Search category supported by `GET /luna/pc/search/{search_type}`.
public enum QishuiSearchType: String, CaseIterable, Identifiable, Sendable {
    case track = "track"
    case playlist = "playlist"
    case album = "album"
    case artist = "artist"

    public var id: String { rawValue }
}

/// Live search suggestion item from `GET /luna/pc/sug`.
public struct QishuiSugItem: Codable, Equatable, Identifiable, Sendable {
    public var suggestion: String
    public var contentType: String?
    public var groupID: String?

    public var id: String { "\(contentType ?? "q"):\(suggestion)" }

    enum CodingKeys: String, CodingKey {
        case suggestion
        case contentType = "content_type"
        case groupID = "group_id"
    }
}

public struct QishuiSugResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var sugs: [QishuiSugItem]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case sugs
    }
}

/// Response from `GET /luna/pc/search/{search_type}`.
public struct QishuiSearchResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var resultGroups: [QishuiSearchResultGroup]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case resultGroups = "result_groups"
    }

    public var tracks: [QishuiTrack] {
        (resultGroups ?? []).flatMap { $0.data ?? [] }.compactMap { $0.entity?.track }
    }

    public var playlists: [QishuiPlaylist] {
        (resultGroups ?? []).flatMap { $0.data ?? [] }.compactMap { $0.entity?.playlist }
    }

    public var albums: [QishuiAlbum] {
        (resultGroups ?? []).flatMap { $0.data ?? [] }.compactMap { $0.entity?.album }
    }

    public var artists: [QishuiArtist] {
        (resultGroups ?? []).flatMap { $0.data ?? [] }.compactMap { $0.entity?.artist }
    }

    public var nextCursor: String? {
        resultGroups?.first?.nextCursor
    }

    public var hasMore: Bool {
        resultGroups?.first?.hasMore ?? false
    }
}

public struct QishuiSearchResultGroup: Codable, Sendable {
    public var id: String?
    public var nextCursor: String?
    public var hasMore: Bool?
    public var data: [QishuiSearchResultEntry]?

    enum CodingKeys: String, CodingKey {
        case id
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
        case data
    }
}

public struct QishuiSearchResultEntry: Codable, Sendable {
    public var entity: Entity?

    public struct Entity: Codable, Sendable {
        public var track: QishuiTrack?
        public var playlist: QishuiPlaylist?
        public var album: QishuiAlbum?
        public var artist: QishuiArtist?
    }
}

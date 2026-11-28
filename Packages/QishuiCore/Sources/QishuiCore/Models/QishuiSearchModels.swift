import Foundation
import Support

/// Search category supported by `GET /luna/pc/search/{search_type}`.
public enum QishuiSearchType: String, CaseIterable, Identifiable, Sendable {
    case all = "all"
    case track = "track"
    case playlist = "playlist"
    case album = "album"
    case artist = "artist"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .all: return QishuiL10n.s("综合")
        case .track: return QishuiL10n.s("单曲")
        case .playlist: return QishuiL10n.s("歌单")
        case .album: return QishuiL10n.s("专辑")
        case .artist: return QishuiL10n.s("歌手")
        }
    }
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
        var seen = Set<String>()
        var out: [QishuiTrack] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let tr = entry.entity?.resolvedTrack, !tr.id.isEmpty, seen.insert(tr.id).inserted {
                    out.append(tr)
                }
            }
        }
        return out
    }

    public var playlists: [QishuiPlaylist] {
        var seen = Set<String>()
        var out: [QishuiPlaylist] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let pl = entry.entity?.playlist, !pl.id.isEmpty, seen.insert(pl.id).inserted {
                    out.append(pl)
                }
            }
        }
        return out
    }

    public var albums: [QishuiAlbum] {
        var seen = Set<String>()
        var out: [QishuiAlbum] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let alb = entry.entity?.album, !alb.id.isEmpty, seen.insert(alb.id).inserted {
                    out.append(alb)
                }
            }
        }
        return out
    }

    public var artists: [QishuiArtist] {
        var seen = Set<String>()
        var out: [QishuiArtist] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let art = entry.entity?.artist, !art.id.isEmpty, seen.insert(art.id).inserted {
                    out.append(art)
                }
            }
        }
        return out
    }

    public var nextCursor: String? {
        resultGroups?.compactMap(\.nextCursor).first { !$0.isEmpty }
    }

    public var hasMore: Bool {
        resultGroups?.contains { $0.hasMore == true } ?? false
    }
}

public struct QishuiSearchResultGroup: Codable, Sendable {
    public var id: String?
    public var displayTitle: String?
    public var nextCursor: String?
    public var hasMore: Bool?
    public var data: [QishuiSearchResultEntry]?

    enum CodingKeys: String, CodingKey {
        case id
        case displayTitle = "display_title"
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
        case data
    }

    public init(
        id: String? = nil,
        displayTitle: String? = nil,
        nextCursor: String? = nil,
        hasMore: Bool? = nil,
        data: [QishuiSearchResultEntry]? = nil
    ) {
        self.id = id
        self.displayTitle = displayTitle
        self.nextCursor = nextCursor
        self.hasMore = hasMore
        self.data = data
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id)
        self.displayTitle = try? c.decodeIfPresent(String.self, forKey: .displayTitle)
        self.nextCursor = QishuiFlexibleDecode.string(from: c, forKey: .nextCursor)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.data = try? c.decodeIfPresent([QishuiSearchResultEntry].self, forKey: .data)
    }
}

public struct QishuiSearchResultEntry: Codable, Sendable {
    public var entity: Entity?

    public struct Entity: Codable, Sendable {
        public var track: QishuiTrack?
        public var video: QishuiVideo?
        public var playlist: QishuiPlaylist?
        public var album: QishuiAlbum?
        public var artist: QishuiArtist?

        public var resolvedTrack: QishuiTrack? {
            track ?? video?.asPlayableTrack()
        }
    }
}

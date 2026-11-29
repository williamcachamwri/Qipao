import Foundation
import Support

/// Search category supported by Qipao Search (`综合` / `单曲` / `歌单` / `专辑` / `歌手` / `#话题`).
public enum QipaoSearchType: String, CaseIterable, Identifiable, Sendable {
    case all = "all"
    case track = "track"
    case playlist = "playlist"
    case album = "album"
    case artist = "artist"
    case hashtag = "hashtag"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .all: return QipaoL10n.s("综合")
        case .track: return QipaoL10n.s("单曲")
        case .playlist: return QipaoL10n.s("歌单")
        case .album: return QipaoL10n.s("专辑")
        case .artist: return QipaoL10n.s("歌手")
        case .hashtag: return QipaoL10n.s("话题")
        }
    }
}

/// Unified `#话题` search item combining official Qishui community topics (`/luna/hashtag/recommend`)
/// and live Douyin/Qishui `#hashtag` music & video tags.
public struct QipaoHashtagSearchResult: Equatable, Hashable, Identifiable, Sendable {
    public let hashtagID: String?
    public let cleanTitle: String
    public let subtitle: String?
    public let coverURL: URL?
    public let viewCount: Int
    public let actCount: Int
    public let matchCount: Int
    public let isOfficialTopic: Bool

    public var id: String {
        if let hid = hashtagID, !hid.isEmpty {
            return "official:\(hid)"
        }
        return "tag:\(cleanTitle.lowercased())"
    }

    public var displayTag: String {
        "#\(cleanTitle)"
    }

    public init(
        hashtagID: String? = nil,
        cleanTitle: String,
        subtitle: String? = nil,
        coverURL: URL? = nil,
        viewCount: Int = 0,
        actCount: Int = 0,
        matchCount: Int = 0,
        isOfficialTopic: Bool = false
    ) {
        self.hashtagID = hashtagID
        self.cleanTitle = cleanTitle.trimmingCharacters(
            in: CharacterSet(charactersIn: "#＃").union(.whitespacesAndNewlines)
        )
        self.subtitle = subtitle
        self.coverURL = coverURL
        self.viewCount = viewCount
        self.actCount = actCount
        self.matchCount = matchCount
        self.isOfficialTopic = isOfficialTopic
    }
}

/// Live search suggestion item from `GET /luna/pc/sug`.
public struct QipaoSugItem: Codable, Equatable, Identifiable, Sendable {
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

public struct QipaoSugResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var sugs: [QipaoSugItem]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case sugs
    }
}

/// Response from `GET /luna/pc/search/{search_type}`.
public struct QipaoSearchResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var resultGroups: [QipaoSearchResultGroup]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case resultGroups = "result_groups"
    }

    public var tracks: [QipaoTrack] {
        var seen = Set<String>()
        var out: [QipaoTrack] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let tr = entry.entity?.resolvedTrack, !tr.id.isEmpty, seen.insert(tr.id).inserted {
                    out.append(tr)
                }
            }
        }
        return out
    }

    public var playlists: [QipaoPlaylist] {
        var seen = Set<String>()
        var out: [QipaoPlaylist] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let pl = entry.entity?.playlist, !pl.id.isEmpty, seen.insert(pl.id).inserted {
                    out.append(pl)
                }
            }
        }
        return out
    }

    public var albums: [QipaoAlbum] {
        var seen = Set<String>()
        var out: [QipaoAlbum] = []
        for group in resultGroups ?? [] {
            for entry in group.data ?? [] {
                if let alb = entry.entity?.album, !alb.id.isEmpty, seen.insert(alb.id).inserted {
                    out.append(alb)
                }
            }
        }
        return out
    }

    public var artists: [QipaoArtist] {
        var seen = Set<String>()
        var out: [QipaoArtist] = []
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

public struct QipaoSearchResultGroup: Codable, Sendable {
    public var id: String?
    public var displayTitle: String?
    public var nextCursor: String?
    public var hasMore: Bool?
    public var data: [QipaoSearchResultEntry]?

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
        data: [QipaoSearchResultEntry]? = nil
    ) {
        self.id = id
        self.displayTitle = displayTitle
        self.nextCursor = nextCursor
        self.hasMore = hasMore
        self.data = data
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id)
        self.displayTitle = try? c.decodeIfPresent(String.self, forKey: .displayTitle)
        self.nextCursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.data = try? c.decodeIfPresent([QipaoSearchResultEntry].self, forKey: .data)
    }
}

public struct QipaoSearchResultEntry: Codable, Sendable {
    public var entity: Entity?

    public struct Entity: Codable, Sendable {
        public var track: QipaoTrack?
        public var video: QipaoVideo?
        public var playlist: QipaoPlaylist?
        public var album: QipaoAlbum?
        public var artist: QipaoArtist?

        public var resolvedTrack: QipaoTrack? {
            track ?? video?.asPlayableTrack()
        }
    }
}

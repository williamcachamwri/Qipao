import Foundation

/// Response from `POST /luna/pc/discover` (`DiscoverView`).
public struct QishuiDiscoverResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var blocks: [QishuiDiscoverBlock]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case blocks
    }

    /// Extracts curated playlists across all discover shelves.
    public var featuredPlaylists: [QishuiPlaylist] {
        var seen = Set<String>()
        var output: [QishuiPlaylist] = []
        for block in blocks ?? [] {
            for inner in block.innerBlocks ?? [] {
                for res in inner.resources ?? [] {
                    if let pl = res.entity?.playlist, !pl.id.isEmpty, seen.insert(pl.id).inserted {
                        output.append(pl)
                    }
                }
            }
        }
        return output
    }

    /// Extracts chart / ranked top lists (`热歌榜`, `新歌榜`, `欧美榜`, etc.) from `discover_top_song_list`.
    public var chartSections: [QishuiChartSection] {
        var sections: [QishuiChartSection] = []
        for block in blocks ?? [] {
            for inner in block.innerBlocks ?? [] {
                let tracks = (inner.resources ?? []).compactMap { $0.entity?.resolvedTrack }
                if !tracks.isEmpty, let title = inner.title, !title.isEmpty {
                    sections.append(
                        QishuiChartSection(
                            id: inner.innerBlockID ?? title,
                            title: title,
                            subtitle: inner.desc,
                            tracks: tracks
                        )
                    )
                }
            }
        }
        return sections
    }
}

public struct QishuiChartSection: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let tracks: [QishuiTrack]
}

public struct QishuiDiscoverBlock: Codable, Sendable {
    public var title: String?
    public var type: String?
    public var innerBlocks: [QishuiDiscoverInnerBlock]?

    enum CodingKeys: String, CodingKey {
        case title
        case type
        case innerBlocks = "inner_block"
    }
}

public struct QishuiDiscoverInnerBlock: Codable, Sendable {
    public var innerBlockID: String?
    public var type: String?
    public var title: String?
    public var desc: String?
    public var resources: [QishuiDiscoverResource]?

    enum CodingKeys: String, CodingKey {
        case innerBlockID = "inner_block_id"
        case type
        case title
        case desc
        case resources
    }
}

public struct QishuiDiscoverResource: Codable, Sendable {
    public var resourceID: String?
    public var type: String?
    public var entity: Entity?

    enum CodingKeys: String, CodingKey {
        case resourceID = "resource_id"
        case type
        case entity
    }

    public struct Entity: Codable, Sendable {
        public var playlist: QishuiPlaylist?
        public var track: QishuiTrack?
        public var rankedTrack: RankedTrack?
        public var album: QishuiAlbum?

        enum CodingKeys: String, CodingKey {
            case playlist
            case track
            case rankedTrack = "ranked_track"
            case album
        }

        public var resolvedTrack: QishuiTrack? {
            track ?? rankedTrack?.track
        }
    }

    public struct RankedTrack: Codable, Sendable {
        public var track: QishuiTrack?
    }
}

/// Response from `POST /luna/pc/feed/song-tab` (`FeedSongTab`) and `POST /luna/pc/feed/radio/tracks`.
public struct QishuiFeedSongTabResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var hasMore: Bool?
    public var items: [QishuiMediaEnvelope]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case hasMore = "has_more"
        case items
    }

    public var tracks: [QishuiTrack] {
        (items ?? []).compactMap(\.resolvedTrack)
    }
}

/// Response from `GET /luna/pc/me/recently-played-media`.
public struct QishuiRecentMediaResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var media: [QishuiMediaEnvelope]?
    public var hasMore: Bool?
    public var nextCursor: String?
    public var totalNum: Int?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case media
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
        case totalNum = "total_num"
    }

    public var tracks: [QishuiTrack] {
        (media ?? []).compactMap(\.resolvedTrack)
    }
}

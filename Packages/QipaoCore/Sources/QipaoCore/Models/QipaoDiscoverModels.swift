import Foundation
import Support

/// Response from `POST /luna/pc/discover` (`DiscoverView`).
public struct QipaoDiscoverResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var blocks: [QipaoDiscoverBlock]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case blocks
    }

    /// Extracts curated playlists across all discover shelves.
    public var featuredPlaylists: [QipaoPlaylist] {
        var seen = Set<String>()
        var output: [QipaoPlaylist] = []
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
    public var chartSections: [QipaoChartSection] {
        var sections: [QipaoChartSection] = []
        for block in blocks ?? [] {
            for inner in block.innerBlocks ?? [] {
                let tracks = (inner.resources ?? []).compactMap { $0.entity?.resolvedTrack }
                if !tracks.isEmpty, let title = inner.title, !title.isEmpty {
                    sections.append(
                        QipaoChartSection(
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

    /// Extracts mood/genre radio stations (`discover_playlist_mix` -> `resources[0].type == "radio"`).
    public var discoverRadios: [QipaoDiscoverRadio] {
        var seen = Set<String>()
        var out: [QipaoDiscoverRadio] = []
        for block in blocks ?? [] {
            for inner in block.innerBlocks ?? [] {
                if let radio = inner.asDiscoverRadio, seen.insert(radio.id).inserted {
                    out.append(radio)
                }
            }
        }
        return out
    }
}

public struct QipaoChartSection: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let tracks: [QipaoTrack]

    public var localizedTitle: String { QipaoL10n.s(title) }
    public var localizedSubtitle: String? { subtitle.map { QipaoL10n.s($0) } }
}

public struct QipaoDiscoverBlock: Codable, Sendable {
    public var title: String?
    public var type: String?
    public var innerBlocks: [QipaoDiscoverInnerBlock]?

    enum CodingKeys: String, CodingKey {
        case title
        case type
        case innerBlocks = "inner_block"
    }
}

public struct QipaoDiscoverInnerBlock: Codable, Sendable {
    public var innerBlockID: String?
    public var type: String?
    public var title: String?
    public var desc: String?
    public var resources: [QipaoDiscoverResource]?

    enum CodingKeys: String, CodingKey {
        case innerBlockID = "inner_block_id"
        case type
        case title
        case desc
        case resources
    }

    public var asDiscoverRadio: QipaoDiscoverRadio? {
        guard let first = resources?.first(where: { $0.type == "radio" }),
              let rid = first.resourceID ?? innerBlockID, !rid.isEmpty else {
            return nil
        }
        let resolvedTitle = first.style?.title ?? title ?? ""
        guard !resolvedTitle.isEmpty else { return nil }
        return QipaoDiscoverRadio(
            radioID: rid,
            title: resolvedTitle,
            subtitle: first.style?.desc ?? desc,
            coverURLInfo: first.style?.coverURLList?.first,
            dominantHexRGB: first.style?.coverColor?.baseFiveColor?.rgb
                ?? first.style?.coverColor?.dominantColor?.rgb
        )
    }
}

public struct QipaoDiscoverResourceStyle: Codable, Sendable {
    public struct CoverColor: Codable, Sendable {
        public var dominantColor: QipaoRGBColor?
        public var baseFiveColor: QipaoRGBColor?

        enum CodingKeys: String, CodingKey {
            case dominantColor = "dominant_color"
            case baseFiveColor = "base_five_color"
        }
    }

    public var title: String?
    public var desc: String?
    public var coverURLList: [QipaoURLInfo]?
    public var coverColor: CoverColor?

    enum CodingKeys: String, CodingKey {
        case title
        case desc
        case coverURLList = "cover_url_list"
        case coverColor = "cover_color"
    }
}

public struct QipaoDiscoverResource: Codable, Sendable {
    public var resourceID: String?
    public var type: String?
    public var style: QipaoDiscoverResourceStyle?
    public var entity: Entity?

    enum CodingKeys: String, CodingKey {
        case resourceID = "resource_id"
        case type
        case style
        case entity
    }

    public struct Entity: Codable, Sendable {
        public var playlist: QipaoPlaylist?
        public var track: QipaoTrack?
        public var rankedTrack: RankedTrack?
        public var album: QipaoAlbum?

        enum CodingKeys: String, CodingKey {
            case playlist
            case track
            case rankedTrack = "ranked_track"
            case album
        }

        public var resolvedTrack: QipaoTrack? {
            track ?? rankedTrack?.track
        }
    }

    public struct RankedTrack: Codable, Sendable {
        public var track: QipaoTrack?
    }
}

/// Feed content mode matching iPhone `STNetProto.FeedMode` (`mix` = mixed music videos + tracks, `track` = audio tracks only).
public enum QipaoFeedContentMode: String, Codable, CaseIterable, Equatable, Sendable {
    case mix = "mix"
    case track = "track"
}

/// Response from `POST /luna/pc/feed/song-tab` (`FeedSongTab`) and `POST /luna/pc/feed/radio/tracks`.
public struct QipaoFeedSongTabResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var hasMore: Bool?
    public var items: [QipaoMediaEnvelope]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case hasMore = "has_more"
        case items
    }

    public var tracks: [QipaoTrack] {
        (items ?? []).compactMap(\.resolvedTrack)
    }
}

/// Response from iPhone `POST /luna/feed/video_playlist` (`STNetProto.FeedVideoPlaylistResponseInfo`),
/// returning `video_track_mix` (`music_video`) items in `videos`.
public struct QipaoFeedVideoPlaylistResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var videos: [QipaoMediaEnvelope]?
    public var items: [QipaoMediaEnvelope]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case videos
        case items
    }

    public var tracks: [QipaoTrack] {
        let envelopes = (videos?.isEmpty == false ? videos : items) ?? []
        return envelopes.compactMap(\.resolvedTrack)
    }
}

/// Response from `GET /luna/pc/me/recently-played-media`.
public struct QipaoRecentMediaResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var media: [QipaoMediaEnvelope]?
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

    public var tracks: [QipaoTrack] {
        (media ?? []).compactMap(\.resolvedTrack)
    }
}

/// Official Qipao `FeedMode` item (`熟悉模式`, `新鲜模式`, `深夜 EMO`, `DJ模式`, `动感健身`, `Chill 放松`, `小酒馆`, `助眠模式`, etc.).
public struct QipaoSceneModeItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var sceneModeID: Int
    public var subQueueType: String
    public var title: String
    public var urlInfo: QipaoURLInfo?
    public var cutoverToast: String?
    /// Optional embedded PNG base64 string (used by Qipao's built-in `熟悉模式` and `新鲜模式`).
    public var embeddedIconBase64: String?

    public var id: String {
        subQueueType.isEmpty ? "scene:\(sceneModeID)" : subQueueType
    }

    public var localizedTitle: String {
        QipaoL10n.s(title)
    }

    public var iconURL: URL? {
        urlInfo?.resolvedIconURL(sidePixels: 96)
    }

    public init(
        sceneModeID: Int = -1,
        subQueueType: String,
        title: String,
        urlInfo: QipaoURLInfo? = nil,
        cutoverToast: String? = nil,
        embeddedIconBase64: String? = nil
    ) {
        self.sceneModeID = sceneModeID
        self.subQueueType = subQueueType
        self.title = title
        self.urlInfo = urlInfo
        self.cutoverToast = cutoverToast
        self.embeddedIconBase64 = embeddedIconBase64
    }

    /// Official Qipao `FamiliarModePng` (`熟悉模式`) and `FreshModePng` (`新鲜模式`) extracted verbatim from Qipao v3.7.0.
    public static let builtInTopModes: [QipaoSceneModeItem] = [
        QipaoSceneModeItem(
            sceneModeID: -1,
            subQueueType: "familiar",
            title: "熟悉模式",
            cutoverToast: "已为你开启熟悉模式",
            embeddedIconBase64: "iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAACXBIWXMAACE4AAAhOAFFljFgAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAPdSURBVHgB7ZyNdZtADMflvA6QTlA6Qb1ByQRNN3AmaDaoM0GdCexOkGYCkgniDaATJJ3gX6mCVwfzcRx3cDj83tOz3wMfZyHpDkk20czMzMxMsCxoZABExfvFYpFRYAyuIFZIzC+fWeR1yXJeOiVj2bPcs8J29FYQxbAk6EbK8p1OHf6SP9CPlGVJI+DVxfhLifskpK7kgjW73U1pfBn7C0tE/6/zkssjywN/5oFCQybP8gT3XLNEUKt8NvxMyrLFwYIwOujvVk2YKqZMynJNY8OTWCFstlD3bMVLDOKLp6QxIWRkK3HB8eml6aR35BhWzoq6K0cmmeVSTDgi3SMVr66RgL5l+UpDwgq6MzBxiSEblksTU+dzllC3TeCeYWMSmgNoAt1J9xlfVrAd3CHz9WGhlZNf1kwi7auYimu5VNSahgD6OFFm4/MOQV3PdtkvGMaKcLy8r2kAoNaUoh9x1dhn5I8rXkLXNAB5muSCdBW05ZJ8A41B6VCWU3H9Ppb0i94CuZJsYlJSNZ7zjWJXoMExotdP/P82juw6e+qIuBuPecVv72iqQJ/05ak8abmrYglbWGwR0H0LkFAI8ES+wdIF0CFdAb0JXa6zIdfkk4gKaTk3gptHBeMULJ+77jCum1UMuhncon61eELJLeBmn3KIkZKgN9CUfhtF2LlGCo01KdxjqqTEYKwt2QK9+z5Spy5odQvoDWojqvv8WcvgsvQ+kbuku2skrdvmGm1bhV1TwbJWQblyZOkbJhVgR8TSls/JWo7dNByvTrnmJpdQ+GlT4YUt4H3TCeJDNYeu2qq3dRYkATCiaXCO9qJiVd751qS0faQg6PK8omkRUzf2rByjVGuVBU2xFv6p5fhhHM1IUyNGvFJQHntiOiFKq1xGBqWeQ8oWFNPpUcSnog6WUQfOagY7JcSCfpKFcoRyPugDTZPfDcckIFtnC8sWFPKmsIna3XLftr6ygoyDV2B0zjyaUlbQH5oee5/Nn2UFebsTHnkkj5QV9EDTY0ceeaWgvIowJSva21Q+ulD1qHFP0+GWPHOU7si35tIhFvqSL3Wzj+SZIwvKn1NuKHwGmWNtjyK0kBZTmAxiPUJTTlrKtxmFSRgWjvqOsTGxL9H4AGH1PKcIqVu+AOEoaUWhgvGVFJZrVQGty/dtmLQhRYiuVQXcNyK08TwZ5RRAuya6NijZMmwnvEugjQE+XW5NUwfuGqPKu/4GhPoKpfCDdNtwGwCak0b9EN6kaZaPDAD9j80OX3lHNJRUTt6q+SKaopRwS7lY/w1hZS3Y9KODCkzbUL8z46ZmZmZmZnp8xetKYv4LecqWQAAAABJRU5ErkJggg=="
        ),
        QipaoSceneModeItem(
            sceneModeID: -1,
            subQueueType: "fresh",
            title: "新鲜模式",
            cutoverToast: "已为你开启新鲜模式",
            embeddedIconBase64: "iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAACXBIWXMAACE4AAAhOAFFljFgAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAM2SURBVHgB7dyLcdswDAZguBO0G3iDegR1gniDaoNkg6gT2Jmg7QRJJmg3yAjqBs0Gf8mjfHZlPUgCoKiE351PZzsmdZBEwhQcoqIoiiJbG1ICYGs2t93Th81m84cKxwbHPFqc/TWPj7RCH0jHzjy2F89tcPa0QloBqgZe29EKaQXos+dr748dazBusXGomzSCaZxBVeR7akxw7sym7bZBNAJ0E/meppvedjndlD4m+XTfu+SD+xc9g0znNbkpfYx9r6a09r3+l0s3esnhmF+UkO1vyf4vd6SCv4oSmNinilIbOFKLn0UYP6NfKCXTYY1wFSky7d/P9H9PqcBv7OlroTSjmXb3nvugP2B7HKkpDQkzbe4wnWpcsn+n9x0RblmDS2wHTVtf4R+cyyAFZ9g+O2MTsBZ8LZiXWrcvB/AcIHnJm8YeIec7MUDmQFlXs1tUJg03A0gOcDV4s8oryeCfQeANynOiggR3iR3BYz/PCxB0g3MSfSaZz94hbpCuiQtpgnPCCVL6aR78GSLGgSIhVaIIl+e8YDktIpdKzeeambYb4jAN3CL8etbQInKMwPjBbYkDaccbX8HjEgSWOzYjDYPy82puX3+iQHBLK9XFS79NO198Pz+WKEolXpJic5SfM88njQXogfLzjeI80f8H/IkkwC2CtVge+9s2zqudsiuZuK7SSM3OQltigsuwLfllja4D7vecGEcSJBHouQ7mEi9JDa1RoiA1tGbKQWooArQvn1BKQWooArQH4Fhmh35AziNFgtYUzoUMFu3BrNxQB7c4xbWlSLi+o1tTbsAbjxpiQC6VG1MQf6mx1mSQU+XGHISVvpzUxIBcKjd8IWH5C3Kq3PCFRAVUyKlyIxT8zqLosQc5VW7EwDmrnVJTBORUuRELbkabLAOmQMixcoMD019Bgqs4oFi54UOj0n5qzfeZwuVTuSEBwj9mQS6VG5IwPJtxc5/lKjekYfiIs9eYsfZp/gTDddMiiRvWnCie4Hq6byG4LArtyo0U4O6pHbvHloRBq3LjrcCaljuWggQLZlq/ek6FVbnx5g1MBqv87w6qoHzbZ+2XmPXc2xZ9yO3Wc1EUhZB/5ZFRxLjXsMkAAAAASUVORK5CYII="
        )
    ]
}

/// Response from `POST /luna/pc/feed/mode` (`FeedMode`).
public struct QipaoFeedModeResponse: Decodable, Sendable {
    public struct ModeBlock: Decodable, Sendable {
        public let title: String?
        public let type: String?
        public let feedMode: [RawModeEntry]?

        enum CodingKeys: String, CodingKey {
            case title
            case type
            case feedMode = "feed_mode"
        }
    }

    public struct RawModeEntry: Decodable, Sendable {
        public struct Entity: Decodable, Sendable {
            public struct SceneMode: Decodable, Sendable {
                public let sceneModeID: Int?
                public let subQueueType: String?

                enum CodingKeys: String, CodingKey {
                    case sceneModeID = "scene_mode_id"
                    case subQueueType = "sub_queue_type"
                }

                public init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    self.sceneModeID = QipaoFlexibleDecode.int(from: c, forKey: .sceneModeID)
                    self.subQueueType = try? c.decodeIfPresent(String.self, forKey: .subQueueType)
                }
            }
            public let feedSceneMode: SceneMode?

            enum CodingKeys: String, CodingKey {
                case feedSceneMode = "feed_scene_mode"
            }
        }

        public let type: String?
        public let text: String?
        public let urlInfo: QipaoURLInfo?
        public let cutoverToast: String?
        public let entity: Entity?

        enum CodingKeys: String, CodingKey {
            case type
            case text
            case urlInfo = "url_info"
            case cutoverToast = "cutover_toast"
            case entity
        }
    }

    public let feedModeBlock: [ModeBlock]?

    enum CodingKeys: String, CodingKey {
        case feedModeBlock = "feed_mode_block"
    }

    public var allSceneModes: [QipaoSceneModeItem] {
        var seen = Set<String>()
        var out: [QipaoSceneModeItem] = []
        for builtIn in QipaoSceneModeItem.builtInTopModes where seen.insert(builtIn.id).inserted {
            out.append(builtIn)
        }
        for block in feedModeBlock ?? [] {
            for raw in block.feedMode ?? [] {
                guard let title = raw.text?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
                    continue
                }
                let sid = raw.entity?.feedSceneMode?.sceneModeID ?? -1
                let sub = raw.entity?.feedSceneMode?.subQueueType ?? ""
                guard sid != -1 || !sub.isEmpty else { continue }
                let item = QipaoSceneModeItem(
                    sceneModeID: sid,
                    subQueueType: sub,
                    title: title,
                    urlInfo: raw.urlInfo,
                    cutoverToast: raw.cutoverToast
                )
                if seen.insert(item.id).inserted {
                    out.append(item)
                }
            }
        }
        return out
    }
}

/// Curated mood / genre radio station from `DiscoverView` / `DiscoverMix` (`探索更多新模式`).
public struct QipaoDiscoverRadio: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var radioID: String
    public var title: String
    public var subtitle: String?
    public var coverURLInfo: QipaoURLInfo?
    public var dominantHexRGB: String?

    public var id: String { radioID }

    public var localizedTitle: String { QipaoL10n.s(title) }
    public var localizedSubtitle: String? { subtitle.map { QipaoL10n.s($0) } }

    public var coverURL: URL? {
        coverURLInfo?.resolvedURL(sidePixels: 512)
    }
}

/// Response from `POST /luna/pc/discover/mix` (`DiscoverMix`).
public struct QipaoDiscoverMixResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var hasMore: Bool?
    public var innerBlocks: [QipaoDiscoverInnerBlock]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case hasMore = "has_more"
        case innerBlocks = "inner_block"
    }

    public var radios: [QipaoDiscoverRadio] {
        (innerBlocks ?? []).compactMap(\.asDiscoverRadio)
    }
}

/// Category item from `POST /luna/pc/feed/playlist-square` (`FeedPlaylistSquare`).
public struct QipaoPlaylistSquareCategory: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var symbol: String?

    public var localizedName: String { QipaoL10n.s(name) }

    public init(id: Int, name: String, symbol: String? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.int(from: c, forKey: .id) ?? 0
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.symbol = try? c.decodeIfPresent(String.self, forKey: .symbol)
    }
}

/// Response from `POST /luna/pc/feed/playlist-square`.
public struct QipaoPlaylistSquareResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var categories: [QipaoPlaylistSquareCategory]?
    public var items: [QipaoMediaEnvelope]?
    public var hasMore: Bool?
    public var cursor: String?
    public var nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case categories
        case items
        case hasMore = "has_more"
        case cursor
        case nextCursor = "next_cursor"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.categories = try? c.decodeIfPresent([QipaoPlaylistSquareCategory].self, forKey: .categories)
        self.items = try? c.decodeIfPresent([QipaoMediaEnvelope].self, forKey: .items)
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QipaoFlexibleDecode.string(from: c, forKey: .cursor)
        self.nextCursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
    }

    public var playlists: [QipaoPlaylist] {
        var seen = Set<String>()
        var out: [QipaoPlaylist] = []
        for item in items ?? [] {
            if let pl = item.entity?.playlist, !pl.id.isEmpty, seen.insert(pl.id).inserted {
                out.append(pl)
            }
        }
        return out
    }
}

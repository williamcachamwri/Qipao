import Foundation
import Support

/// Qishui song entity (`track`).
public struct QishuiTrack: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Duration in milliseconds (`184298` = 184.298s).
    public var durationMs: Int?
    public var album: QishuiAlbum?
    public var artists: [QishuiArtist]?
    public var vid: String?
    public var state: QishuiTrackState?
    public var stats: QishuiTrackStats?
    public var chorus: QishuiChorus?
    public var bitRates: [QishuiBitRateDescriptor]?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case durationMs = "duration"
        case album
        case artists
        case vid
        case state
        case stats
        case chorus
        case bitRates = "bit_rates"
    }

    public init(
        id: String,
        name: String,
        durationMs: Int? = nil,
        album: QishuiAlbum? = nil,
        artists: [QishuiArtist]? = nil,
        vid: String? = nil,
        state: QishuiTrackState? = nil,
        stats: QishuiTrackStats? = nil,
        chorus: QishuiChorus? = nil,
        bitRates: [QishuiBitRateDescriptor]? = nil
    ) {
        self.id = id
        self.name = name
        self.durationMs = durationMs
        self.album = album
        self.artists = artists
        self.vid = vid
        self.state = state
        self.stats = stats
        self.chorus = chorus
        self.bitRates = bitRates
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.durationMs = try? c.decodeIfPresent(Int.self, forKey: .durationMs)
        self.album = try? c.decodeIfPresent(QishuiAlbum.self, forKey: .album)
        self.artists = try? c.decodeIfPresent([QishuiArtist].self, forKey: .artists)
        self.vid = try? c.decodeIfPresent(String.self, forKey: .vid)
        self.state = try? c.decodeIfPresent(QishuiTrackState.self, forKey: .state)
        self.stats = try? c.decodeIfPresent(QishuiTrackStats.self, forKey: .stats)
        self.chorus = try? c.decodeIfPresent(QishuiChorus.self, forKey: .chorus)
        self.bitRates = try? c.decodeIfPresent([QishuiBitRateDescriptor].self, forKey: .bitRates)
    }

    public var durationSeconds: Int? {
        guard let ms = durationMs, ms > 0 else { return nil }
        return max(1, Int((Double(ms) / 1000.0).rounded()))
    }

    public var artistDisplayName: String {
        let joined = (artists ?? []).map(\.name).filter { !$0.isEmpty }.joined(separator: " / ")
        return joined.isEmpty ? "Unknown Artist" : joined
    }

    public var albumDisplayName: String {
        album?.name ?? ""
    }

    public func coverURL(sidePixels: Int = 600) -> URL? {
        album?.urlCover?.resolvedURL(sidePixels: sidePixels)
            ?? artists?.first?.urlAvatar?.resolvedURL(sidePixels: sidePixels)
    }

    /// Converts a live Qishui track into Doni's `StoreTrack` schema for seamless SQLite persistence and UI rendering.
    public func toStoreTrack(date: Int64 = Int64(Date().timeIntervalSince1970), localPath: String? = nil) -> StoreTrack {
        let maxSize = bitRates?.compactMap(\.size).max() ?? 0
        let coverStr = coverURL(sidePixels: 640)?.absoluteString
        return StoreTrack(
            uniqueId: id,
            chatId: 386_088,
            messageId: Int64(id.suffix(12)) ?? 0,
            fileId: 1,
            coverFileId: coverStr != nil ? 1 : nil,
            title: name,
            performer: artistDisplayName,
            fileName: albumDisplayName.isEmpty ? "\(name).m4a" : albumDisplayName,
            duration: durationSeconds,
            size: maxSize,
            date: date,
            localPath: localPath,
            miniArtwork: nil,
            coverUniqueId: coverStr,
            mimeType: "audio/mp4"
        )
    }
}

public struct QishuiTrackState: Codable, Equatable, Hashable, Sendable {
    public var isCollected: Bool?

    enum CodingKeys: String, CodingKey {
        case isCollected = "is_collected"
    }
}

public struct QishuiTrackStats: Codable, Equatable, Hashable, Sendable {
    public var countCollected: Int?
    public var countComment: Int?
    public var countShared: Int?

    enum CodingKeys: String, CodingKey {
        case countCollected = "count_collected"
        case countComment = "count_comment"
        case countShared = "count_shared"
    }
}

public struct QishuiChorus: Codable, Equatable, Hashable, Sendable {
    public var startTimeMs: Int?
    public var durationMs: Int?

    enum CodingKeys: String, CodingKey {
        case startTimeMs = "start_time"
        case durationMs = "duration"
    }
}

public struct QishuiBitRateDescriptor: Codable, Equatable, Hashable, Sendable {
    public var quality: String?
    public var br: Int?
    public var size: Int64?
}

/// Polymorphic wrapper used in Qishui feed, playlist `media_resources`, and recent media lists.
public struct QishuiMediaEnvelope: Codable, Equatable, Sendable {
    public var id: String?
    public var type: String?
    public var entity: Entity?

    public struct Entity: Codable, Equatable, Sendable {
        public var track: QishuiTrack?
        public var trackWrapper: TrackWrapper?
        public var playlist: QishuiPlaylist?
        public var album: QishuiAlbum?
        public var artist: QishuiArtist?

        enum CodingKeys: String, CodingKey {
            case track
            case trackWrapper = "track_wrapper"
            case playlist
            case album
            case artist
        }
    }

    public struct TrackWrapper: Codable, Equatable, Sendable {
        public var track: QishuiTrack?
    }

    public var resolvedTrack: QishuiTrack? {
        entity?.track ?? entity?.trackWrapper?.track
    }
}

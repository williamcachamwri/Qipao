import Foundation

/// Selectable Qishui audio quality tiers (`medium`, `higher`, `highest`, `lossless`, `hi_res`, `spatial`).
public enum QishuiAudioQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case medium = "medium"
    case higher = "higher"
    case highest = "highest"
    case lossless = "lossless"
    case hiRes = "hi_res"
    case spatial = "spatial"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .medium: return "标准音质"
        case .higher: return "较高音质"
        case .highest: return "极高音质"
        case .lossless: return "无损音质"
        case .hiRes: return "录音室音质"
        case .spatial: return "全景声"
        }
    }

    public var badgeLabel: String {
        switch self {
        case .medium: return "标准"
        case .higher: return "较高"
        case .highest: return "极高"
        case .lossless: return "无损"
        case .hiRes: return "录音室"
        case .spatial: return "全景声"
        }
    }

    /// Official Qishui `qualityLabelMap` membership stage (`svip` for `hi_res` and `spatial`, `vip` for `lossless`).
    public var requiredVIPTier: QishuiVIPTier {
        switch self {
        case .hiRes, .spatial: return .svip
        case .lossless: return .vip
        case .medium, .higher, .highest: return .none
        }
    }

    /// Fallback preference ranking when the exact requested tier is unavailable on a song.
    public var fallbackPreferenceOrder: [QishuiAudioQuality] {
        switch self {
        case .hiRes:
            return [.hiRes, .lossless, .highest, .higher, .medium, .spatial]
        case .lossless:
            return [.lossless, .hiRes, .highest, .higher, .medium, .spatial]
        case .spatial:
            return [.spatial, .lossless, .highest, .higher, .medium, .hiRes]
        case .highest:
            return [.highest, .higher, .lossless, .medium, .hiRes, .spatial]
        case .higher:
            return [.higher, .highest, .medium, .lossless]
        case .medium:
            return [.medium, .higher, .highest]
        }
    }
}

/// Response from `POST /luna/pc/track_v2` (`GetTrackV2`).
public struct QishuiTrackV2Response: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var track: QishuiTrack?
    public var lyric: QishuiRawLyric?
    public var trackPlayer: QishuiTrackPlayerPayload?
    public var expireAt: Int64?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case track
        case lyric
        case trackPlayer = "track_player"
        case expireAt = "expire_at"
    }
}

public struct QishuiTrackPlayerPayload: Codable, Sendable {
    public var mediaID: String?
    public var expireAt: Int64?
    public var videoModelString: String?
    public var urlPlayerInfo: String?

    enum CodingKeys: String, CodingKey {
        case mediaID = "media_id"
        case expireAt = "expire_at"
        case videoModelString = "video_model"
        case urlPlayerInfo = "url_player_info"
    }

    public func parsedVideoStreams() -> [QishuiVideoStreamEntry] {
        guard let raw = videoModelString,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(QishuiEmbeddedVideoModel.self, from: data) else {
            return []
        }
        return decoded.allEntries
    }
}

/// Decodes `track_player.video_model`, where `video_list` can be either an array or a dictionary keyed by index/tier.
public struct QishuiEmbeddedVideoModel: Decodable, Sendable {
    public let allEntries: [QishuiVideoStreamEntry]

    enum CodingKeys: String, CodingKey {
        case videoList = "video_list"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let array = try? c.decode([QishuiVideoStreamEntry].self, forKey: .videoList) {
            self.allEntries = array
        } else if let dict = try? c.decode([String: QishuiVideoStreamEntry].self, forKey: .videoList) {
            self.allEntries = dict.keys.sorted().compactMap { dict[$0] }
        } else {
            self.allEntries = []
        }
    }
}

public struct QishuiVideoStreamEntry: Codable, Equatable, Sendable {
    public var mainURL: String?
    public var backupURL: String?
    public var backupURL1: String?
    public var videoMeta: QishuiVideoMeta?
    public var encryptInfo: QishuiEncryptInfo?

    enum CodingKeys: String, CodingKey {
        case mainURL = "main_url"
        case backupURL = "backup_url"
        case backupURL1 = "backup_url_1"
        case videoMeta = "video_meta"
        case encryptInfo = "encrypt_info"
    }

    /// Ordered candidate CDN URLs preferring fast international-reachable backup edges first, then `main_url`.
    public var candidateURLs: [URL] {
        [backupURL, backupURL1, mainURL]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .compactMap(URL.init(string:))
    }
}

public struct QishuiVideoMeta: Codable, Equatable, Sendable {
    public var quality: String?
    public var vtype: String?
    public var bitrate: Int?
    public var codecType: String?
    public var size: Int64?
    public var fileHash: String?

    enum CodingKeys: String, CodingKey {
        case quality
        case vtype
        case bitrate
        case codecType = "codec_type"
        case size
        case fileHash = "file_hash"
    }
}

public struct QishuiEncryptInfo: Codable, Equatable, Sendable {
    public var encrypt: Bool?
    public var kid: String?
    public var spadeA: String?
    public var encryptionMethod: String?

    enum CodingKeys: String, CodingKey {
        case encrypt
        case kid
        case spadeA = "spade_a"
        case encryptionMethod = "encryption_method"
    }
}

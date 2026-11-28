import Foundation
import Support

/// Native Qishui DSP audio effect presets (`汽水音效` rendered zero-latency via `AVAudioEngine`).
public enum QishuiAudioEffect: String, CaseIterable, Identifiable, Codable, Sendable {
    case off = "off"
    case intelligent = "intelligent"
    case spatial = "spatial"
    case superBass = "super_bass"
    case pureVocal = "pure_vocal"
    case vinylRetro = "vinyl_retro"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .off: return QishuiL10n.s("原声关闭")
        case .intelligent: return QishuiL10n.s("智能音效")
        case .spatial: return QishuiL10n.s("空间环绕")
        case .superBass: return QishuiL10n.s("超重低音")
        case .pureVocal: return QishuiL10n.s("清澈人声")
        case .vinylRetro: return QishuiL10n.s("黑胶复古")
        }
    }

    public var shortBadge: String {
        switch self {
        case .off: return QishuiL10n.s("音效")
        case .intelligent: return QishuiL10n.s("智能")
        case .spatial: return QishuiL10n.s("环绕")
        case .superBass: return QishuiL10n.s("重低音")
        case .pureVocal: return QishuiL10n.s("人声")
        case .vinylRetro: return QishuiL10n.s("黑胶")
        }
    }

    public var subtitle: String {
        switch self {
        case .off: return QishuiL10n.s("直通原盘无染回放")
        case .intelligent: return QishuiL10n.s("曲风自适应均衡与声场微调")
        case .spatial: return QishuiL10n.s("沉浸式立体声厅堂混响")
        case .superBass: return QishuiL10n.s("饱满下潜与鼓点弹性增强")
        case .pureVocal: return QishuiL10n.s("突出主唱结像与呼吸细节")
        case .vinylRetro: return QishuiL10n.s("温暖模拟磁带与高频柔化")
        }
    }

    /// 6-band EQ gains in dB at `[60, 150, 400, 1600, 4500, 11000]` Hz.
    public var eqGainsDB: [Float] {
        switch self {
        case .off:
            return [0, 0, 0, 0, 0, 0]
        case .intelligent:
            return [3.2, 1.5, -1.2, 1.4, 2.2, 3.0]
        case .spatial:
            return [2.4, 0.8, -0.8, 1.0, 2.6, 3.5]
        case .superBass:
            return [6.5, 4.0, -1.5, 0.0, 1.2, 1.8]
        case .pureVocal:
            return [-2.0, -0.8, 0.6, 3.6, 4.0, 2.0]
        case .vinylRetro:
            return [3.4, 2.4, 1.2, 0.4, -2.5, -5.2]
        }
    }

    public var reverbWetDryMix: Float {
        switch self {
        case .off: return 0
        case .intelligent: return 8
        case .spatial: return 27
        case .superBass: return 5
        case .pureVocal: return 11
        case .vinylRetro: return 14
        }
    }
}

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
        case .medium: return QishuiL10n.s("标准音质")
        case .higher: return QishuiL10n.s("较高音质")
        case .highest: return QishuiL10n.s("极高音质")
        case .lossless: return QishuiL10n.s("无损音质")
        case .hiRes: return QishuiL10n.s("录音室音质")
        case .spatial: return QishuiL10n.s("全景声")
        }
    }

    public var badgeLabel: String {
        switch self {
        case .medium: return QishuiL10n.s("标准")
        case .higher: return QishuiL10n.s("较高")
        case .highest: return QishuiL10n.s("极高")
        case .lossless: return QishuiL10n.s("无损")
        case .hiRes: return QishuiL10n.s("录音室")
        case .spatial: return QishuiL10n.s("全景声")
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
    public var videoModelType: Int?
    public var videoModelString: String?
    public var urlPlayerInfo: String?

    enum CodingKeys: String, CodingKey {
        case mediaID = "media_id"
        case expireAt = "expire_at"
        case videoModelType = "video_model_type"
        case videoModelString = "video_model"
        case urlPlayerInfo = "url_player_info"
    }

    public init(
        mediaID: String? = nil,
        expireAt: Int64? = nil,
        videoModelType: Int? = nil,
        videoModelString: String? = nil,
        urlPlayerInfo: String? = nil
    ) {
        self.mediaID = mediaID
        self.expireAt = expireAt
        self.videoModelType = videoModelType
        self.videoModelString = videoModelString
        self.urlPlayerInfo = urlPlayerInfo
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mediaID = QishuiFlexibleDecode.string(from: c, forKey: .mediaID)
        self.expireAt = QishuiFlexibleDecode.int64(from: c, forKey: .expireAt)
        self.videoModelType = QishuiFlexibleDecode.int(from: c, forKey: .videoModelType)
        self.videoModelString = try? c.decodeIfPresent(String.self, forKey: .videoModelString)
        self.urlPlayerInfo = try? c.decodeIfPresent(String.self, forKey: .urlPlayerInfo)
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

/// Response from `POST /luna/pc/video_v2` (`GetVideoV2`) for `ugc_video` and `mv` entities.
public struct QishuiVideoV2Response: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var video: QishuiVideo?
    public var playerInfos: [QishuiTrackPlayerPayload]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case video
        case playerInfos = "player_infos"
    }

    public var primaryPlayerPayload: QishuiTrackPlayerPayload? {
        if let full = playerInfos?.first(where: { $0.videoModelType == 1 }) {
            return full
        }
        return playerInfos?.first
    }
}

/// Fallback `url_player_info` response (`Result.Data.PlayInfoList[]` used by both `track_v2` and `video_v2`).
public struct QishuiURLPlayerInfoResponse: Decodable, Sendable {
    public struct ResultPayload: Decodable, Sendable {
        public struct DataPayload: Decodable, Sendable {
            public let playInfoList: [PlayInfoItem]?

            enum CodingKeys: String, CodingKey {
                case playInfoList = "PlayInfoList"
            }
        }
        public let data: DataPayload?

        enum CodingKeys: String, CodingKey {
            case data = "Data"
        }
    }

    public struct PlayInfoItem: Decodable, Sendable {
        public let mainPlayURL: String?
        public let backupPlayURL: String?
        public let quality: String?
        public let bitrate: Int?
        public let playAuth: String?

        enum CodingKeys: String, CodingKey {
            case mainPlayURL = "MainPlayUrl"
            case backupPlayURL = "BackupPlayUrl"
            case quality = "Quality"
            case bitrate = "Bitrate"
            case playAuth = "PlayAuth"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.mainPlayURL = try? c.decodeIfPresent(String.self, forKey: .mainPlayURL)
            self.backupPlayURL = try? c.decodeIfPresent(String.self, forKey: .backupPlayURL)
            self.quality = try? c.decodeIfPresent(String.self, forKey: .quality)
            self.bitrate = QishuiFlexibleDecode.int(from: c, forKey: .bitrate)
            self.playAuth = try? c.decodeIfPresent(String.self, forKey: .playAuth)
        }

        public func asStreamEntry() -> QishuiVideoStreamEntry? {
            guard let mainPlayURL, !mainPlayURL.isEmpty else { return nil }
            let enc: QishuiEncryptInfo? = {
                guard let playAuth, !playAuth.isEmpty else { return nil }
                return QishuiEncryptInfo(encrypt: true, kid: nil, spadeA: playAuth, encryptionMethod: nil)
            }()
            return QishuiVideoStreamEntry(
                mainURL: mainPlayURL,
                backupURL: backupPlayURL,
                backupURL1: nil,
                videoMeta: QishuiVideoMeta(
                    quality: quality ?? "highest",
                    vtype: "mp4",
                    bitrate: bitrate ?? 256_000,
                    codecType: nil,
                    size: nil,
                    fileHash: nil
                ),
                encryptInfo: enc
            )
        }
    }

    public let result: ResultPayload?

    enum CodingKeys: String, CodingKey {
        case result = "Result"
    }

    public var streamEntries: [QishuiVideoStreamEntry] {
        (result?.data?.playInfoList ?? []).compactMap { $0.asStreamEntry() }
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

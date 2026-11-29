#if canImport(Accelerate)
import Accelerate
#endif
import Foundation
import Support

/// Native Qipao DSP audio effect presets (`汽水音效` rendered zero-latency via `AVAudioEngine`).
public enum QipaoAudioEffect: String, CaseIterable, Identifiable, Codable, Sendable {
    case off = "off"
    case intelligent = "intelligent"
    case spatial = "spatial"
    case superBass = "super_bass"
    case pureVocal = "pure_vocal"
    case vinylRetro = "vinyl_retro"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .off: return QipaoL10n.s("原声关闭")
        case .intelligent: return QipaoL10n.s("智能音效")
        case .spatial: return QipaoL10n.s("空间环绕")
        case .superBass: return QipaoL10n.s("超重低音")
        case .pureVocal: return QipaoL10n.s("清澈人声")
        case .vinylRetro: return QipaoL10n.s("黑胶复古")
        }
    }

    public var shortBadge: String {
        switch self {
        case .off: return QipaoL10n.s("音效")
        case .intelligent: return QipaoL10n.s("智能")
        case .spatial: return QipaoL10n.s("环绕")
        case .superBass: return QipaoL10n.s("重低音")
        case .pureVocal: return QipaoL10n.s("人声")
        case .vinylRetro: return QipaoL10n.s("黑胶")
        }
    }

    public var subtitle: String {
        switch self {
        case .off: return QipaoL10n.s("直通原盘无染回放")
        case .intelligent: return QipaoL10n.s("曲风自适应均衡与声场微调")
        case .spatial: return QipaoL10n.s("沉浸式立体声厅堂混响")
        case .superBass: return QipaoL10n.s("饱满下潜与鼓点弹性增强")
        case .pureVocal: return QipaoL10n.s("突出主唱结像与呼吸细节")
        case .vinylRetro: return QipaoL10n.s("温暖模拟磁带与高频柔化")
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

// MARK: - Custom 10-Band Parametric Graphic EQ & Real-Time Vocal Karaoke DSP

/// Built-in audiophile 10-band curves (`[31, 62, 125, 250, 500, 1K, 2K, 4K, 8K, 16K]` Hz).
public enum QipaoCustomEQPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case flat = "flat"
    case harmanTarget = "harman"
    case acoustic = "acoustic"
    case vocalPresence = "vocal_presence"
    case bassPunch = "bass_punch"
    case electronicV = "electronic_v"
    case lateNight = "late_night"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .flat: return QipaoL10n.s("平坦原声")
        case .harmanTarget: return QipaoL10n.s("哈曼曲线")
        case .acoustic: return QipaoL10n.s("清亮原声")
        case .vocalPresence: return QipaoL10n.s("人声贴耳")
        case .bassPunch: return QipaoL10n.s("澎湃低频")
        case .electronicV: return QipaoL10n.s("电音律动")
        case .lateNight: return QipaoL10n.s("深夜柔和")
        }
    }

    public var gainsDB: [Float] {
        switch self {
        case .flat:
            return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .harmanTarget:
            return [4.2, 3.6, 1.5, -0.6, -0.4, 0.5, 2.2, 3.0, 1.8, 1.2]
        case .acoustic:
            return [2.0, 1.8, 1.0, 0.4, 0.8, 1.2, 2.4, 2.8, 2.5, 1.8]
        case .vocalPresence:
            return [-1.8, -1.2, -0.4, 1.0, 2.4, 3.8, 4.0, 2.6, 1.2, 0.4]
        case .bassPunch:
            return [6.8, 5.6, 3.4, 1.0, -0.8, -0.4, 0.8, 1.6, 1.8, 1.2]
        case .electronicV:
            return [5.2, 4.4, 1.8, -1.2, -2.0, -0.8, 1.8, 3.6, 4.4, 3.8]
        case .lateNight:
            return [2.6, 2.0, 1.0, 0.4, 0.0, -0.6, -1.4, -2.4, -3.2, -4.0]
        }
    }
}

/// 10-band ISO octave parametric EQ profile (`31Hz .. 16kHz`) stored globally and per CoreAudio output device.
public struct QipaoCustomEQProfile: Codable, Equatable, Sendable {
    public static let frequencies: [Float] = [31, 62, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    public static let bandLabels: [String] = ["31", "62", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    public var isEnabled: Bool
    public var preampDB: Float
    public var bandGainsDB: [Float]
    public var bassBoost: Float
    public var spatialWidth: Float

    public init(
        isEnabled: Bool = false,
        preampDB: Float = 0,
        bandGainsDB: [Float] = Array(repeating: 0, count: 10),
        bassBoost: Float = 0,
        spatialWidth: Float = 0
    ) {
        self.isEnabled = isEnabled
        self.preampDB = min(max(preampDB, -12), 12)
        var normalized = Array(bandGainsDB.prefix(10)).map { min(max($0, -12), 12) }
        while normalized.count < 10 { normalized.append(0) }
        self.bandGainsDB = normalized
        self.bassBoost = min(max(bassBoost, 0), 1)
        self.spatialWidth = min(max(spatialWidth, 0), 1)
    }

    public static let flat = QipaoCustomEQProfile()

    public mutating func applyPreset(_ preset: QipaoCustomEQPreset) {
        isEnabled = true
        bandGainsDB = preset.gainsDB
    }

    /// Computes final 10-band dB gains combining either the active 10-band custom curve or the 6-band `QipaoAudioEffect` preset.
    public func resolvedTenBandGains(fallbackEffect: QipaoAudioEffect) -> [Float] {
        var base: [Float]
        if isEnabled {
            base = bandGainsDB
        } else {
            let g6 = fallbackEffect.eqGainsDB
            // Interpolate 6-band `[60, 150, 400, 1600, 4500, 11000]` onto 10-band `[31..16000]`
            base = [
                g6[0],
                g6[0] * 0.92 + g6[1] * 0.08,
                g6[1],
                g6[1] * 0.35 + g6[2] * 0.65,
                g6[2],
                g6[2] * 0.35 + g6[3] * 0.65,
                g6[3],
                g6[4],
                g6[4] * 0.45 + g6[5] * 0.55,
                g6[5]
            ]
        }
        if bassBoost > 0.001 {
            base[0] += bassBoost * 5.5
            base[1] += bassBoost * 4.2
            base[2] += bassBoost * 2.0
        }
        return base.map { min(max($0, -15), 15) }
    }
}

/// Real-time band-limited Mid/Side center vocal canceller & stereo spatial expander (`K歌 · 一键消原唱`).
/// Preserves center kick drums & sub-bass (`< 175 Hz`) and airy highs (`> 5.8 kHz`) while attenuating
/// center-panned lead vocals (`175 Hz .. 5.8 kHz`) cleanly without phasey bass loss.
public struct QipaoVocalKaraokeDSP: Sendable {
    private struct Biquad: Sendable {
        let b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
        var z1: Float = 0
        var z2: Float = 0

        static func lowPass(fc: Double, sampleRate: Double) -> Biquad {
            let w0 = 2.0 * Double.pi * min(max(fc, 20.0), sampleRate * 0.45) / sampleRate
            let cosW = cos(w0)
            let alpha = sin(w0) / sqrt(2.0) // Butterworth Q = 1/sqrt(2)
            let a0 = 1.0 + alpha
            return Biquad(
                b0: Float(((1.0 - cosW) * 0.5) / a0),
                b1: Float((1.0 - cosW) / a0),
                b2: Float(((1.0 - cosW) * 0.5) / a0),
                a1: Float((-2.0 * cosW) / a0),
                a2: Float((1.0 - alpha) / a0)
            )
        }

        static func highPass(fc: Double, sampleRate: Double) -> Biquad {
            let w0 = 2.0 * Double.pi * min(max(fc, 20.0), sampleRate * 0.45) / sampleRate
            let cosW = cos(w0)
            let alpha = sin(w0) / sqrt(2.0) // Butterworth Q = 1/sqrt(2)
            let a0 = 1.0 + alpha
            return Biquad(
                b0: Float(((1.0 + cosW) * 0.5) / a0),
                b1: Float(-(1.0 + cosW) / a0),
                b2: Float(((1.0 + cosW) * 0.5) / a0),
                a1: Float((-2.0 * cosW) / a0),
                a2: Float((1.0 - alpha) / a0)
            )
        }

        @inline(__always)
        mutating func process(_ x: Float) -> Float {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }

        mutating func reset() {
            z1 = 0
            z2 = 0
        }
    }

    private var bassLP: Biquad
    private var airHP: Biquad

    public init(sampleRate: Double = 44_100) {
        let sr = max(sampleRate, 8_000)
        // True 2nd-order Butterworth biquads (RBJ Audio EQ Cookbook):
        // - Low-pass < 150 Hz preserves center kick drum & bass guitar (-31 dB at 880 Hz)
        // - High-pass > 7.5 kHz preserves crisp stereo/center air (-37 dB at 880 Hz, zero low/mid phase leakage!)
        self.bassLP = .lowPass(fc: 150.0, sampleRate: sr)
        self.airHP = .highPass(fc: 7_500.0, sampleRate: sr)
    }

    public mutating func reset() {
        bassLP.reset()
        airHP.reset()
    }

    @inline(__always)
    private static func fastSoftClip(_ x: Float) -> Float {
        let ax = abs(x)
        guard ax > 0.92 else { return x }
        let u = (ax - 0.92) * 4.0
        // Exact Padé rational approximation of tanh(u), clamped smoothly at ±1.0 with zero libm overhead
        let u2 = min(u * u, 9.0)
        let shaped = u * (27.0 + u2) / (27.0 + 9.0 * u2)
        let mag = min(0.92 + 0.08 * shaped, 1.0)
        return x >= 0 ? mag : -mag
    }

    /// Processes planar stereo float samples in place.
    public mutating func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int,
        vocalAttenuation: Float,
        spatialWidth: Float
    ) {
        let atten = min(max(vocalAttenuation, 0), 1)
        let width = min(max(spatialWidth, 0), 1)
        guard frameCount > 0, (atten > 0.002 || width > 0.002) else { return }

        // Fast SIMD path when only Spatial Width is active (0% vocal cancellation):
        // Mathematically `newMid = mid` (`vocalKeep == 1`), so both biquads cancel out identically!
        // `outL = 0.5*(1 + sideGain)*L + 0.5*(1 - sideGain)*R`, `outR = 0.5*(1 - sideGain)*L + 0.5*(1 + sideGain)*R`
        if atten <= 0.002 {
            let sideGain = 1.0 + width * 0.55
            let gPos = 0.5 * (1.0 + sideGain)
            let gNeg = 0.5 * (1.0 - sideGain)
            for i in 0..<frameCount {
                let l = left[i]
                let r = right[i]
                left[i] = Self.fastSoftClip(gPos * l + gNeg * r)
                right[i] = Self.fastSoftClip(gNeg * l + gPos * r)
            }
            return
        }

        let vocalKeep = 1.0 - (atten * 0.98)
        let sideGain = (1.0 + width * 0.55) * (1.0 + atten * 0.12)
        var lp = bassLP
        var hp = airHP

        for i in 0..<frameCount {
            let l = left[i]
            let r = right[i]
            let mid = 0.5 * (l + r)
            let side = 0.5 * (l - r)

            let preservedMid = lp.process(mid) + hp.process(mid)
            let midVocal = mid - preservedMid
            let newMid = preservedMid + (midVocal * vocalKeep)
            let newSide = side * sideGain

            left[i] = Self.fastSoftClip(newMid + newSide)
            right[i] = Self.fastSoftClip(newMid - newSide)
        }

        bassLP = lp
        airHP = hp
    }
}

/// Selectable Qipao audio quality tiers (`medium`, `higher`, `highest`, `lossless`, `hi_res`, `spatial`).
public enum QipaoAudioQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case medium = "medium"
    case higher = "higher"
    case highest = "highest"
    case lossless = "lossless"
    case hiRes = "hi_res"
    case spatial = "spatial"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .medium: return QipaoL10n.s("标准音质")
        case .higher: return QipaoL10n.s("较高音质")
        case .highest: return QipaoL10n.s("极高音质")
        case .lossless: return QipaoL10n.s("无损音质")
        case .hiRes: return QipaoL10n.s("录音室音质")
        case .spatial: return QipaoL10n.s("全景声")
        }
    }

    public var badgeLabel: String {
        switch self {
        case .medium: return QipaoL10n.s("标准")
        case .higher: return QipaoL10n.s("较高")
        case .highest: return QipaoL10n.s("极高")
        case .lossless: return QipaoL10n.s("无损")
        case .hiRes: return QipaoL10n.s("录音室")
        case .spatial: return QipaoL10n.s("全景声")
        }
    }

    /// Official Qipao `qualityLabelMap` membership stage (`svip` for `hi_res` and `spatial`, `vip` for `lossless`).
    public var requiredVIPTier: QipaoVIPTier {
        switch self {
        case .hiRes, .spatial: return .svip
        case .lossless: return .vip
        case .medium, .higher, .highest: return .none
        }
    }

    /// Fallback preference ranking when the exact requested tier is unavailable on a song.
    public var fallbackPreferenceOrder: [QipaoAudioQuality] {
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
public struct QipaoTrackV2Response: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var track: QipaoTrack?
    public var lyric: QipaoRawLyric?
    public var trackPlayer: QipaoTrackPlayerPayload?
    public var expireAt: Int64?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case track
        case lyric
        case trackPlayer = "track_player"
        case expireAt = "expire_at"
    }
}

public struct QipaoTrackPlayerPayload: Codable, Equatable, Hashable, Sendable {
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
        self.mediaID = QipaoFlexibleDecode.string(from: c, forKey: .mediaID)
        self.expireAt = QipaoFlexibleDecode.int64(from: c, forKey: .expireAt)
        self.videoModelType = QipaoFlexibleDecode.int(from: c, forKey: .videoModelType)
        self.videoModelString = try? c.decodeIfPresent(String.self, forKey: .videoModelString)
        self.urlPlayerInfo = try? c.decodeIfPresent(String.self, forKey: .urlPlayerInfo)
    }

    public func parsedVideoStreams() -> [QipaoVideoStreamEntry] {
        guard let raw = videoModelString,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(QipaoEmbeddedVideoModel.self, from: data) else {
            return []
        }
        return decoded.allEntries
    }
}

/// Response from `POST /luna/pc/video_v2` (`GetVideoV2`) for `ugc_video` and `mv` entities.
public struct QipaoVideoV2Response: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var video: QipaoVideo?
    public var playerInfos: [QipaoTrackPlayerPayload]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case video
        case playerInfos = "player_infos"
    }

    public var primaryPlayerPayload: QipaoTrackPlayerPayload? {
        if let full = playerInfos?.first(where: { $0.videoModelType == 1 }) {
            return full
        }
        return playerInfos?.first
    }
}

/// Fallback `url_player_info` response (`Result.Data.PlayInfoList[]` used by both `track_v2` and `video_v2`).
public struct QipaoURLPlayerInfoResponse: Decodable, Sendable {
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
            self.bitrate = QipaoFlexibleDecode.int(from: c, forKey: .bitrate)
            self.playAuth = try? c.decodeIfPresent(String.self, forKey: .playAuth)
        }

        public func asStreamEntry() -> QipaoVideoStreamEntry? {
            guard let mainPlayURL, !mainPlayURL.isEmpty else { return nil }
            let enc: QipaoEncryptInfo? = {
                guard let playAuth, !playAuth.isEmpty else { return nil }
                return QipaoEncryptInfo(encrypt: true, kid: nil, spadeA: playAuth, encryptionMethod: nil)
            }()
            return QipaoVideoStreamEntry(
                mainURL: mainPlayURL,
                backupURL: backupPlayURL,
                backupURL1: nil,
                videoMeta: QipaoVideoMeta(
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

    public var streamEntries: [QipaoVideoStreamEntry] {
        (result?.data?.playInfoList ?? []).compactMap { $0.asStreamEntry() }
    }
}

/// Decodes `track_player.video_model`, where `video_list` can be either an array or a dictionary keyed by index/tier.
public struct QipaoEmbeddedVideoModel: Decodable, Sendable {
    public let allEntries: [QipaoVideoStreamEntry]

    enum CodingKeys: String, CodingKey {
        case videoList = "video_list"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let array = try? c.decode([QipaoVideoStreamEntry].self, forKey: .videoList) {
            self.allEntries = array
        } else if let dict = try? c.decode([String: QipaoVideoStreamEntry].self, forKey: .videoList) {
            self.allEntries = dict.keys.sorted().compactMap { dict[$0] }
        } else {
            self.allEntries = []
        }
    }
}

public struct QipaoVideoStreamEntry: Codable, Equatable, Sendable {
    public var mainURL: String?
    public var backupURL: String?
    public var backupURL1: String?
    public var videoMeta: QipaoVideoMeta?
    public var encryptInfo: QipaoEncryptInfo?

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

public struct QipaoVideoMeta: Codable, Equatable, Sendable {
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

public struct QipaoEncryptInfo: Codable, Equatable, Sendable {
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

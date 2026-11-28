import Foundation
import Support

/// Track commercial/entitlement label metadata (`track.label_info`).
public struct QishuiTrackLabelInfo: Codable, Equatable, Hashable, Sendable {
    public var onlyVIPPlayable: Bool?
    public var isOriginal: Bool?
    public var onSale: Bool?
    public var isAISong: Bool?
    public var newReleaseText: String?

    private struct TextLabel: Codable {
        var text: String?
    }

    enum CodingKeys: String, CodingKey {
        case onlyVIPPlayable = "only_vip_playable"
        case isOriginal = "is_original"
        case onSale = "on_sale"
        case isAISong = "is_ai"
        case aiSong = "ai_song"
        case aiCreate = "ai_create"
        case newReleaseLabel = "new_release_label"
        case aiLabel = "ai_label"
    }

    public init(
        onlyVIPPlayable: Bool? = nil,
        isOriginal: Bool? = nil,
        onSale: Bool? = nil,
        isAISong: Bool? = nil,
        newReleaseText: String? = nil
    ) {
        self.onlyVIPPlayable = onlyVIPPlayable
        self.isOriginal = isOriginal
        self.onSale = onSale
        self.isAISong = isAISong
        self.newReleaseText = newReleaseText
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.onlyVIPPlayable = QishuiFlexibleDecode.bool(from: c, forKey: .onlyVIPPlayable)
        self.isOriginal = QishuiFlexibleDecode.bool(from: c, forKey: .isOriginal)
        self.onSale = QishuiFlexibleDecode.bool(from: c, forKey: .onSale)
        let aiFlag = QishuiFlexibleDecode.bool(from: c, forKey: .isAISong)
            ?? QishuiFlexibleDecode.bool(from: c, forKey: .aiSong)
            ?? QishuiFlexibleDecode.bool(from: c, forKey: .aiCreate)
        let aiText = (try? c.decodeIfPresent(TextLabel.self, forKey: .aiLabel))?.text
        self.isAISong = (aiFlag == true) || (aiText?.isEmpty == false)
        self.newReleaseText = (try? c.decodeIfPresent(TextLabel.self, forKey: .newReleaseLabel))?.text
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(onlyVIPPlayable, forKey: .onlyVIPPlayable)
        try c.encodeIfPresent(isOriginal, forKey: .isOriginal)
        try c.encodeIfPresent(onSale, forKey: .onSale)
        try c.encodeIfPresent(isAISong, forKey: .isAISong)
    }
}

/// Qishui song entity (`track` / `ugc_clip` / converted `QishuiVideo`).
public struct QishuiTrack: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var subName: String?
    /// Media type from GoAPI: `"track"`, `"ugc_clip"`, `"ugc_video"`, or `"mv"`.
    public var mediaType: String?
    /// Duration in milliseconds (`184298` = 184.298s).
    public var durationMs: Int?
    public var album: QishuiAlbum?
    public var artists: [QishuiArtist]?
    public var vid: String?
    public var directCoverURL: QishuiURLInfo?
    public var state: QishuiTrackState?
    public var stats: QishuiTrackStats?
    public var chorus: QishuiChorus?
    public var preview: QishuiChorus?
    public var nodes: [QishuiVideoNode]?
    public var bitRates: [QishuiBitRateDescriptor]?
    public var labelInfo: QishuiTrackLabelInfo?
    public var videoWidth: Int?
    public var videoHeight: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case subName = "sub_name"
        case mediaType = "media_type"
        case durationMs = "duration"
        case album
        case artists
        case vid
        case directCoverURL = "cover_url"
        case state
        case stats
        case chorus
        case preview
        case nodes
        case bitRates = "bit_rates"
        case labelInfo = "label_info"
        case videoWidth = "width"
        case videoHeight = "height"
    }

    public init(
        id: String,
        name: String,
        subName: String? = nil,
        mediaType: String? = "track",
        durationMs: Int? = nil,
        album: QishuiAlbum? = nil,
        artists: [QishuiArtist]? = nil,
        vid: String? = nil,
        directCoverURL: QishuiURLInfo? = nil,
        state: QishuiTrackState? = nil,
        stats: QishuiTrackStats? = nil,
        chorus: QishuiChorus? = nil,
        preview: QishuiChorus? = nil,
        nodes: [QishuiVideoNode]? = nil,
        bitRates: [QishuiBitRateDescriptor]? = nil,
        labelInfo: QishuiTrackLabelInfo? = nil,
        videoWidth: Int? = nil,
        videoHeight: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.subName = subName
        self.mediaType = mediaType
        self.durationMs = durationMs
        self.album = album
        self.artists = artists
        self.vid = vid
        self.directCoverURL = directCoverURL
        self.state = state
        self.stats = stats
        self.preview = preview
        self.nodes = nodes
        self.chorus = Self.resolveChorus(
            chorus: chorus,
            preview: preview,
            nodes: nodes,
            durationMs: durationMs
        )
        self.bitRates = bitRates
        self.labelInfo = labelInfo
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.subName = try? c.decodeIfPresent(String.self, forKey: .subName)
        self.mediaType = (try? c.decodeIfPresent(String.self, forKey: .mediaType)) ?? "track"
        let decodedDurationMs = QishuiFlexibleDecode.int(from: c, forKey: .durationMs)
        self.durationMs = decodedDurationMs
        self.album = try? c.decodeIfPresent(QishuiAlbum.self, forKey: .album)
        self.artists = try? c.decodeIfPresent([QishuiArtist].self, forKey: .artists)
        self.vid = QishuiFlexibleDecode.string(from: c, forKey: .vid)
        self.directCoverURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .directCoverURL)
        self.state = try? c.decodeIfPresent(QishuiTrackState.self, forKey: .state)
        self.stats = try? c.decodeIfPresent(QishuiTrackStats.self, forKey: .stats)
        let rawChorus = try? c.decodeIfPresent(QishuiChorus.self, forKey: .chorus)
        let rawPreview = try? c.decodeIfPresent(QishuiChorus.self, forKey: .preview)
        let rawNodes = try? c.decodeIfPresent([QishuiVideoNode].self, forKey: .nodes)
        self.preview = rawPreview
        self.nodes = rawNodes
        self.chorus = Self.resolveChorus(
            chorus: rawChorus,
            preview: rawPreview,
            nodes: rawNodes,
            durationMs: decodedDurationMs
        )
        self.bitRates = try? c.decodeIfPresent([QishuiBitRateDescriptor].self, forKey: .bitRates)
        self.labelInfo = try? c.decodeIfPresent(QishuiTrackLabelInfo.self, forKey: .labelInfo)
        self.videoWidth = QishuiFlexibleDecode.int(from: c, forKey: .videoWidth)
        self.videoHeight = QishuiFlexibleDecode.int(from: c, forKey: .videoHeight)
    }

    /// Resolves Qishui's chorus highlight segment across `chorus` (`{"start": 60480, "duration": 0}`),
    /// `nodes` (`type == 2`), and `preview` (`{"start": 60480, "duration": 30001}`).
    public static func resolveChorus(
        chorus: QishuiChorus?,
        preview: QishuiChorus?,
        nodes: [QishuiVideoNode]?,
        durationMs: Int?
    ) -> QishuiChorus? {
        let chorusNode = nodes?.first(where: { $0.type == 2 })
        let startCandidates = [
            chorus?.startTimeMs,
            chorusNode?.start,
            preview?.startTimeMs
        ].compactMap { $0 }
        guard let startMs = startCandidates.first(where: { $0 >= 0 }) else {
            return chorus
        }
        let durationCandidates = [
            chorus?.durationMs,
            chorusNode?.duration,
            preview?.durationMs
        ].compactMap { $0 }
        var resolvedDuration = durationCandidates.first(where: { $0 >= 5_000 }) ?? 30_000
        if let totalMs = durationMs, totalMs > startMs + 5_000 {
            resolvedDuration = min(resolvedDuration, totalMs - startMs)
        }
        return QishuiChorus(startTimeMs: startMs, durationMs: max(5_000, resolvedDuration))
    }

    public var effectiveMediaType: String {
        let trimmed = (mediaType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "track" : trimmed
    }

    public var isVideoEntity: Bool {
        let mt = effectiveMediaType
        return mt == "ugc_video" || mt == "mv"
    }

    public var isVIPOnly: Bool {
        labelInfo?.onlyVIPPlayable == true
    }

    public var isAICreated: Bool {
        if labelInfo?.isAISong == true { return true }
        if let sub = subName, sub.localizedCaseInsensitiveContains("AI创作") || sub.localizedCaseInsensitiveContains("AI生成") {
            return true
        }
        return name.contains("（AI）") || name.contains("(AI版)")
    }

    public var isOriginalSong: Bool {
        labelInfo?.isOriginal == true
    }

    public var durationSeconds: Int? {
        guard let ms = durationMs, ms > 0 else { return nil }
        if ms > 1_000 {
            return max(1, Int((Double(ms) / 1000.0).rounded()))
        }
        return ms
    }

    public var artistDisplayName: String {
        let joined = (artists ?? []).map(\.name).filter { !$0.isEmpty }.joined(separator: " / ")
        return joined.isEmpty ? QishuiL10n.s("未知歌手") : joined
    }

    public var albumDisplayName: String {
        album?.name ?? ""
    }

    public func coverURL(sidePixels: Int = 600) -> URL? {
        directCoverURL?.resolvedURL(sidePixels: sidePixels)
            ?? album?.urlCover?.resolvedURL(sidePixels: sidePixels)
            ?? artists?.first?.urlAvatar?.resolvedURL(sidePixels: sidePixels)
    }

    /// Converts a live Qishui track or video into `StoreTrack` (`mimeType` encodes exact Qishui `media_type` and `chorus`).
    public func toStoreTrack(date: Int64 = Int64(Date().timeIntervalSince1970), localPath: String? = nil) -> StoreTrack {
        let maxSize = bitRates?.compactMap(\.size).max() ?? 0
        let coverStr = coverURL(sidePixels: 640)?.absoluteString
        let mt = effectiveMediaType
        var encodedMime = isVideoEntity ? "video/mp4;qishui=\(mt)" : "audio/mp4;qishui=\(mt)"
        if let s = chorus?.startTimeMs, let d = chorus?.durationMs, s >= 0, d > 0 {
            encodedMime += ";chorus=\(s),\(d)"
        }
        if isAICreated {
            encodedMime += ";ai=1"
        }
        if isOriginalSong {
            encodedMime += ";orig=1"
        }
        if let w = videoWidth, let h = videoHeight, w > 0, h > 0 {
            encodedMime += ";vaspect=\(w),\(h)"
        }
        let ext = isVideoEntity ? "mp4" : "m4a"
        return StoreTrack(
            uniqueId: id,
            chatId: 386_088,
            messageId: Int64(id.suffix(12)) ?? 0,
            fileId: isVIPOnly ? 2 : 1,
            coverFileId: coverStr != nil ? 1 : nil,
            title: name,
            performer: artistDisplayName,
            fileName: albumDisplayName.isEmpty ? "\(name).\(ext)" : albumDisplayName,
            duration: durationSeconds,
            size: maxSize,
            date: date,
            localPath: localPath,
            miniArtwork: nil,
            coverUniqueId: coverStr,
            mimeType: encodedMime
        )
    }
}

/// Video highlight/chorus node (`video.nodes[]`, `type == 2` is CHORUS).
public struct QishuiVideoNode: Codable, Equatable, Hashable, Sendable {
    public var type: Int?
    public var start: Int?
    public var duration: Int?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = QishuiFlexibleDecode.int(from: c, forKey: .type)
        self.start = QishuiFlexibleDecode.int(from: c, forKey: .start)
        self.duration = QishuiFlexibleDecode.int(from: c, forKey: .duration)
    }
}

/// Qishui MV / Douyin UGC music video entity (`entity.video`, `mvs[]`, `hot_mvs[]`).
public struct QishuiVideo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var videoID: String
    public var type: String?
    public var title: String
    public var coverURLInfo: QishuiURLInfo?
    public var imageURLInfo: QishuiURLInfo?
    public var artists: [QishuiArtist]?
    public var owner: QishuiUserProfile?
    public var album: QishuiAlbum?
    public var durationMs: Int?
    public var vid: String?
    public var width: Int?
    public var height: Int?
    public var nodes: [QishuiVideoNode]?
    public var state: QishuiTrackState?
    public var stats: QishuiTrackStats?
    public var labelInfo: QishuiTrackLabelInfo?

    public var id: String { videoID }

    enum CodingKeys: String, CodingKey {
        case videoID = "video_id"
        case id
        case type
        case mediaType = "media_type"
        case title
        case name
        case coverURLInfo = "cover_url"
        case imageURLInfo = "image_url"
        case artists
        case owner
        case author
        case userInfo = "user_info"
        case album
        case durationMs = "duration"
        case vid
        case width
        case height
        case nodes
        case state
        case stats
        case labelInfo = "label_info"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.videoID = QishuiFlexibleDecode.string(from: c, forKey: .videoID)
            ?? QishuiFlexibleDecode.string(from: c, forKey: .id)
            ?? ""
        self.type = (try? c.decodeIfPresent(String.self, forKey: .type))
            ?? (try? c.decodeIfPresent(String.self, forKey: .mediaType))
            ?? "ugc_video"
        self.title = (try? c.decodeIfPresent(String.self, forKey: .title))
            ?? (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? ""
        self.coverURLInfo = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .coverURLInfo)
        self.imageURLInfo = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .imageURLInfo)
        self.artists = try? c.decodeIfPresent([QishuiArtist].self, forKey: .artists)
        self.owner = (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .owner))
            ?? (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .author))
            ?? (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .userInfo))
        self.album = try? c.decodeIfPresent(QishuiAlbum.self, forKey: .album)
        self.durationMs = QishuiFlexibleDecode.int(from: c, forKey: .durationMs)
        self.vid = QishuiFlexibleDecode.string(from: c, forKey: .vid)
        self.width = QishuiFlexibleDecode.int(from: c, forKey: .width)
        self.height = QishuiFlexibleDecode.int(from: c, forKey: .height)
        self.nodes = try? c.decodeIfPresent([QishuiVideoNode].self, forKey: .nodes)
        self.state = try? c.decodeIfPresent(QishuiTrackState.self, forKey: .state)
        self.stats = try? c.decodeIfPresent(QishuiTrackStats.self, forKey: .stats)
        self.labelInfo = try? c.decodeIfPresent(QishuiTrackLabelInfo.self, forKey: .labelInfo)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(videoID, forKey: .videoID)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(coverURLInfo, forKey: .coverURLInfo)
        try c.encodeIfPresent(imageURLInfo, forKey: .imageURLInfo)
        try c.encodeIfPresent(artists, forKey: .artists)
        try c.encodeIfPresent(owner, forKey: .owner)
        try c.encodeIfPresent(album, forKey: .album)
        try c.encodeIfPresent(durationMs, forKey: .durationMs)
        try c.encodeIfPresent(vid, forKey: .vid)
        try c.encodeIfPresent(width, forKey: .width)
        try c.encodeIfPresent(height, forKey: .height)
        try c.encodeIfPresent(nodes, forKey: .nodes)
        try c.encodeIfPresent(state, forKey: .state)
        try c.encodeIfPresent(stats, forKey: .stats)
        try c.encodeIfPresent(labelInfo, forKey: .labelInfo)
    }

    /// Adapts a Qishui MV or Douyin `ugc_video` into `QishuiTrack` so queues, playlists, search, and `Player` handle it uniformly.
    public func asPlayableTrack() -> QishuiTrack? {
        guard !videoID.isEmpty else { return nil }
        let normalizedType: String = {
            let raw = (type ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw == "mv" || raw == "ugc_video" { return raw }
            return "ugc_video"
        }()
        var resolvedArtists = (artists ?? []).filter { !$0.name.isEmpty }
        if resolvedArtists.isEmpty, let owner, !owner.displayName.isEmpty {
            resolvedArtists = [
                QishuiArtist(
                    id: owner.id,
                    name: owner.displayName,
                    urlAvatar: owner.mediumAvatarURL ?? owner.largerAvatarURL
                )
            ]
        }
        let chorusNode = nodes?.first(where: { $0.type == 2 })
        let videoChorus = chorusNode.flatMap { node -> QishuiChorus? in
            guard let s = node.start, s >= 0 else { return nil }
            let rawD = node.duration ?? 0
            let effectiveD = rawD >= 5_000 ? rawD : 30_000
            return QishuiChorus(startTimeMs: s, durationMs: effectiveD)
        }
        return QishuiTrack(
            id: videoID,
            name: title.isEmpty ? QishuiL10n.s("视频音乐") : title,
            subName: nil,
            mediaType: normalizedType,
            durationMs: durationMs,
            album: album,
            artists: resolvedArtists.isEmpty ? artists : resolvedArtists,
            vid: vid,
            directCoverURL: coverURLInfo ?? imageURLInfo,
            state: state,
            stats: stats,
            chorus: videoChorus,
            nodes: nodes,
            bitRates: nil,
            labelInfo: labelInfo,
            videoWidth: width,
            videoHeight: height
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
        case start
        case startTimeMs = "start_time"
        case durationMs = "duration"
    }

    public init(startTimeMs: Int? = nil, durationMs: Int? = nil) {
        self.startTimeMs = startTimeMs
        self.durationMs = durationMs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.startTimeMs = QishuiFlexibleDecode.int(from: c, forKey: .start)
            ?? QishuiFlexibleDecode.int(from: c, forKey: .startTimeMs)
        self.durationMs = QishuiFlexibleDecode.int(from: c, forKey: .durationMs)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(startTimeMs, forKey: .start)
        try c.encodeIfPresent(durationMs, forKey: .durationMs)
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
        public var video: QishuiVideo?
        public var playlist: QishuiPlaylist?
        public var album: QishuiAlbum?
        public var artist: QishuiArtist?

        enum CodingKeys: String, CodingKey {
            case track
            case trackWrapper = "track_wrapper"
            case video
            case playlist
            case album
            case artist
        }
    }

    public struct TrackWrapper: Codable, Equatable, Sendable {
        public var track: QishuiTrack?
    }

    public var resolvedTrack: QishuiTrack? {
        entity?.track ?? entity?.trackWrapper?.track ?? entity?.video?.asPlayableTrack()
    }
}

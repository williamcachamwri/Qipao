import Foundation
import Support

/// Track commercial/entitlement label metadata (`track.label_info`).
public struct QipaoTrackLabelInfo: Codable, Equatable, Hashable, Sendable {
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
        self.onlyVIPPlayable = QipaoFlexibleDecode.bool(from: c, forKey: .onlyVIPPlayable)
        self.isOriginal = QipaoFlexibleDecode.bool(from: c, forKey: .isOriginal)
        self.onSale = QipaoFlexibleDecode.bool(from: c, forKey: .onSale)
        let aiFlag = QipaoFlexibleDecode.bool(from: c, forKey: .isAISong)
            ?? QipaoFlexibleDecode.bool(from: c, forKey: .aiSong)
            ?? QipaoFlexibleDecode.bool(from: c, forKey: .aiCreate)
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

/// Qipao song entity (`track` / `ugc_clip` / converted `QipaoVideo`).
public struct QipaoTrack: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var subName: String?
    /// Media type from GoAPI: `"track"`, `"ugc_clip"`, `"ugc_video"`, or `"mv"`.
    public var mediaType: String?
    /// Duration in milliseconds (`184298` = 184.298s).
    public var durationMs: Int?
    public var album: QipaoAlbum?
    public var artists: [QipaoArtist]?
    public var vid: String?
    public var directCoverURL: QipaoURLInfo?
    public var state: QipaoTrackState?
    public var stats: QipaoTrackStats?
    public var chorus: QipaoChorus?
    public var preview: QipaoChorus?
    public var nodes: [QipaoVideoNode]?
    public var bitRates: [QipaoBitRateDescriptor]?
    public var labelInfo: QipaoTrackLabelInfo?
    public var videoWidth: Int?
    public var videoHeight: Int?
    /// Preserves raw multi-line video description for timestamped chapter & `#hashtag` extraction.
    public var rawDescription: String?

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
        album: QipaoAlbum? = nil,
        artists: [QipaoArtist]? = nil,
        vid: String? = nil,
        directCoverURL: QipaoURLInfo? = nil,
        state: QipaoTrackState? = nil,
        stats: QipaoTrackStats? = nil,
        chorus: QipaoChorus? = nil,
        preview: QipaoChorus? = nil,
        nodes: [QipaoVideoNode]? = nil,
        bitRates: [QipaoBitRateDescriptor]? = nil,
        labelInfo: QipaoTrackLabelInfo? = nil,
        videoWidth: Int? = nil,
        videoHeight: Int? = nil,
        rawDescription: String? = nil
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
        self.rawDescription = rawDescription
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.subName = try? c.decodeIfPresent(String.self, forKey: .subName)
        self.mediaType = (try? c.decodeIfPresent(String.self, forKey: .mediaType)) ?? "track"
        let decodedDurationMs = QipaoFlexibleDecode.int(from: c, forKey: .durationMs)
        self.durationMs = decodedDurationMs
        self.album = try? c.decodeIfPresent(QipaoAlbum.self, forKey: .album)
        self.artists = try? c.decodeIfPresent([QipaoArtist].self, forKey: .artists)
        self.vid = QipaoFlexibleDecode.string(from: c, forKey: .vid)
        self.directCoverURL = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .directCoverURL)
        self.state = try? c.decodeIfPresent(QipaoTrackState.self, forKey: .state)
        self.stats = try? c.decodeIfPresent(QipaoTrackStats.self, forKey: .stats)
        let rawChorus = try? c.decodeIfPresent(QipaoChorus.self, forKey: .chorus)
        let rawPreview = try? c.decodeIfPresent(QipaoChorus.self, forKey: .preview)
        let rawNodes = try? c.decodeIfPresent([QipaoVideoNode].self, forKey: .nodes)
        self.preview = rawPreview
        self.nodes = rawNodes
        self.chorus = Self.resolveChorus(
            chorus: rawChorus,
            preview: rawPreview,
            nodes: rawNodes,
            durationMs: decodedDurationMs
        )
        self.bitRates = try? c.decodeIfPresent([QipaoBitRateDescriptor].self, forKey: .bitRates)
        self.labelInfo = try? c.decodeIfPresent(QipaoTrackLabelInfo.self, forKey: .labelInfo)
        self.videoWidth = QipaoFlexibleDecode.int(from: c, forKey: .videoWidth)
        self.videoHeight = QipaoFlexibleDecode.int(from: c, forKey: .videoHeight)
    }

    /// Resolves Qipao's chorus highlight segment across `chorus` (`{"start": 60480, "duration": 0}`),
    /// `nodes` (`type == 2`), and `preview` (`{"start": 60480, "duration": 30001}`).
    public static func resolveChorus(
        chorus: QipaoChorus?,
        preview: QipaoChorus?,
        nodes: [QipaoVideoNode]?,
        durationMs: Int?
    ) -> QipaoChorus? {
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
        return QipaoChorus(startTimeMs: startMs, durationMs: max(5_000, resolvedDuration))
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
        return joined.isEmpty ? QipaoL10n.s("未知歌手") : joined
    }

    public var albumDisplayName: String {
        album?.name ?? ""
    }

    public func coverURL(sidePixels: Int = 600) -> URL? {
        directCoverURL?.resolvedURL(sidePixels: sidePixels)
            ?? album?.urlCover?.resolvedURL(sidePixels: sidePixels)
            ?? artists?.first?.urlAvatar?.resolvedURL(sidePixels: sidePixels)
    }

    /// Extracts clean `#hashtag` tokens (without leading `#`) from video subtitle / description.
    public var extractedHashtags: [String] {
        let combined = [subName, rawDescription].compactMap { $0 }.joined(separator: " ")
        guard combined.contains("#") else { return [] }
        let pattern = #"#([^\s#，。！？,.!?；;：:]{1,24})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = combined as NSString
        let matches = regex.matches(in: combined, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var tags: [String] = []
        for m in matches where m.numberOfRanges >= 2 {
            let tag = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tag.isEmpty, seen.insert(tag).inserted {
                tags.append(tag)
            }
            if tags.count >= 6 { break }
        }
        return tags
    }

    /// Converts a live Qipao track or video into `StoreTrack` (`mimeType` encodes exact Qipao `media_type` and `chorus`).
    public func toStoreTrack(date: Int64 = Int64(Date().timeIntervalSince1970), localPath: String? = nil) -> StoreTrack {
        let maxSize = bitRates?.compactMap(\.size).max() ?? 0
        let coverStr = coverURL(sidePixels: 640)?.absoluteString
        let mt = effectiveMediaType
        var encodedMime = isVideoEntity ? "video/mp4;qipao=\(mt)" : "audio/mp4;qipao=\(mt)"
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

/// Video highlight/chorus/chapter node (`video.nodes[]`, `type == 2` is CHORUS).
public struct QipaoVideoNode: Codable, Equatable, Hashable, Sendable {
    public var type: Int?
    public var start: Int?
    public var duration: Int?
    public var title: String?

    enum CodingKeys: String, CodingKey {
        case type
        case start
        case duration
        case title
        case name
        case desc
    }

    public init(type: Int? = nil, start: Int? = nil, duration: Int? = nil, title: String? = nil) {
        self.type = type
        self.start = start
        self.duration = duration
        self.title = title
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.type = QipaoFlexibleDecode.int(from: c, forKey: .type)
        self.start = QipaoFlexibleDecode.int(from: c, forKey: .start)
        self.duration = QipaoFlexibleDecode.int(from: c, forKey: .duration)
        if let t = try? c.decodeIfPresent(String.self, forKey: .title) {
            self.title = t
        } else if let n = try? c.decodeIfPresent(String.self, forKey: .name) {
            self.title = n
        } else {
            self.title = try? c.decodeIfPresent(String.self, forKey: .desc)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encodeIfPresent(start, forKey: .start)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(title, forKey: .title)
    }
}

/// Qipao MV / Douyin UGC music video entity (`entity.video`, `entity.video_wrapper.video`, `mvs[]`, `hot_mvs[]`).
public struct QipaoVideo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public struct WarnInfo: Codable, Equatable, Hashable, Sendable {
        public var title: String?
        public var content: String?
    }

    public var videoID: String
    public var type: String?
    public var title: String
    public var desc: String?
    public var coverURLInfo: QipaoURLInfo?
    public var shareCoverURLInfo: QipaoURLInfo?
    public var imageURLInfo: QipaoURLInfo?
    public var landscapeBackgroundURLInfo: QipaoURLInfo?
    public var artists: [QipaoArtist]?
    public var owner: QipaoUserProfile?
    public var album: QipaoAlbum?
    public var durationMs: Int?
    public var vid: String?
    public var width: Int?
    public var height: Int?
    public var nodes: [QipaoVideoNode]?
    public var state: QipaoTrackState?
    public var stats: QipaoTrackStats?
    public var labelInfo: QipaoTrackLabelInfo?
    public var videoTypes: [String]?
    public var warnInfo: WarnInfo?
    public var playerInfos: [QipaoTrackPlayerPayload]?

    public var id: String { videoID }

    enum CodingKeys: String, CodingKey {
        case videoID = "video_id"
        case id
        case type
        case mediaType = "media_type"
        case title
        case name
        case description
        case desc
        case coverURLInfo = "cover_url"
        case shareCoverURLInfo = "share_cover_url"
        case imageURLInfo = "image_url"
        case landscapeBackgroundURLInfo = "landscape_background_url"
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
        case videoTypes = "video_type"
        case warnInfo = "warn_info"
        case playerInfos = "player_infos"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.videoID = QipaoFlexibleDecode.string(from: c, forKey: .videoID)
            ?? QipaoFlexibleDecode.string(from: c, forKey: .id)
            ?? ""
        let typeA = try? c.decode(String.self, forKey: .type)
        let typeB = try? c.decode(String.self, forKey: .mediaType)
        self.type = typeA ?? typeB ?? "ugc_video"
        let titleA = try? c.decode(String.self, forKey: .title)
        let titleB = try? c.decode(String.self, forKey: .name)
        let descA = try? c.decodeIfPresent(String.self, forKey: .description)
        let descB = try? c.decodeIfPresent(String.self, forKey: .desc)
        let resolvedDesc = (descA?.isEmpty == false ? descA : nil) ?? (descB?.isEmpty == false ? descB : nil)
        self.desc = resolvedDesc
        let rawTitle = (titleA?.isEmpty == false ? titleA : nil) ?? (titleB?.isEmpty == false ? titleB : nil) ?? resolvedDesc ?? ""
        self.title = rawTitle
        self.coverURLInfo = try? c.decode(QipaoURLInfo.self, forKey: .coverURLInfo)
        self.shareCoverURLInfo = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .shareCoverURLInfo)
        self.imageURLInfo = try? c.decode(QipaoURLInfo.self, forKey: .imageURLInfo)
        self.landscapeBackgroundURLInfo = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .landscapeBackgroundURLInfo)
        self.artists = try? c.decode([QipaoArtist].self, forKey: .artists)
        if let o = try? c.decode(QipaoUserProfile.self, forKey: .owner) {
            self.owner = o
        } else if let o = try? c.decode(QipaoUserProfile.self, forKey: .author) {
            self.owner = o
        } else {
            self.owner = try? c.decode(QipaoUserProfile.self, forKey: .userInfo)
        }
        self.album = try? c.decodeIfPresent(QipaoAlbum.self, forKey: .album)
        self.durationMs = QipaoFlexibleDecode.int(from: c, forKey: .durationMs)
        self.vid = QipaoFlexibleDecode.string(from: c, forKey: .vid)
        self.width = QipaoFlexibleDecode.int(from: c, forKey: .width)
        self.height = QipaoFlexibleDecode.int(from: c, forKey: .height)
        self.nodes = try? c.decodeIfPresent([QipaoVideoNode].self, forKey: .nodes)
        self.state = try? c.decodeIfPresent(QipaoTrackState.self, forKey: .state)
        self.stats = try? c.decodeIfPresent(QipaoTrackStats.self, forKey: .stats)
        self.labelInfo = try? c.decodeIfPresent(QipaoTrackLabelInfo.self, forKey: .labelInfo)
        self.videoTypes = try? c.decodeIfPresent([String].self, forKey: .videoTypes)
        self.warnInfo = try? c.decodeIfPresent(WarnInfo.self, forKey: .warnInfo)
        self.playerInfos = try? c.decodeIfPresent([QipaoTrackPlayerPayload].self, forKey: .playerInfos)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(videoID, forKey: .videoID)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(desc, forKey: .description)
        try c.encodeIfPresent(coverURLInfo, forKey: .coverURLInfo)
        try c.encodeIfPresent(shareCoverURLInfo, forKey: .shareCoverURLInfo)
        try c.encodeIfPresent(imageURLInfo, forKey: .imageURLInfo)
        try c.encodeIfPresent(landscapeBackgroundURLInfo, forKey: .landscapeBackgroundURLInfo)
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
        try c.encodeIfPresent(videoTypes, forKey: .videoTypes)
        try c.encodeIfPresent(warnInfo, forKey: .warnInfo)
    }

    /// Splits a Douyin/Qishui caption like `"你问我怎么回到2025年夏天. #音乐分享 #戴上耳机"` into clean `(title, hashtagSubtitle)`.
    public static func cleanCaption(_ raw: String) -> (title: String, subtitle: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", nil) }
        guard let hashIdx = trimmed.firstIndex(of: "#"), hashIdx > trimmed.startIndex else {
            return (trimmed, nil)
        }
        let head = trimmed[..<hashIdx].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".。·")))
        let tail = trimmed[hashIdx...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !head.isEmpty else {
            return (trimmed, nil)
        }
        return (head, tail.isEmpty ? nil : tail)
    }

    /// Adapts a Qipao MV or Douyin `ugc_video` into `QipaoTrack` so queues, playlists, search, and `Player` handle it uniformly.
    public func asPlayableTrack() -> QipaoTrack? {
        guard !videoID.isEmpty else { return nil }
        let normalizedType: String = {
            let raw = (type ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw == "mv" || raw == "ugc_video" { return raw }
            return "ugc_video"
        }()
        var resolvedArtists = (artists ?? []).filter { !$0.name.isEmpty }
        if resolvedArtists.isEmpty, let owner, !owner.displayName.isEmpty {
            resolvedArtists = [
                QipaoArtist(
                    id: owner.id,
                    name: owner.displayName,
                    urlAvatar: owner.mediumAvatarURL ?? owner.largerAvatarURL
                )
            ]
        }
        let chorusNode = nodes?.first(where: { $0.type == 2 })
        let videoChorus = chorusNode.flatMap { node -> QipaoChorus? in
            guard let s = node.start, s >= 0 else { return nil }
            let rawD = node.duration ?? 0
            let effectiveD = rawD >= 5_000 ? rawD : 30_000
            return QipaoChorus(startTimeMs: s, durationMs: effectiveD)
        }
        let cleaned = Self.cleanCaption(title.isEmpty ? (desc ?? "") : title)
        var effectiveLabel = labelInfo
        let warnMentionsAI = (warnInfo?.title?.localizedCaseInsensitiveContains("AI") == true)
            || (warnInfo?.content?.localizedCaseInsensitiveContains("AI") == true)
        if warnMentionsAI {
            if effectiveLabel == nil {
                effectiveLabel = QipaoTrackLabelInfo(isAISong: true)
            } else {
                effectiveLabel?.isAISong = true
            }
        }
        let resolvedCoverURL: QipaoURLInfo? = {
            if let shareCoverURLInfo { return shareCoverURLInfo }
            if let coverURLInfo { return coverURLInfo }
            if let imageURLInfo { return imageURLInfo }
            return landscapeBackgroundURLInfo
        }()
        let built = QipaoTrack(
            id: videoID,
            name: cleaned.title.isEmpty ? QipaoL10n.s("视频音乐") : cleaned.title,
            subName: cleaned.subtitle,
            mediaType: normalizedType,
            durationMs: durationMs,
            album: album,
            artists: resolvedArtists.isEmpty ? artists : resolvedArtists,
            vid: vid,
            directCoverURL: resolvedCoverURL,
            state: state,
            stats: stats,
            chorus: videoChorus,
            nodes: nodes,
            bitRates: nil,
            labelInfo: effectiveLabel,
            videoWidth: width,
            videoHeight: height,
            rawDescription: desc
        )
        if let playerInfos, !playerInfos.isEmpty {
            QipaoDirectStreamRegistry.shared.register(
                trackID: videoID,
                previewURL: nil,
                playerInfos: playerInfos,
                plainLyrics: nil,
                isVideo: true,
                trackMetadata: built
            )
        }
        return built
    }
}

public struct QipaoTrackState: Codable, Equatable, Hashable, Sendable {
    public var isCollected: Bool?

    enum CodingKeys: String, CodingKey {
        case isCollected = "is_collected"
    }
}

public struct QipaoTrackStats: Codable, Equatable, Hashable, Sendable {
    public var countCollected: Int?
    public var countComment: Int?
    public var countShared: Int?
    public var countVisible: Int?

    enum CodingKeys: String, CodingKey {
        case countCollected = "count_collected"
        case countComment = "count_comment"
        case countCommented = "count_commented"
        case countShared = "count_shared"
        case countVisible = "count_visible"
    }

    public init(
        countCollected: Int? = nil,
        countComment: Int? = nil,
        countShared: Int? = nil,
        countVisible: Int? = nil
    ) {
        self.countCollected = countCollected
        self.countComment = countComment
        self.countShared = countShared
        self.countVisible = countVisible
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.countCollected = QipaoFlexibleDecode.int(from: c, forKey: .countCollected)
        self.countComment = QipaoFlexibleDecode.int(from: c, forKey: .countComment)
            ?? QipaoFlexibleDecode.int(from: c, forKey: .countCommented)
        self.countShared = QipaoFlexibleDecode.int(from: c, forKey: .countShared)
        self.countVisible = QipaoFlexibleDecode.int(from: c, forKey: .countVisible)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(countCollected, forKey: .countCollected)
        try c.encodeIfPresent(countComment, forKey: .countComment)
        try c.encodeIfPresent(countShared, forKey: .countShared)
        try c.encodeIfPresent(countVisible, forKey: .countVisible)
    }
}

public struct QipaoChorus: Codable, Equatable, Hashable, Sendable {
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
        self.startTimeMs = QipaoFlexibleDecode.int(from: c, forKey: .start)
            ?? QipaoFlexibleDecode.int(from: c, forKey: .startTimeMs)
        self.durationMs = QipaoFlexibleDecode.int(from: c, forKey: .durationMs)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(startTimeMs, forKey: .start)
        try c.encodeIfPresent(durationMs, forKey: .durationMs)
    }
}

public struct QipaoBitRateDescriptor: Codable, Equatable, Hashable, Sendable {
    public var quality: String?
    public var br: Int?
    public var size: Int64?
}

/// Polymorphic wrapper matching iOS `STNetProto.FeedItem` / `DisplayEntityWrapper` (`track_wrapper`, `video`, `video_wrapper`, `ranked_track`, `featured_track`).
public struct QipaoMediaEnvelope: Codable, Equatable, Sendable {
    public var id: String?
    public var type: String?
    public var entity: Entity?

    public struct Entity: Codable, Equatable, Sendable {
        public var track: QipaoTrack?
        public var trackWrapper: TrackWrapper?
        public var featuredTrack: TrackWrapper?
        public var rankedTrack: TrackWrapper?
        public var video: QipaoVideo?
        public var videoWrapper: VideoWrapper?
        public var playlist: QipaoPlaylist?
        public var album: QipaoAlbum?
        public var artist: QipaoArtist?

        enum CodingKeys: String, CodingKey {
            case track
            case trackWrapper = "track_wrapper"
            case featuredTrack = "featured_track"
            case rankedTrack = "ranked_track"
            case video
            case videoWrapper = "video_wrapper"
            case playlist
            case album
            case artist
        }
    }

    public struct TrackWrapper: Codable, Equatable, Sendable {
        public var track: QipaoTrack?
    }

    public struct VideoWrapper: Codable, Equatable, Sendable {
        public var video: QipaoVideo?
    }

    public var resolvedTrack: QipaoTrack? {
        guard let entity else { return nil }
        if let track = entity.track { return track }
        if let track = entity.trackWrapper?.track { return track }
        if let track = entity.featuredTrack?.track { return track }
        if let track = entity.rankedTrack?.track { return track }
        if let videoTrack = entity.video?.asPlayableTrack() { return videoTrack }
        if let wrappedVideoTrack = entity.videoWrapper?.video?.asPlayableTrack() { return wrappedVideoTrack }
        return nil
    }
}

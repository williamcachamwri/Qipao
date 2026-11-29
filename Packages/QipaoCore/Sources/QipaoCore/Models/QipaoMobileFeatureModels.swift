import Foundation
import QipaoLyrics
import Support

// MARK: - #1 Listen-Video V2 Modules, Categories & Timestamped Video Chapters

/// Official Qishui `听视频` category (`GET /luna/v2/feed/listen-video/module` -> `categories[]`).
public struct QipaoListenVideoCategory: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: Int64
    public var name: String
    public var symbol: String

    enum CodingKeys: String, CodingKey {
        case id
        case upperID = "ID"
        case name
        case upperName = "Name"
        case symbol
        case upperSymbol = "Symbol"
    }

    public init(id: Int64, name: String, symbol: String = "") {
        self.id = id
        self.name = name
        self.symbol = symbol
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.int64(from: c, forKey: .id)
            ?? QipaoFlexibleDecode.int64(from: c, forKey: .upperID)
            ?? 0
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? (try? c.decodeIfPresent(String.self, forKey: .upperName))
            ?? ""
        self.symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol))
            ?? (try? c.decodeIfPresent(String.self, forKey: .upperSymbol))
            ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(symbol, forKey: .symbol)
    }

    public var localizedName: String {
        QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(name) : QipaoL10n.s(name)
    }
}

/// Official Qishui `听视频` quick module (`GET /luna/v2/feed/listen-video/module` -> `modules[]`).
public struct QipaoListenVideoModule: Decodable, Equatable, Hashable, Identifiable, Sendable {
    public struct ExtraPlaylist: Decodable, Equatable, Hashable, Sendable {
        public var playlistID: String?
        public var mediaCount: Int?

        enum CodingKeys: String, CodingKey {
            case playlistID = "playlist_id"
            case mediaCount = "media_count"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.playlistID = QipaoFlexibleDecode.string(from: c, forKey: .playlistID)
            self.mediaCount = QipaoFlexibleDecode.int(from: c, forKey: .mediaCount)
        }
    }

    public struct Extra: Decodable, Equatable, Hashable, Sendable {
        public var playlist: ExtraPlaylist?
    }

    public var id: String { "\(type)|\(title)|\(playlistID ?? "")" }
    public var type: String
    public var title: String
    public var link: String?
    public var icon: QipaoURLInfo?
    public var playlistID: String?
    public var mediaCount: Int?

    enum CodingKeys: String, CodingKey {
        case type
        case title
        case link
        case icon
        case iconURL = "icon_url"
        case extra
    }

    public init(
        type: String,
        title: String,
        link: String? = nil,
        icon: QipaoURLInfo? = nil,
        playlistID: String? = nil,
        mediaCount: Int? = nil
    ) {
        self.type = type
        self.title = title
        self.link = link
        self.icon = icon
        self.playlistID = playlistID
        self.mediaCount = mediaCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLink = try? c.decodeIfPresent(String.self, forKey: .link)
        self.link = decodedLink
        let linkItems = decodedLink.flatMap { URLComponents(string: $0)?.queryItems } ?? []
        let linkType = linkItems.first(where: { $0.name == "listen_video_playlist_type" })?.value
        let linkPID = linkItems.first(where: { $0.name == "playlist_id" })?.value

        self.type = QipaoFlexibleDecode.string(from: c, forKey: .type) ?? linkType ?? ""
        self.title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        self.icon = (try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .icon))
            ?? (try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .iconURL))
        let extra = try? c.decodeIfPresent(Extra.self, forKey: .extra)
        self.playlistID = extra?.playlist?.playlistID ?? linkPID
        self.mediaCount = extra?.playlist?.mediaCount
    }

    public var iconResolvedURL: URL? {
        icon?.resolvedURL(sidePixels: 96)
    }

    public var localizedTitle: String {
        QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(title) : QipaoL10n.s(title)
    }
}

public struct QipaoListenVideoModuleResponse: Decodable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var categories: [QipaoListenVideoCategory]
    public var modules: [QipaoListenVideoModule]

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case categories
        case modules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.categories = ((try? c.decodeIfPresent([QipaoListenVideoCategory].self, forKey: .categories)) ?? [])
            .filter { $0.id > 0 && !$0.name.isEmpty }
        self.modules = ((try? c.decodeIfPresent([QipaoListenVideoModule].self, forKey: .modules)) ?? [])
            .filter { !$0.title.isEmpty }
    }
}

/// Interactive chapter / timestamp jump marker on music videos & 30–90 min `听视频` compilations.
public struct QipaoVideoChapter: Equatable, Hashable, Identifiable, Sendable {
    public var id: String { "\(Int(startSeconds * 10))|\(title)" }
    public let title: String
    public let startSeconds: TimeInterval
    public let durationSeconds: TimeInterval?

    public init(title: String, startSeconds: TimeInterval, durationSeconds: TimeInterval? = nil) {
        self.title = title
        self.startSeconds = max(0, startSeconds)
        self.durationSeconds = durationSeconds
    }

    public var formattedTimestamp: String {
        let total = max(0, Int(startSeconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

public extension QipaoTrack {
    /// True when this video is a long `听视频` compilation (`>= 10 minutes`).
    var isLongFormVideo: Bool {
        isVideoEntity && (durationMs ?? 0) >= 600_000
    }

    /// Extracts timestamped chapters from server `nodes[]`, inline `HH:MM:SS` / `MM:SS` tracklist lines,
    /// or clean segment markers for long `听视频` compilations (`>= 12 min`).
    var resolvedVideoChapters: [QipaoVideoChapter] {
        extractVideoChapters(fallbackDurationSeconds: Double(durationSeconds ?? 0))
    }

    func extractVideoChapters(fallbackDurationSeconds: TimeInterval) -> [QipaoVideoChapter] {
        let totalSecs = max(fallbackDurationSeconds, Double(durationSeconds ?? 0))
        var parsed: [QipaoVideoChapter] = []

        // 1. Parse explicit `MM:SS Title` or `HH:MM:SS Title` tracklist lines from description / subtitle
        let candidateText = [rawDescription, subName, name]
            .compactMap { $0 }
            .joined(separator: "\n")
        parsed.append(contentsOf: Self.parseTimestampChapters(from: candidateText, maxDuration: totalSecs))

        // 2. Include server `nodes[]` (such as chorus / highlight / track nodes)
        if let nodes, !nodes.isEmpty {
            for (idx, node) in nodes.enumerated() {
                guard let startMs = node.start, startMs >= 0 else { continue }
                let startSec = Double(startMs) / 1000.0
                if totalSecs > 0 && startSec >= totalSecs - 2 { continue }
                if parsed.contains(where: { abs($0.startSeconds - startSec) < 4 }) { continue }
                let durSec = node.duration.map { Double($0) / 1000.0 }
                let label: String = {
                    if let t = node.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                        return t
                    }
                    if node.type == 2 {
                        return QipaoL10n.s("副歌高潮")
                    }
                    return QipaoL10n.s("精彩段落 \(idx + 1)")
                }()
                parsed.append(QipaoVideoChapter(title: label, startSeconds: startSec, durationSeconds: durSec))
            }
        }

        parsed.sort { $0.startSeconds < $1.startSeconds }
        if !parsed.isEmpty {
            if parsed[0].startSeconds > 15 {
                parsed.insert(QipaoVideoChapter(title: QipaoL10n.s("开篇"), startSeconds: 0), at: 0)
            }
            return parsed
        }

        // 3. For long 12–120 minute compilations without text timestamps, provide proportional quick-jump chapters
        guard isVideoEntity, totalSecs >= 720 else { return [] }
        let stepSeconds: TimeInterval = totalSecs >= 2700 ? 600 : 300 // 10-min or 5-min chapters
        var chapters: [QipaoVideoChapter] = []
        var cursor: TimeInterval = 0
        var part = 1
        while cursor < totalSecs - 60 && chapters.count < 14 {
            let title = part == 1 ? QipaoL10n.s("开篇 · 第 1 段") : QipaoL10n.s("第 \(part) 段")
            chapters.append(QipaoVideoChapter(title: title, startSeconds: cursor, durationSeconds: stepSeconds))
            cursor += stepSeconds
            part += 1
        }
        return chapters
    }

    static func parseTimestampChapters(from text: String, maxDuration: TimeInterval = 0) -> [QipaoVideoChapter] {
        guard !text.isEmpty else { return [] }
        let pattern = #"(?:^|\s|[\[\(【])(\d{1,2}:\d{2}(?::\d{2})?)[\]\)】\s\-—·:：]+([^\n\r#\[\]]{2,42})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var out: [QipaoVideoChapter] = []
        var seenStarts = Set<Int>()
        for m in matches where m.numberOfRanges >= 3 {
            let timeToken = ns.substring(with: m.range(at: 1))
            let rawTitle = ns.substring(with: m.range(at: 2))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-—·.|/")))
            guard !rawTitle.isEmpty else { continue }
            let parts = timeToken.split(separator: ":").compactMap { Int($0) }
            let secs: Int
            if parts.count == 3 {
                secs = parts[0] * 3600 + parts[1] * 60 + parts[2]
            } else if parts.count == 2 {
                secs = parts[0] * 60 + parts[1]
            } else {
                continue
            }
            if maxDuration > 0 && Double(secs) >= maxDuration { continue }
            guard seenStarts.insert(secs).inserted else { continue }
            out.append(QipaoVideoChapter(title: rawTitle, startSeconds: TimeInterval(secs)))
        }
        return out.sorted { $0.startSeconds < $1.startSeconds }
    }
}

// MARK: - #2 Qishui Cloud AI Song Creation Studio (`STNetProto.AICreation*`)

public struct QipaoAICreationTagItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }

    public var localizedText: String {
        QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(text) : QipaoL10n.s(text)
    }
}

public struct QipaoAICreationTagGroup: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var tagItems: [QipaoAICreationTagItem]

    enum CodingKeys: String, CodingKey {
        case id
        case text
        case tagItems = "tag_items"
    }

    public init(id: String, text: String, tagItems: [QipaoAICreationTagItem]) {
        self.id = id
        self.text = text
        self.tagItems = tagItems
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        self.text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        self.tagItems = (try? c.decodeIfPresent([QipaoAICreationTagItem].self, forKey: .tagItems)) ?? []
    }

    public var localizedTitle: String {
        QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(text) : QipaoL10n.s(text)
    }
}

public struct QipaoAICreationConfig: Decodable, Equatable, Sendable {
    public var promptPlaceholder: String
    public var lyricPlaceholder: String
    public var promptMaxLen: Int
    public var lyricMaxLen: Int
    public var tags: [QipaoAICreationTagGroup]
    public var museSongWebURL: String?

    enum CodingKeys: String, CodingKey {
        case prompt
        case lyric
        case promptMaxLen = "prompt_max_len"
        case lyricMaxLen = "lyric_max_len"
        case tags
        case museSongWebURL = "muse_song_web_url"
    }

    public init(
        promptPlaceholder: String = "描述曲风、演唱风格、主题或情绪，例如：雨夜微醺的都市 R&B，温柔男声",
        lyricPlaceholder: String = "输入自定义歌词，或点击「AI 润色写词」自动生成完整主歌与副歌",
        promptMaxLen: Int = 450,
        lyricMaxLen: Int = 2000,
        tags: [QipaoAICreationTagGroup] = Self.fallbackTags,
        museSongWebURL: String? = nil
    ) {
        self.promptPlaceholder = promptPlaceholder
        self.lyricPlaceholder = lyricPlaceholder
        self.promptMaxLen = promptMaxLen
        self.lyricMaxLen = lyricMaxLen
        self.tags = tags
        self.museSongWebURL = museSongWebURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.promptPlaceholder = (try? c.decodeIfPresent(String.self, forKey: .prompt)) ?? "描述想要的曲风、人声、氛围与故事主题"
        self.lyricPlaceholder = (try? c.decodeIfPresent(String.self, forKey: .lyric)) ?? "输入自定义歌词，或让 AI 帮你生成完整歌词"
        self.promptMaxLen = QipaoFlexibleDecode.int(from: c, forKey: .promptMaxLen) ?? 450
        self.lyricMaxLen = QipaoFlexibleDecode.int(from: c, forKey: .lyricMaxLen) ?? 2000
        let decodedTags = (try? c.decodeIfPresent([QipaoAICreationTagGroup].self, forKey: .tags)) ?? []
        self.tags = decodedTags.isEmpty ? Self.fallbackTags : decodedTags
        self.museSongWebURL = try? c.decodeIfPresent(String.self, forKey: .museSongWebURL)
    }

    public static let fallbackTags: [QipaoAICreationTagGroup] = [
        QipaoAICreationTagGroup(id: "genre", text: "曲风", tagItems: [
            QipaoAICreationTagItem(id: "liuxing", text: "流行"),
            QipaoAICreationTagItem(id: "R_B", text: "R&B"),
            QipaoAICreationTagItem(id: "minyao", text: "民谣"),
            QipaoAICreationTagItem(id: "dianziyue", text: "电子乐"),
            QipaoAICreationTagItem(id: "xiha", text: "嘻哈"),
            QipaoAICreationTagItem(id: "yaogun", text: "摇滚"),
            QipaoAICreationTagItem(id: "guofeng", text: "国风"),
            QipaoAICreationTagItem(id: "dj", text: "DJ")
        ]),
        QipaoAICreationTagGroup(id: "gender", text: "人声", tagItems: [
            QipaoAICreationTagItem(id: "male", text: "男声"),
            QipaoAICreationTagItem(id: "female", text: "女声")
        ])
    ]
}

public struct QipaoAICreationConfigResponse: Decodable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var creationConfig: QipaoAICreationConfig?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case creationConfig = "creation_config"
    }
}

/// Cloud AI Song Creation entry (`POST /luna/ai/creation/list`, `/progress`, `/gen`).
public struct QipaoAICreationItem: Decodable, Equatable, Hashable, Identifiable, Sendable {
    public struct CoverSet: Decodable, Equatable, Hashable, Sendable {
        public var thumbURL: String?
        public var mediumURL: String?
        public var largeURL: String?

        enum CodingKeys: String, CodingKey {
            case thumbURL = "thumb_url"
            case mediumURL = "medium_url"
            case largeURL = "large_url"
        }

        public var bestURLString: String? {
            largeURL ?? mediumURL ?? thumbURL
        }
    }

    public struct LyricBlock: Decodable, Equatable, Hashable, Sendable {
        public var content: String?
        public var type: String?
    }

    public struct AudioCreation: Decodable, Equatable, Hashable, Sendable {
        public var title: String?
        public var prompt: String?
        public var previewURL: String?
        public var trackID: String?
        public var vid: String?
        public var duration: Double?
        public var nickname: String?
        public var coverURL: CoverSet?
        public var lyric: LyricBlock?
        public var playerInfos: [QipaoTrackPlayerPayload]?

        enum CodingKeys: String, CodingKey {
            case title
            case prompt
            case previewURL = "preview_url"
            case trackID = "track_id"
            case vid
            case duration
            case nickname
            case coverURL = "cover_url"
            case lyric
            case playerInfos = "player_infos"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try? c.decodeIfPresent(String.self, forKey: .title)
            self.prompt = try? c.decodeIfPresent(String.self, forKey: .prompt)
            self.previewURL = try? c.decodeIfPresent(String.self, forKey: .previewURL)
            self.trackID = QipaoFlexibleDecode.string(from: c, forKey: .trackID)
            self.vid = try? c.decodeIfPresent(String.self, forKey: .vid)
            if let dbl = try? c.decodeIfPresent(Double.self, forKey: .duration) {
                self.duration = dbl
            } else if let intDur = QipaoFlexibleDecode.int(from: c, forKey: .duration) {
                self.duration = Double(intDur)
            }
            self.nickname = try? c.decodeIfPresent(String.self, forKey: .nickname)
            self.coverURL = try? c.decodeIfPresent(CoverSet.self, forKey: .coverURL)
            if let block = try? c.decodeIfPresent(LyricBlock.self, forKey: .lyric) {
                self.lyric = block
            } else if let plain = try? c.decodeIfPresent(String.self, forKey: .lyric) {
                self.lyric = LyricBlock(content: plain, type: "text")
            }
            self.playerInfos = try? c.decodeIfPresent([QipaoTrackPlayerPayload].self, forKey: .playerInfos)
        }
    }

    public var id: String { creationID }
    public var creationID: String
    /// `0` = initial, `1` = generating, `2` = generateSuccess, `3` = generateFailed, `4` = publishing, `5` = publishSuccess
    public var status: Int
    public var statusDesc: String?
    public var displayTitle: String?
    public var rollingTexts: [String]
    public var createTimestamp: Int64?
    public var audioCreation: AudioCreation?

    enum CodingKeys: String, CodingKey {
        case creationID = "creation_id"
        case status
        case statusDesc = "status_desc"
        case displayTitle = "display_title"
        case rollingText = "rolling_text"
        case createTimestamp = "create_timestamp"
        case createTime = "create_time"
        case audioCreation = "audio_creation"
    }

    public init(
        creationID: String,
        status: Int = 2,
        statusDesc: String? = nil,
        displayTitle: String? = nil,
        rollingTexts: [String] = [],
        createTimestamp: Int64? = nil,
        audioCreation: AudioCreation? = nil
    ) {
        self.creationID = creationID
        self.status = status
        self.statusDesc = statusDesc
        self.displayTitle = displayTitle
        self.rollingTexts = rollingTexts
        self.createTimestamp = createTimestamp
        self.audioCreation = audioCreation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.creationID = QipaoFlexibleDecode.string(from: c, forKey: .creationID) ?? ""
        self.status = QipaoFlexibleDecode.int(from: c, forKey: .status) ?? 0
        self.statusDesc = try? c.decodeIfPresent(String.self, forKey: .statusDesc)
        self.displayTitle = try? c.decodeIfPresent(String.self, forKey: .displayTitle)
        self.rollingTexts = (try? c.decodeIfPresent([String].self, forKey: .rollingText)) ?? []
        self.createTimestamp = QipaoFlexibleDecode.int64(from: c, forKey: .createTimestamp)
            ?? QipaoFlexibleDecode.int64(from: c, forKey: .createTime)
        self.audioCreation = try? c.decodeIfPresent(AudioCreation.self, forKey: .audioCreation)
    }

    public var isGenerating: Bool {
        status == 0 || status == 1 || status == 10
    }

    public var isPlayableReady: Bool {
        if let p = audioCreation?.previewURL, !p.isEmpty { return true }
        if let infos = audioCreation?.playerInfos, !infos.isEmpty { return true }
        if let tid = audioCreation?.trackID, !tid.isEmpty { return true }
        return status == 2 || status == 4 || status == 5
    }

    public var resolvedTitle: String {
        let candidates = [audioCreation?.title, displayTitle, audioCreation?.prompt]
        for cand in candidates {
            if let trimmed = cand?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return QipaoL10n.s("AI 创作单曲")
    }

    public var resolvedPrompt: String? {
        guard let p = audioCreation?.prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else {
            return nil
        }
        return p
    }

    public var resolvedLyricText: String? {
        guard let l = audioCreation?.lyric?.content?.trimmingCharacters(in: .whitespacesAndNewlines), !l.isEmpty else {
            return nil
        }
        return l
    }

    public var resolvedCoverURL: URL? {
        guard let raw = audioCreation?.coverURL?.bestURLString, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    public var resolvedDurationMs: Int? {
        if let raw = audioCreation?.duration, raw > 0 {
            return raw > 1_500 ? Int(raw.rounded()) : Int((raw * 1000).rounded())
        }
        if let rawModel = audioCreation?.playerInfos?.first?.videoModelString,
           let modelData = rawModel.data(using: .utf8),
           let dict = (try? JSONSerialization.jsonObject(with: modelData)) as? [String: Any],
           let dur = (dict["video_duration"] as? Double) ?? (dict["video_duration"] as? Int).map(Double.init),
           dur > 0 {
            return Int((dur * 1000).rounded())
        }
        return nil
    }

    /// Converts this cloud AI creation into a native `QipaoTrack` playable anywhere in `Player`.
    public func asPlayableTrack(fallbackAuthor: String = "汽水 AI 创作") -> QipaoTrack {
        let trackIdentifier = (audioCreation?.trackID?.isEmpty == false)
            ? audioCreation!.trackID!
            : "aicreate_\(creationID)"
        let author = (audioCreation?.nickname?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? fallbackAuthor
        let coverInfo = audioCreation?.coverURL?.bestURLString.map { QipaoURLInfo(urls: [$0]) }
        return QipaoTrack(
            id: trackIdentifier,
            name: resolvedTitle,
            subName: resolvedPrompt,
            mediaType: "track",
            durationMs: resolvedDurationMs,
            album: QipaoAlbum(
                id: "ai_studio",
                name: QipaoL10n.s("汽水 AI 创作工坊"),
                urlCover: coverInfo
            ),
            artists: [QipaoArtist(id: "ai_creator", name: author)],
            vid: audioCreation?.vid,
            directCoverURL: coverInfo,
            labelInfo: QipaoTrackLabelInfo(isOriginal: true, isAISong: true)
        )
    }
}

public struct QipaoAICreationSpecDetail: Codable, Equatable, Sendable {
    public var creationID: String?
    public var prompt: String?
    public var lyric: String?
    public var title: String?
    public var tags: [QipaoAICreationTagGroup]?

    enum CodingKeys: String, CodingKey {
        case creationID = "creation_id"
        case prompt
        case lyric
        case title
        case tags
    }
}

// MARK: - #3 Hashtag Topic Community (`#话题`) & Saved Videos (`视频收藏`)

public struct QipaoHashtagInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var description: String?
    public var prompt: String?
    public var viewCount: Int?
    public var actCount: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case text
        case description
        case prompt
        case viewCount = "view_count"
        case actCount = "act_count"
    }

    public init(
        id: String,
        text: String,
        description: String? = nil,
        prompt: String? = nil,
        viewCount: Int? = nil,
        actCount: Int? = nil
    ) {
        self.id = id
        self.text = text
        self.description = description
        self.prompt = prompt
        self.viewCount = viewCount
        self.actCount = actCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.text = ((try? c.decodeIfPresent(String.self, forKey: .text)) ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
        self.description = try? c.decodeIfPresent(String.self, forKey: .description)
        self.prompt = try? c.decodeIfPresent(String.self, forKey: .prompt)
        self.viewCount = QipaoFlexibleDecode.int(from: c, forKey: .viewCount)
        self.actCount = QipaoFlexibleDecode.int(from: c, forKey: .actCount)
    }
}

public struct QipaoHashtagRecommendResponse: Decodable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var recommendHashtags: [QipaoHashtagInfo]

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case recommendHashtags = "recommend_hashtags"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.recommendHashtags = ((try? c.decodeIfPresent([QipaoHashtagInfo].self, forKey: .recommendHashtags)) ?? [])
            .filter { !$0.id.isEmpty && !$0.text.isEmpty }
    }
}

public struct QipaoHashtagPost: Decodable, Equatable, Identifiable, Sendable {
    public var id: String
    public var track: QipaoTrack?
    public var comment: QipaoComment?
    public var content: String?

    enum CodingKeys: String, CodingKey {
        case commentID = "comment_id"
        case track
        case comment
        case content
        case itemEntity = "item_entity"
    }

    private struct ItemEntity: Codable {
        struct CommentInfo: Codable {
            var commentID: String?
            var track: QipaoTrack?
            var comment: QipaoComment?
            enum CodingKeys: String, CodingKey {
                case commentID = "comment_id"
                case track
                case comment
            }
        }
        struct UserRecInfo: Codable {
            var track: QipaoTrack?
            var content: String?
        }
        var commentInfo: CommentInfo?
        var userRecommendInfo: UserRecInfo?
        enum CodingKeys: String, CodingKey {
            case commentInfo = "comment_info"
            case userRecommendInfo = "user_recommend_info"
        }
    }

    public init(id: String, track: QipaoTrack?, comment: QipaoComment? = nil, content: String? = nil) {
        self.id = id
        self.track = track
        self.comment = comment
        self.content = content
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let nested = try? c.decodeIfPresent(ItemEntity.self, forKey: .itemEntity)
        let resolvedTrack: QipaoTrack? = {
            if let direct = try? c.decodeIfPresent(QipaoTrack.self, forKey: .track) { return direct }
            if let fromComment = nested?.commentInfo?.track { return fromComment }
            return nested?.userRecommendInfo?.track
        }()
        let resolvedComment: QipaoComment? = {
            if let direct = try? c.decodeIfPresent(QipaoComment.self, forKey: .comment) { return direct }
            return nested?.commentInfo?.comment
        }()
        let cid: String = {
            if let direct = QipaoFlexibleDecode.string(from: c, forKey: .commentID) { return direct }
            if let nestedID = nested?.commentInfo?.commentID { return nestedID }
            if let commentID = resolvedComment?.id { return commentID }
            if let trackID = resolvedTrack?.id { return trackID }
            return UUID().uuidString
        }()
        self.id = cid
        self.track = resolvedTrack
        self.comment = resolvedComment
        if let directContent = try? c.decodeIfPresent(String.self, forKey: .content) {
            self.content = directContent
        } else if let commentContent = resolvedComment?.content {
            self.content = commentContent
        } else {
            self.content = nested?.userRecommendInfo?.content
        }
    }
}

public struct QipaoHashtagDetailResponse: Decodable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var hashtagInfo: QipaoHashtagInfo?
    public var posts: [QipaoHashtagPost]
    public var nextCursor: String
    public var hasMore: Bool
    public var coverURL: URL?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case hashtagInfo = "hashtag_info"
        case hashtagComments = "hashtag_comments"
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
        case urlCover = "url_cover"
    }

    public init(
        hashtagInfo: QipaoHashtagInfo?,
        posts: [QipaoHashtagPost],
        nextCursor: String = "",
        hasMore: Bool = false,
        coverURL: URL? = nil
    ) {
        self.statusInfo = nil
        self.hashtagInfo = hashtagInfo
        self.posts = posts
        self.nextCursor = nextCursor
        self.hasMore = hasMore
        self.coverURL = coverURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.hashtagInfo = try? c.decodeIfPresent(QipaoHashtagInfo.self, forKey: .hashtagInfo)
        self.posts = ((try? c.decodeIfPresent([QipaoHashtagPost].self, forKey: .hashtagComments)) ?? [])
            .filter { $0.track != nil }
        self.nextCursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor) ?? ""
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore) ?? false
        self.coverURL = (try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .urlCover))?.resolvedURL(sidePixels: 480)
    }

    public var tracks: [QipaoTrack] {
        var seen = Set<String>()
        var out: [QipaoTrack] = []
        for p in posts {
            if let t = p.track, !t.id.isEmpty, seen.insert(t.id).inserted {
                out.append(t)
            }
        }
        return out
    }
}

public struct QipaoMyVideoListResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var videos: [QipaoMediaEnvelope]?
    public var cursor: String?
    public var hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case videos
        case cursor
        case hasMore = "has_more"
    }

    public var tracks: [QipaoTrack] {
        (videos ?? []).compactMap(\.resolvedTrack)
    }
}

// MARK: - #5 Official Cloud `好友一起听` (`mate/room`) & Free VIP / Privilege Center

public struct QipaoListenTogetherRoom: Codable, Equatable, Sendable {
    public var roomID: String
    public var convID: String?
    public var creatorUID: String?
    public var createdAtMs: Int64?
    public var status: Int
    public var members: [QipaoUserProfile]
    public var shareTitle: String?
    public var shareDesc: String?
    public var shareLink: String?

    public init(
        roomID: String,
        convID: String? = nil,
        creatorUID: String? = nil,
        createdAtMs: Int64? = nil,
        status: Int = 1,
        members: [QipaoUserProfile] = [],
        shareTitle: String? = nil,
        shareDesc: String? = nil,
        shareLink: String? = nil
    ) {
        self.roomID = roomID
        self.convID = convID
        self.creatorUID = creatorUID
        self.createdAtMs = createdAtMs
        self.status = status
        self.members = members
        self.shareTitle = shareTitle
        self.shareDesc = shareDesc
        self.shareLink = shareLink
    }
}

public struct QipaoFreeVIPStatus: Codable, Equatable, Sendable {
    public var isVIP: Bool
    public var vipStage: String
    public var expireTimestamp: Int64?
    public var autoRenew: Bool
    public var remainingDownloadQuota: Int
    public var totalDownloadQuota: Int
    public var redeemStatus: Int
    public var redeemSuccText: String
    public var redeemFailText: String
    public var totalRedeemDays: Int

    public init(
        isVIP: Bool = false,
        vipStage: String = "",
        expireTimestamp: Int64? = nil,
        autoRenew: Bool = false,
        remainingDownloadQuota: Int = 0,
        totalDownloadQuota: Int = 0,
        redeemStatus: Int = 0,
        redeemSuccText: String = "",
        redeemFailText: String = "",
        totalRedeemDays: Int = 0
    ) {
        self.isVIP = isVIP
        self.vipStage = vipStage
        self.expireTimestamp = expireTimestamp
        self.autoRenew = autoRenew
        self.remainingDownloadQuota = remainingDownloadQuota
        self.totalDownloadQuota = totalDownloadQuota
        self.redeemStatus = redeemStatus
        self.redeemSuccText = redeemSuccText
        self.redeemFailText = redeemFailText
        self.totalRedeemDays = totalRedeemDays
    }

    public var formattedExpiryDate: String? {
        guard let ts = expireTimestamp, ts > 1_000_000_000 else { return nil }
        let secs = ts > 10_000_000_000 ? TimeInterval(ts) / 1000.0 : TimeInterval(ts)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: secs))
    }
}

public struct QipaoVIPPrivilegeItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let desc: String

    public init(key: String, name: String, desc: String) {
        self.key = key
        self.name = name
        self.desc = desc
    }
}

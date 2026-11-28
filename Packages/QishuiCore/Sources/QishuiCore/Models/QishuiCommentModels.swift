import Foundation
import Support

/// Inline `@mention` or native `[比心]` emoji span inside a Qishui comment (`text_extra[]`).
public struct QishuiCommentTextExtra: Codable, Equatable, Hashable, Sendable {
    public var start: Int?
    public var end: Int?
    public var type: Int?
    public var emojiName: String?
    public var userID: String?
    public var artistID: String?

    enum CodingKeys: String, CodingKey {
        case start
        case end
        case type
        case emojiName = "emoji_name"
        case userID = "user_id"
        case artistID = "artist_id"
    }

    public init(
        start: Int? = nil,
        end: Int? = nil,
        type: Int? = nil,
        emojiName: String? = nil,
        userID: String? = nil,
        artistID: String? = nil
    ) {
        self.start = start
        self.end = end
        self.type = type
        self.emojiName = emojiName
        self.userID = userID
        self.artistID = artistID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.start = QishuiFlexibleDecode.int(from: c, forKey: .start)
        self.end = QishuiFlexibleDecode.int(from: c, forKey: .end)
        self.type = QishuiFlexibleDecode.int(from: c, forKey: .type)
        self.emojiName = try? c.decodeIfPresent(String.self, forKey: .emojiName)
        self.userID = QishuiFlexibleDecode.string(from: c, forKey: .userID)
        self.artistID = QishuiFlexibleDecode.string(from: c, forKey: .artistID)
    }
}

/// Attached image inside a Qishui comment (`image_list[]` when `image_strategy == 2`).
public struct QishuiCommentImage: Codable, Equatable, Hashable, Sendable {
    public var thumbURL: QishuiURLInfo?
    public var mediumURL: QishuiURLInfo?
    public var originURL: QishuiURLInfo?
    public var localFileURL: URL?

    enum CodingKeys: String, CodingKey {
        case thumbURL = "thumb_url"
        case mediumURL = "medium_url"
        case originURL = "origin_url"
    }

    public init(
        thumbURL: QishuiURLInfo? = nil,
        mediumURL: QishuiURLInfo? = nil,
        originURL: QishuiURLInfo? = nil,
        localFileURL: URL? = nil
    ) {
        self.thumbURL = thumbURL
        self.mediumURL = mediumURL
        self.originURL = originURL
        self.localFileURL = localFileURL
    }

    public var previewURL: URL? {
        localFileURL
            ?? mediumURL?.resolvedURL(sidePixels: 480)
            ?? thumbURL?.resolvedURL(sidePixels: 320)
            ?? originURL?.resolvedURL(sidePixels: 720)
    }

    public var fullSizeURL: URL? {
        localFileURL
            ?? originURL?.resolvedURL(sidePixels: 1200)
            ?? previewURL
    }
}

/// Author artist identity attached to verified musician comments (`user_artist_info`).
public struct QishuiCommentUserArtistInfo: Codable, Equatable, Hashable, Sendable {
    public var userArtistType: Int?
    public var artistBrief: QishuiArtist?

    enum CodingKeys: String, CodingKey {
        case userArtistType = "user_artist_type"
        case artistBrief = "artist_brief"
    }

    public init(userArtistType: Int? = nil, artistBrief: QishuiArtist? = nil) {
        self.userArtistType = userArtistType
        self.artistBrief = artistBrief
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.userArtistType = QishuiFlexibleDecode.int(from: c, forKey: .userArtistType)
        self.artistBrief = try? c.decodeIfPresent(QishuiArtist.self, forKey: .artistBrief)
    }
}

/// Indirect value wrapper allowing `QishuiComment.replyTo` to reference a parent `QishuiComment`.
public final class QishuiCommentBox: Codable, Equatable, Sendable {
    public let value: QishuiComment

    public init(_ value: QishuiComment) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        self.value = try QishuiComment(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try value.encode(to: encoder)
    }

    public static func == (lhs: QishuiCommentBox, rhs: QishuiCommentBox) -> Bool {
        lhs.value == rhs.value
    }
}

/// Track/playlist comment or level-2 reply returned by `GET /luna/pc/comments` and `GET /luna/pc/comments/{comment_id}/replies`.
public struct QishuiComment: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var content: String
    public var countDigged: Int
    public var countReply: Int
    public var isDigged: Bool
    public var timeCreated: Int64?
    public var ipLabel: String?
    public var canDelete: Bool
    public var user: QishuiUserProfile?
    public var userArtistInfo: QishuiCommentUserArtistInfo?
    public var textExtra: [QishuiCommentTextExtra]?
    public var imageList: [QishuiCommentImage]?
    public var replyComments: [QishuiComment]?
    public var replyToBox: QishuiCommentBox?

    public var replyTo: QishuiComment? {
        get { replyToBox?.value }
        set { replyToBox = newValue.map(QishuiCommentBox.init) }
    }

    /// Resolves author display name matching Qishui's `CommentBlock` (`artist_brief?.name ?? user?.nickname`).
    public var authorName: String {
        if let artistName = userArtistInfo?.artistBrief?.name, !artistName.isEmpty {
            return artistName
        }
        if let nick = user?.nickname, !nick.isEmpty {
            return nick
        }
        return QishuiL10n.s("汽水听众")
    }

    /// Resolves author avatar URL matching Qishui's `CommentBlock` (`artist_brief?.url_avatar ?? user?.thumb_avatar_url`).
    public var authorAvatarURL: URL? {
        userArtistInfo?.artistBrief?.avatarURL
            ?? user?.bestAvatarURL
    }

    /// Resolves author VIP / SVIP badge tier (`vip_stage == "svip"` vs `"vip"` / `"free_vip"`).
    public var authorVIPTier: QishuiVIPTier {
        user?.vipTier ?? .none
    }

    enum CodingKeys: String, CodingKey {
        case id
        case content
        case countDigged = "count_digged"
        case countReply = "count_reply"
        case isDigged = "user_digged"
        case timeCreated = "time_created"
        case ipLabel = "ip_label"
        case canDelete = "can_delete"
        case user
        case userArtistInfo = "user_artist_info"
        case textExtra = "text_extra"
        case imageList = "image_list"
        case replyComments = "reply_comments"
        case replyToBox = "reply_to"
    }

    public init(
        id: String,
        content: String,
        countDigged: Int = 0,
        countReply: Int = 0,
        isDigged: Bool = false,
        timeCreated: Int64? = nil,
        ipLabel: String? = nil,
        canDelete: Bool = false,
        user: QishuiUserProfile? = nil,
        userArtistInfo: QishuiCommentUserArtistInfo? = nil,
        textExtra: [QishuiCommentTextExtra]? = nil,
        imageList: [QishuiCommentImage]? = nil,
        replyComments: [QishuiComment]? = nil,
        replyTo: QishuiComment? = nil
    ) {
        self.id = id
        self.content = content
        self.countDigged = countDigged
        self.countReply = countReply
        self.isDigged = isDigged
        self.timeCreated = timeCreated
        self.ipLabel = ipLabel
        self.canDelete = canDelete
        self.user = user
        self.userArtistInfo = userArtistInfo
        self.textExtra = textExtra
        self.imageList = imageList
        self.replyComments = replyComments
        self.replyToBox = replyTo.map(QishuiCommentBox.init)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? UUID().uuidString
        self.content = (try? c.decode(String.self, forKey: .content)) ?? ""
        self.countDigged = QishuiFlexibleDecode.int(from: c, forKey: .countDigged) ?? 0
        self.countReply = QishuiFlexibleDecode.int(from: c, forKey: .countReply) ?? 0
        self.isDigged = QishuiFlexibleDecode.bool(from: c, forKey: .isDigged) ?? false
        self.timeCreated = QishuiFlexibleDecode.int64(from: c, forKey: .timeCreated)
        self.ipLabel = try? c.decodeIfPresent(String.self, forKey: .ipLabel)
        self.canDelete = QishuiFlexibleDecode.bool(from: c, forKey: .canDelete) ?? false
        self.user = try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .user)
        self.userArtistInfo = try? c.decodeIfPresent(QishuiCommentUserArtistInfo.self, forKey: .userArtistInfo)
        self.textExtra = try? c.decodeIfPresent([QishuiCommentTextExtra].self, forKey: .textExtra)
        self.imageList = try? c.decodeIfPresent([QishuiCommentImage].self, forKey: .imageList)
        self.replyComments = try? c.decodeIfPresent([QishuiComment].self, forKey: .replyComments)
        self.replyToBox = try? c.decodeIfPresent(QishuiCommentBox.self, forKey: .replyToBox)
    }
}

public struct QishuiCommentsResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var comments: [QishuiComment]?
    public var count: Int?
    public var cursor: String?
    public var hasMore: Bool?
    public var prompts: [String]?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case comments
        case count
        case cursor
        case hasMore = "has_more"
        case prompts
    }

    public init(
        statusInfo: QishuiStatusInfo? = nil,
        comments: [QishuiComment]? = nil,
        count: Int? = nil,
        cursor: String? = nil,
        hasMore: Bool? = nil,
        prompts: [String]? = nil
    ) {
        self.statusInfo = statusInfo
        self.comments = comments
        self.count = count
        self.cursor = cursor
        self.hasMore = hasMore
        self.prompts = prompts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.comments = try? c.decodeIfPresent([QishuiComment].self, forKey: .comments)
        self.count = QishuiFlexibleDecode.int(from: c, forKey: .count)
        self.cursor = QishuiFlexibleDecode.string(from: c, forKey: .cursor)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.prompts = try? c.decodeIfPresent([String].self, forKey: .prompts)
    }
}

public struct QishuiRepliesResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var replyInfos: [QishuiComment]?
    public var count: Int?
    public var cursor: String?
    public var hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case replyInfos = "reply_infos"
        case count
        case cursor
        case hasMore = "has_more"
    }

    public init(
        statusInfo: QishuiStatusInfo? = nil,
        replyInfos: [QishuiComment]? = nil,
        count: Int? = nil,
        cursor: String? = nil,
        hasMore: Bool? = nil
    ) {
        self.statusInfo = statusInfo
        self.replyInfos = replyInfos
        self.count = count
        self.cursor = cursor
        self.hasMore = hasMore
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.replyInfos = try? c.decodeIfPresent([QishuiComment].self, forKey: .replyInfos)
        self.count = QishuiFlexibleDecode.int(from: c, forKey: .count)
        self.cursor = QishuiFlexibleDecode.string(from: c, forKey: .cursor)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
    }
}

public struct QishuiCreateCommentResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var createdCommentID: String?
    public var comment: QishuiComment?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case createdCommentID = "created_comment"
        case comment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.createdCommentID = QishuiFlexibleDecode.string(from: c, forKey: .createdCommentID)
        self.comment = try? c.decodeIfPresent(QishuiComment.self, forKey: .comment)
    }
}

/// Tolerant scalar decoder for ByteDance GoAPI proto3 JSON where `int64` / `uint64` / `cursor`
/// fields may arrive as either JSON strings or numbers.
enum QishuiFlexibleDecode {
    static func string<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> String? {
        if let str = try? container.decodeIfPresent(String.self, forKey: key) {
            return str
        }
        if let i64 = try? container.decodeIfPresent(Int64.self, forKey: key) {
            return String(i64)
        }
        if let dbl = try? container.decodeIfPresent(Double.self, forKey: key) {
            return String(Int64(dbl))
        }
        return nil
    }

    static func int<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> Int? {
        if let val = try? container.decodeIfPresent(Int.self, forKey: key) {
            return val
        }
        if let i64 = try? container.decodeIfPresent(Int64.self, forKey: key) {
            return Int(clamping: i64)
        }
        if let str = try? container.decodeIfPresent(String.self, forKey: key),
           let parsed = Int(str.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return parsed
        }
        return nil
    }

    static func int64<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> Int64? {
        if let val = try? container.decodeIfPresent(Int64.self, forKey: key) {
            return val
        }
        if let str = try? container.decodeIfPresent(String.self, forKey: key),
           let parsed = Int64(str.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return parsed
        }
        if let dbl = try? container.decodeIfPresent(Double.self, forKey: key) {
            return Int64(dbl)
        }
        return nil
    }

    static func bool<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> Bool? {
        if let val = try? container.decodeIfPresent(Bool.self, forKey: key) {
            return val
        }
        if let num = try? container.decodeIfPresent(Int.self, forKey: key) {
            return num != 0
        }
        if let str = try? container.decodeIfPresent(String.self, forKey: key) {
            switch str.lowercased() {
            case "true", "1": return true
            case "false", "0": return false
            default: return nil
            }
        }
        return nil
    }
}

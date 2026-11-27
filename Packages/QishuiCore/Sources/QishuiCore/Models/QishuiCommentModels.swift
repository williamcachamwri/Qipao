import Foundation

/// Track/playlist comment returned by `GET /luna/pc/comments` (`group_type=0` for track).
public struct QishuiComment: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var content: String
    public var countDigged: Int
    public var countReply: Int
    public var isDigged: Bool
    public var timeCreated: Int64?
    public var ipLabel: String?
    public var user: QishuiUserProfile?
    public var replyComments: [QishuiComment]?

    enum CodingKeys: String, CodingKey {
        case id
        case content
        case countDigged = "count_digged"
        case countReply = "count_reply"
        case isDigged = "user_digged"
        case timeCreated = "time_created"
        case ipLabel = "ip_label"
        case user
        case replyComments = "reply_comments"
    }

    public init(
        id: String,
        content: String,
        countDigged: Int = 0,
        countReply: Int = 0,
        isDigged: Bool = false,
        timeCreated: Int64? = nil,
        ipLabel: String? = nil,
        user: QishuiUserProfile? = nil,
        replyComments: [QishuiComment]? = nil
    ) {
        self.id = id
        self.content = content
        self.countDigged = countDigged
        self.countReply = countReply
        self.isDigged = isDigged
        self.timeCreated = timeCreated
        self.ipLabel = ipLabel
        self.user = user
        self.replyComments = replyComments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        self.content = (try? c.decode(String.self, forKey: .content)) ?? ""
        self.countDigged = (try? c.decode(Int.self, forKey: .countDigged)) ?? 0
        self.countReply = (try? c.decode(Int.self, forKey: .countReply)) ?? 0
        if let boolDig = try? c.decode(Bool.self, forKey: .isDigged) {
            self.isDigged = boolDig
        } else if let intDig = try? c.decode(Int.self, forKey: .isDigged) {
            self.isDigged = intDig != 0
        } else {
            self.isDigged = false
        }
        self.timeCreated = try? c.decodeIfPresent(Int64.self, forKey: .timeCreated)
        self.ipLabel = try? c.decodeIfPresent(String.self, forKey: .ipLabel)
        self.user = try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .user)
        self.replyComments = try? c.decodeIfPresent([QishuiComment].self, forKey: .replyComments)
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
}

public struct QishuiRepliesResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var replyInfos: [QishuiComment]?
    public var cursor: String?
    public var hasMore: Bool?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case replyInfos = "reply_infos"
        case cursor
        case hasMore = "has_more"
    }
}

public struct QishuiCreateCommentResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var comment: QishuiComment?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case comment
    }
}

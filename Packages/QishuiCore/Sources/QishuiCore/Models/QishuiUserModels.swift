import Foundation

/// Authenticated Qishui user account (`my_info` / `user_info` / `owner`).
public struct QishuiUserProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var nickname: String
    public var douyinID: String?
    public var signature: String?
    public var largerAvatarURL: QishuiURLInfo?
    public var mediumAvatarURL: QishuiURLInfo?
    public var thumbAvatarURL: QishuiURLInfo?
    public var isVIP: Bool?
    public var vipStage: String?

    enum CodingKeys: String, CodingKey {
        case id
        case nickname
        case douyinID = "douyin_id"
        case signature
        case largerAvatarURL = "larger_avatar_url"
        case mediumAvatarURL = "medium_avatar_url"
        case thumbAvatarURL = "thumb_avatar_url"
        case isVIP = "is_vip"
        case vipStage = "vip_stage"
    }

    public init(
        id: String,
        nickname: String,
        douyinID: String? = nil,
        signature: String? = nil,
        largerAvatarURL: QishuiURLInfo? = nil,
        mediumAvatarURL: QishuiURLInfo? = nil,
        thumbAvatarURL: QishuiURLInfo? = nil,
        isVIP: Bool? = nil,
        vipStage: String? = nil
    ) {
        self.id = id
        self.nickname = nickname
        self.douyinID = douyinID
        self.signature = signature
        self.largerAvatarURL = largerAvatarURL
        self.mediumAvatarURL = mediumAvatarURL
        self.thumbAvatarURL = thumbAvatarURL
        self.isVIP = isVIP
        self.vipStage = vipStage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        self.douyinID = try? c.decodeIfPresent(String.self, forKey: .douyinID)
        self.signature = try? c.decodeIfPresent(String.self, forKey: .signature)
        self.largerAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .largerAvatarURL)
        self.mediumAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .mediumAvatarURL)
        self.thumbAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .thumbAvatarURL)
        self.isVIP = try? c.decodeIfPresent(Bool.self, forKey: .isVIP)
        self.vipStage = try? c.decodeIfPresent(String.self, forKey: .vipStage)
    }

    public var bestAvatarURL: URL? {
        largerAvatarURL?.resolvedURL(sidePixels: 320)
            ?? mediumAvatarURL?.resolvedURL(sidePixels: 320)
            ?? thumbAvatarURL?.resolvedURL(sidePixels: 160)
    }
}

public struct QishuiUserStats: Codable, Equatable, Sendable {
    public var countFollower: Int?
    public var countFollowing: Int?
    public var countCollectedTracks: Int?
    public var countCreatedPlaylists: Int?
    public var countCollectedPlaylists: Int?

    enum CodingKeys: String, CodingKey {
        case countFollower = "count_follower"
        case countFollowing = "count_following"
        case countCollectedTracks = "count_collected_tracks"
        case countCreatedPlaylists = "count_created_playlists"
        case countCollectedPlaylists = "count_collected_playlists"
    }
}

/// Response from `GET /luna/pc/me` (`GetMyInfo`).
public struct QishuiMyInfoResponse: Codable, Equatable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var myInfo: QishuiUserProfile?
    public var myStats: QishuiUserStats?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case myInfo = "my_info"
        case myStats = "my_stats"
    }
}

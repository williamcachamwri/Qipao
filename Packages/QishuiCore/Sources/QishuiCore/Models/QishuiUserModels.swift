import Foundation

/// Official Qishui Music membership tier (`vip_stage` / `membership_type`).
public enum QishuiVIPTier: String, Codable, Equatable, Hashable, Sendable {
    case none
    case vip
    case svip
}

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
    public var artistBrief: QishuiArtist?
    public var gender: String?
    public var age: Int?
    public var displayLocations: [String]?
    public var school: String?
    public var lunaRegisterTime: Int64?
    public var isFollowing: Bool?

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
        case artistBrief = "artist_brief"
        case gender
        case age
        case displayLocations = "display_locations"
        case school
        case lunaRegisterTime = "luna_register_time"
        case isFollowing = "is_following"
        case followStatus = "follow_status"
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
        vipStage: String? = nil,
        artistBrief: QishuiArtist? = nil,
        gender: String? = nil,
        age: Int? = nil,
        displayLocations: [String]? = nil,
        school: String? = nil,
        lunaRegisterTime: Int64? = nil,
        isFollowing: Bool? = nil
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
        self.artistBrief = artistBrief
        self.gender = gender
        self.age = age
        self.displayLocations = displayLocations
        self.school = school
        self.lunaRegisterTime = lunaRegisterTime
        self.isFollowing = isFollowing
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = QishuiFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        self.douyinID = try? c.decodeIfPresent(String.self, forKey: .douyinID)
        self.signature = try? c.decodeIfPresent(String.self, forKey: .signature)
        self.largerAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .largerAvatarURL)
        self.mediumAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .mediumAvatarURL)
        self.thumbAvatarURL = try? c.decodeIfPresent(QishuiURLInfo.self, forKey: .thumbAvatarURL)
        self.isVIP = QishuiFlexibleDecode.bool(from: c, forKey: .isVIP)
        self.vipStage = try? c.decodeIfPresent(String.self, forKey: .vipStage)
        self.artistBrief = try? c.decodeIfPresent(QishuiArtist.self, forKey: .artistBrief)
        self.gender = try? c.decodeIfPresent(String.self, forKey: .gender)
        self.age = QishuiFlexibleDecode.int(from: c, forKey: .age)
        self.displayLocations = try? c.decodeIfPresent([String].self, forKey: .displayLocations)
        self.school = try? c.decodeIfPresent(String.self, forKey: .school)
        self.lunaRegisterTime = QishuiFlexibleDecode.int64(from: c, forKey: .lunaRegisterTime)
        if let explicit = QishuiFlexibleDecode.bool(from: c, forKey: .isFollowing) {
            self.isFollowing = explicit
        } else if let status = QishuiFlexibleDecode.int(from: c, forKey: .followStatus) {
            self.isFollowing = status > 0
        } else {
            self.isFollowing = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(nickname, forKey: .nickname)
        try c.encodeIfPresent(douyinID, forKey: .douyinID)
        try c.encodeIfPresent(signature, forKey: .signature)
        try c.encodeIfPresent(largerAvatarURL, forKey: .largerAvatarURL)
        try c.encodeIfPresent(mediumAvatarURL, forKey: .mediumAvatarURL)
        try c.encodeIfPresent(thumbAvatarURL, forKey: .thumbAvatarURL)
        try c.encodeIfPresent(isVIP, forKey: .isVIP)
        try c.encodeIfPresent(vipStage, forKey: .vipStage)
        try c.encodeIfPresent(artistBrief, forKey: .artistBrief)
        try c.encodeIfPresent(gender, forKey: .gender)
        try c.encodeIfPresent(age, forKey: .age)
        try c.encodeIfPresent(displayLocations, forKey: .displayLocations)
        try c.encodeIfPresent(school, forKey: .school)
        try c.encodeIfPresent(lunaRegisterTime, forKey: .lunaRegisterTime)
        try c.encodeIfPresent(isFollowing, forKey: .isFollowing)
    }

    public var displayName: String {
        if let artistName = artistBrief?.name, !artistName.isEmpty {
            return artistName
        }
        return nickname
    }

    public var bestAvatarURL: URL? {
        artistBrief?.avatarURL
            ?? largerAvatarURL?.resolvedURL(sidePixels: 320)
            ?? mediumAvatarURL?.resolvedURL(sidePixels: 320)
            ?? thumbAvatarURL?.resolvedURL(sidePixels: 160)
    }

    /// Matches Qishui's `CommentBlock` (`vip_stage === "svip" ? "svip" : vip_stage === "vip" || vip_stage === "free_vip" ? "vip" : null`).
    public var vipTier: QishuiVIPTier {
        if let stage = vipStage?.lowercased() {
            if stage.contains("svip") {
                return .svip
            }
            if stage == "vip" || stage == "free_vip" {
                return .vip
            }
        }
        if isVIP == true {
            return .vip
        }
        return .none
    }
}

public struct QishuiCommentsLikedDetail: Codable, Equatable, Sendable {
    public var count: Int?

    enum CodingKeys: String, CodingKey {
        case count
    }

    public init(count: Int? = nil) {
        self.count = count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.count = QishuiFlexibleDecode.int(from: c, forKey: .count)
    }
}

public struct QishuiUserStats: Codable, Equatable, Sendable {
    public var countFollower: Int?
    public var countFollowing: Int?
    public var countCollectedTracks: Int?
    public var countCreatedPlaylists: Int?
    public var countCollectedPlaylists: Int?
    public var allCommentsLikedDetail: QishuiCommentsLikedDetail?
    public var listenDurationSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case countFollower = "count_follower"
        case countFollowing = "count_following"
        case countCollectedTracks = "count_collected_tracks"
        case countCreatedPlaylists = "count_created_playlists"
        case countCollectedPlaylists = "count_collected_playlists"
        case allCommentsLikedDetail = "all_comments_liked_detail"
        case totalListenDuration = "total_listen_duration"
        case listenDuration = "listen_duration"
        case totalListenTime = "total_listen_time"
    }

    public init(
        countFollower: Int? = nil,
        countFollowing: Int? = nil,
        countCollectedTracks: Int? = nil,
        countCreatedPlaylists: Int? = nil,
        countCollectedPlaylists: Int? = nil,
        allCommentsLikedDetail: QishuiCommentsLikedDetail? = nil,
        listenDurationSeconds: Int? = nil
    ) {
        self.countFollower = countFollower
        self.countFollowing = countFollowing
        self.countCollectedTracks = countCollectedTracks
        self.countCreatedPlaylists = countCreatedPlaylists
        self.countCollectedPlaylists = countCollectedPlaylists
        self.allCommentsLikedDetail = allCommentsLikedDetail
        self.listenDurationSeconds = listenDurationSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.countFollower = QishuiFlexibleDecode.int(from: c, forKey: .countFollower)
        self.countFollowing = QishuiFlexibleDecode.int(from: c, forKey: .countFollowing)
        self.countCollectedTracks = QishuiFlexibleDecode.int(from: c, forKey: .countCollectedTracks)
        self.countCreatedPlaylists = QishuiFlexibleDecode.int(from: c, forKey: .countCreatedPlaylists)
        self.countCollectedPlaylists = QishuiFlexibleDecode.int(from: c, forKey: .countCollectedPlaylists)
        self.allCommentsLikedDetail = try? c.decodeIfPresent(QishuiCommentsLikedDetail.self, forKey: .allCommentsLikedDetail)
        self.listenDurationSeconds = QishuiFlexibleDecode.int(from: c, forKey: .totalListenDuration)
            ?? QishuiFlexibleDecode.int(from: c, forKey: .listenDuration)
            ?? QishuiFlexibleDecode.int(from: c, forKey: .totalListenTime)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(countFollower, forKey: .countFollower)
        try c.encodeIfPresent(countFollowing, forKey: .countFollowing)
        try c.encodeIfPresent(countCollectedTracks, forKey: .countCollectedTracks)
        try c.encodeIfPresent(countCreatedPlaylists, forKey: .countCreatedPlaylists)
        try c.encodeIfPresent(countCollectedPlaylists, forKey: .countCollectedPlaylists)
        try c.encodeIfPresent(allCommentsLikedDetail, forKey: .allCommentsLikedDetail)
        try c.encodeIfPresent(listenDurationSeconds, forKey: .totalListenDuration)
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

/// Response from `POST /luna/pc/commerce/v2/commerce_info` (`GetCommerceInfo`).
public struct QishuiCommerceInfoResponse: Codable, Equatable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var membership: Membership?

    public struct Membership: Codable, Equatable, Sendable {
        public var isMembership: Bool?
        public var membershipType: String?
        public var expireTime: Int64?

        enum CodingKeys: String, CodingKey {
            case isMembership = "is_membership"
            case membershipType = "membership_type"
            case expireTime = "expire_time"
        }

        public init(isMembership: Bool? = nil, membershipType: String? = nil, expireTime: Int64? = nil) {
            self.isMembership = isMembership
            self.membershipType = membershipType
            self.expireTime = expireTime
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.isMembership = QishuiFlexibleDecode.bool(from: c, forKey: .isMembership)
            self.membershipType = try? c.decodeIfPresent(String.self, forKey: .membershipType)
            self.expireTime = QishuiFlexibleDecode.int64(from: c, forKey: .expireTime)
        }

        public var vipTier: QishuiVIPTier {
            guard isMembership == true else { return .none }
            if let t = membershipType?.lowercased(), t.contains("svip") {
                return .svip
            }
            return .vip
        }
    }

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case membership
    }
}

/// Follow / follower list item returned by `GET /luna/pc/users/{user_id}/following` and `/follower`.
public struct QishuiFollowItem: Codable, Equatable, Identifiable, Sendable {
    public var user: QishuiUserProfile?
    public var artist: QishuiArtist?
    public var userArtistInfo: QishuiCommentUserArtistInfo?

    enum CodingKeys: String, CodingKey {
        case user
        case artist
        case userArtistInfo = "user_artist_info"
    }

    public var id: String {
        if let aid = artist?.id, !aid.isEmpty { return "artist:\(aid)" }
        if let uid = user?.id, !uid.isEmpty { return "user:\(uid)" }
        return UUID().uuidString
    }

    public var displayName: String {
        if let name = artist?.name, !name.isEmpty { return name }
        if let name = userArtistInfo?.artistBrief?.name, !name.isEmpty { return name }
        return user?.displayName ?? "汽水用户"
    }

    public var subtitle: String? {
        if let count = artist?.countTracks, count > 0 {
            return "音乐人 · \(count) 首单曲"
        }
        if userArtistInfo?.artistBrief != nil {
            return "汽水音乐人"
        }
        if let sig = user?.signature?.trimmingCharacters(in: .whitespacesAndNewlines), !sig.isEmpty {
            return sig
        }
        return nil
    }

    public var avatarURL: URL? {
        artist?.avatarURL
            ?? userArtistInfo?.artistBrief?.avatarURL
            ?? user?.bestAvatarURL
    }

    public var navigableArtist: QishuiArtist? {
        artist ?? userArtistInfo?.artistBrief
    }
}

public struct QishuiFollowListResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var followItems: [QishuiFollowItem]?
    public var hasMore: Bool?
    public var cursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case followItems = "follow_items"
        case hasMore = "has_more"
        case cursor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.followItems = try? c.decodeIfPresent([QishuiFollowItem].self, forKey: .followItems)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QishuiFlexibleDecode.string(from: c, forKey: .cursor)
    }
}

/// Response from `GET /luna/pc/users/{user_id}` (`GetUserInfo`).
public struct QishuiPublicUserInfoResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var userInfo: QishuiUserProfile?
    public var userStats: QishuiUserStats?
    public var isFollowing: Bool?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case userInfo = "user_info"
        case user
        case userStats = "user_stats"
        case stats
        case isFollowing = "is_following"
        case followStatus = "follow_status"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.userInfo = (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .userInfo))
            ?? (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .user))
        self.userStats = (try? c.decodeIfPresent(QishuiUserStats.self, forKey: .userStats))
            ?? (try? c.decodeIfPresent(QishuiUserStats.self, forKey: .stats))
        if let explicit = QishuiFlexibleDecode.bool(from: c, forKey: .isFollowing) {
            self.isFollowing = explicit
        } else if let status = QishuiFlexibleDecode.int(from: c, forKey: .followStatus) {
            self.isFollowing = status > 0
        } else {
            self.isFollowing = self.userInfo?.isFollowing
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(userInfo, forKey: .userInfo)
        try c.encodeIfPresent(userStats, forKey: .userStats)
        try c.encodeIfPresent(isFollowing, forKey: .isFollowing)
    }
}

/// Response from `GET /luna/pc/share_info` (`GetShareInfo`).
public struct QishuiShareInfoResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var shareURL: String?
    public var shareWeiboDesc: String?
    public var shareLinkDesc: String?
    public var shareTitle: String?
    public var shareDesc: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case shareURL = "share_url"
        case shareWeiboDesc = "share_weibo_desc"
        case shareLinkDesc = "share_link_desc"
        case shareTitle = "share_title"
        case shareDesc = "share_desc"
        case shareInfo = "share_info"
    }

    private struct NestedShareInfo: Codable {
        var shareURL: String?
        var shareWeiboDesc: String?
        var shareLinkDesc: String?
        var shareTitle: String?
        var shareDesc: String?

        enum CodingKeys: String, CodingKey {
            case shareURL = "share_url"
            case shareWeiboDesc = "share_weibo_desc"
            case shareLinkDesc = "share_link_desc"
            case shareTitle = "share_title"
            case shareDesc = "share_desc"
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        let nested = try? c.decodeIfPresent(NestedShareInfo.self, forKey: .shareInfo)
        self.shareURL = (try? c.decodeIfPresent(String.self, forKey: .shareURL)) ?? nested?.shareURL
        self.shareWeiboDesc = (try? c.decodeIfPresent(String.self, forKey: .shareWeiboDesc)) ?? nested?.shareWeiboDesc
        self.shareLinkDesc = (try? c.decodeIfPresent(String.self, forKey: .shareLinkDesc)) ?? nested?.shareLinkDesc
        self.shareTitle = (try? c.decodeIfPresent(String.self, forKey: .shareTitle)) ?? nested?.shareTitle
        self.shareDesc = (try? c.decodeIfPresent(String.self, forKey: .shareDesc)) ?? nested?.shareDesc
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(shareURL, forKey: .shareURL)
        try c.encodeIfPresent(shareWeiboDesc, forKey: .shareWeiboDesc)
        try c.encodeIfPresent(shareLinkDesc, forKey: .shareLinkDesc)
        try c.encodeIfPresent(shareTitle, forKey: .shareTitle)
        try c.encodeIfPresent(shareDesc, forKey: .shareDesc)
    }

    public var formattedCopyText: String? {
        if let linkDesc = shareLinkDesc?.trimmingCharacters(in: .whitespacesAndNewlines), !linkDesc.isEmpty {
            if let url = shareURL, !url.isEmpty, !linkDesc.contains("http") {
                return "\(linkDesc) \(url)"
            }
            return linkDesc
        }
        if let url = shareURL?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            if let title = shareTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                return "\(title) \(url)"
            }
            return url
        }
        return nil
    }
}

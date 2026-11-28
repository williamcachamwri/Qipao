import Foundation
import Support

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
    public var countLunaFollower: Int?
    public var countLunaFollowing: Int?
    public var countCollectedTracks: Int?
    public var countCreatedPlaylists: Int?
    public var countCollectedPlaylists: Int?
    public var allCommentsLikedDetail: QishuiCommentsLikedDetail?
    public var listenDurationSeconds: Int?
    public var weekListenDurationSeconds: Int?
    public var listenDurationSubtitle: String?

    enum CodingKeys: String, CodingKey {
        case countFollower = "count_follower"
        case countFollowing = "count_following"
        case countLunaFollower = "count_luna_follower"
        case countLunaFollowing = "count_luna_following"
        case countCollectedTracks = "count_collected_tracks"
        case countCreatedPlaylists = "count_created_playlists"
        case countCollectedPlaylists = "count_collected_playlists"
        case allCommentsLikedDetail = "all_comments_liked_detail"
        case totalListenDuration = "total_listen_duration"
        case listenDuration = "listen_duration"
        case totalListenTime = "total_listen_time"
        case weekListenDuration = "week_listen_duration"
        case listenDurationSubtitle = "listen_duration_subtitle"
    }

    public init(
        countFollower: Int? = nil,
        countFollowing: Int? = nil,
        countLunaFollower: Int? = nil,
        countLunaFollowing: Int? = nil,
        countCollectedTracks: Int? = nil,
        countCreatedPlaylists: Int? = nil,
        countCollectedPlaylists: Int? = nil,
        allCommentsLikedDetail: QishuiCommentsLikedDetail? = nil,
        listenDurationSeconds: Int? = nil,
        weekListenDurationSeconds: Int? = nil,
        listenDurationSubtitle: String? = nil
    ) {
        self.countFollower = countFollower
        self.countFollowing = countFollowing
        self.countLunaFollower = countLunaFollower
        self.countLunaFollowing = countLunaFollowing
        self.countCollectedTracks = countCollectedTracks
        self.countCreatedPlaylists = countCreatedPlaylists
        self.countCollectedPlaylists = countCollectedPlaylists
        self.allCommentsLikedDetail = allCommentsLikedDetail
        self.listenDurationSeconds = listenDurationSeconds
        self.weekListenDurationSeconds = weekListenDurationSeconds
        self.listenDurationSubtitle = listenDurationSubtitle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.countFollower = QishuiFlexibleDecode.int(from: c, forKey: .countFollower)
        self.countFollowing = QishuiFlexibleDecode.int(from: c, forKey: .countFollowing)
        self.countLunaFollower = QishuiFlexibleDecode.int(from: c, forKey: .countLunaFollower)
        self.countLunaFollowing = QishuiFlexibleDecode.int(from: c, forKey: .countLunaFollowing)
        self.countCollectedTracks = QishuiFlexibleDecode.int(from: c, forKey: .countCollectedTracks)
        self.countCreatedPlaylists = QishuiFlexibleDecode.int(from: c, forKey: .countCreatedPlaylists)
        self.countCollectedPlaylists = QishuiFlexibleDecode.int(from: c, forKey: .countCollectedPlaylists)
        self.allCommentsLikedDetail = try? c.decodeIfPresent(QishuiCommentsLikedDetail.self, forKey: .allCommentsLikedDetail)
        self.listenDurationSeconds = QishuiFlexibleDecode.int(from: c, forKey: .totalListenDuration)
            ?? QishuiFlexibleDecode.int(from: c, forKey: .listenDuration)
            ?? QishuiFlexibleDecode.int(from: c, forKey: .totalListenTime)
        self.weekListenDurationSeconds = QishuiFlexibleDecode.int(from: c, forKey: .weekListenDuration)
        self.listenDurationSubtitle = try? c.decodeIfPresent(String.self, forKey: .listenDurationSubtitle)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(countFollower, forKey: .countFollower)
        try c.encodeIfPresent(countFollowing, forKey: .countFollowing)
        try c.encodeIfPresent(countLunaFollower, forKey: .countLunaFollower)
        try c.encodeIfPresent(countLunaFollowing, forKey: .countLunaFollowing)
        try c.encodeIfPresent(countCollectedTracks, forKey: .countCollectedTracks)
        try c.encodeIfPresent(countCreatedPlaylists, forKey: .countCreatedPlaylists)
        try c.encodeIfPresent(countCollectedPlaylists, forKey: .countCollectedPlaylists)
        try c.encodeIfPresent(allCommentsLikedDetail, forKey: .allCommentsLikedDetail)
        try c.encodeIfPresent(listenDurationSeconds, forKey: .totalListenDuration)
        try c.encodeIfPresent(weekListenDurationSeconds, forKey: .weekListenDuration)
        try c.encodeIfPresent(listenDurationSubtitle, forKey: .listenDurationSubtitle)
    }

    /// Number of Douyin-synced (`SourceAweme`) accounts followed by this user.
    public var countDouyinFollowing: Int {
        guard let total = countFollowing else { return 0 }
        guard let luna = countLunaFollowing else { return 0 }
        return max(0, total - luna)
    }

    /// Number of Douyin-synced (`SourceAweme`) followers of this user.
    public var countDouyinFollower: Int {
        guard let total = countFollower else { return 0 }
        guard let luna = countLunaFollower else { return 0 }
        return max(0, total - luna)
    }
}

/// Mobile Qishui cumulative & weekly listening statistics (`POST /luna/me/listen_stats`, `STNetProto.GetMyListenStatsRequest`).
public struct QishuiMyListenStatsResponse: Codable, Equatable, Sendable {
    public struct MyListenDuration: Codable, Equatable, Sendable {
        /// Cumulative all-time listening duration in seconds (e.g. `5578915` = 1549h 41m).
        public var totalDuration: Int?
        /// Current week listening duration in seconds (e.g. `181917` = 50h 31m).
        public var weekDuration: Int?
        public var weekRank: Int?
        public var likeCount: Int?
        public var subTitle: String?
        public var weekTitle: String?
        public var usersLikedMe: [QishuiUserProfile]?

        enum CodingKeys: String, CodingKey {
            case totalDuration = "total_duration"
            case weekDuration = "week_duration"
            case weekRank = "week_rank"
            case likeCount = "like_count"
            case subTitle = "sub_title"
            case weekTitle = "week_title"
            case usersLikedMe = "users_liked_me"
        }

        public init(
            totalDuration: Int? = nil,
            weekDuration: Int? = nil,
            weekRank: Int? = nil,
            likeCount: Int? = nil,
            subTitle: String? = nil,
            weekTitle: String? = nil,
            usersLikedMe: [QishuiUserProfile]? = nil
        ) {
            self.totalDuration = totalDuration
            self.weekDuration = weekDuration
            self.weekRank = weekRank
            self.likeCount = likeCount
            self.subTitle = subTitle
            self.weekTitle = weekTitle
            self.usersLikedMe = usersLikedMe
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.totalDuration = QishuiFlexibleDecode.int(from: c, forKey: .totalDuration)
            self.weekDuration = QishuiFlexibleDecode.int(from: c, forKey: .weekDuration)
            self.weekRank = QishuiFlexibleDecode.int(from: c, forKey: .weekRank)
            self.likeCount = QishuiFlexibleDecode.int(from: c, forKey: .likeCount)
            self.subTitle = try? c.decodeIfPresent(String.self, forKey: .subTitle)
            self.weekTitle = try? c.decodeIfPresent(String.self, forKey: .weekTitle)
            self.usersLikedMe = try? c.decodeIfPresent([QishuiUserProfile].self, forKey: .usersLikedMe)
        }
    }

    public struct FriendRankingItem: Codable, Equatable, Identifiable, Sendable {
        public var userBrief: QishuiUserProfile?
        public var userArtistInfo: QishuiCommentUserArtistInfo?
        public var weekDuration: Int?
        public var totalDuration: Int?
        public var rank: Int?
        public var likedCount: Int?
        public var likedByMe: Bool?

        enum CodingKeys: String, CodingKey {
            case userBrief = "user_brief"
            case user
            case userArtistInfo = "user_artist_info"
            case weekDuration = "week_duration"
            case totalDuration = "total_duration"
            case rank
            case weekRank = "week_rank"
            case likedCount = "liked_count"
            case likeCount = "like_count"
            case likedByMe = "liked_by_me"
            case isLiked = "is_liked"
        }

        public init(
            userBrief: QishuiUserProfile? = nil,
            userArtistInfo: QishuiCommentUserArtistInfo? = nil,
            weekDuration: Int? = nil,
            totalDuration: Int? = nil,
            rank: Int? = nil,
            likedCount: Int? = nil,
            likedByMe: Bool? = nil
        ) {
            self.userBrief = userBrief
            self.userArtistInfo = userArtistInfo
            self.weekDuration = weekDuration
            self.totalDuration = totalDuration
            self.rank = rank
            self.likedCount = likedCount
            self.likedByMe = likedByMe
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.userBrief = (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .userBrief))
                ?? (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .user))
            self.userArtistInfo = try? c.decodeIfPresent(QishuiCommentUserArtistInfo.self, forKey: .userArtistInfo)
            self.weekDuration = QishuiFlexibleDecode.int(from: c, forKey: .weekDuration)
            self.totalDuration = QishuiFlexibleDecode.int(from: c, forKey: .totalDuration)
            self.rank = QishuiFlexibleDecode.int(from: c, forKey: .rank)
                ?? QishuiFlexibleDecode.int(from: c, forKey: .weekRank)
            self.likedCount = QishuiFlexibleDecode.int(from: c, forKey: .likedCount)
                ?? QishuiFlexibleDecode.int(from: c, forKey: .likeCount)
            self.likedByMe = QishuiFlexibleDecode.bool(from: c, forKey: .likedByMe)
                ?? QishuiFlexibleDecode.bool(from: c, forKey: .isLiked)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(userBrief, forKey: .userBrief)
            try c.encodeIfPresent(userArtistInfo, forKey: .userArtistInfo)
            try c.encodeIfPresent(weekDuration, forKey: .weekDuration)
            try c.encodeIfPresent(totalDuration, forKey: .totalDuration)
            try c.encodeIfPresent(rank, forKey: .rank)
            try c.encodeIfPresent(likedCount, forKey: .likedCount)
            try c.encodeIfPresent(likedByMe, forKey: .likedByMe)
        }

        public var id: String {
            if let uid = userBrief?.id, !uid.isEmpty { return uid }
            if let aid = userArtistInfo?.artistBrief?.id, !aid.isEmpty { return aid }
            return UUID().uuidString
        }

        public var displayName: String {
            if let aname = userArtistInfo?.artistBrief?.name, !aname.isEmpty { return aname }
            return userBrief?.displayName ?? QishuiL10n.s("汽水好友")
        }

        public var avatarURL: URL? {
            userArtistInfo?.artistBrief?.avatarURL ?? userBrief?.bestAvatarURL
        }
    }

    public struct FriendRankings: Codable, Equatable, Sendable {
        public var title: String?
        public var total: Int?
        public var rankings: [FriendRankingItem]?
        public var myListenDuration: MyListenDuration?

        enum CodingKeys: String, CodingKey {
            case title
            case total
            case rankings
            case myListenDuration = "my_listen_duration"
        }

        public init(
            title: String? = nil,
            total: Int? = nil,
            rankings: [FriendRankingItem]? = nil,
            myListenDuration: MyListenDuration? = nil
        ) {
            self.title = title
            self.total = total
            self.rankings = rankings
            self.myListenDuration = myListenDuration
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try? c.decodeIfPresent(String.self, forKey: .title)
            self.total = QishuiFlexibleDecode.int(from: c, forKey: .total)
            self.rankings = try? c.decodeIfPresent([FriendRankingItem].self, forKey: .rankings)
            self.myListenDuration = try? c.decodeIfPresent(MyListenDuration.self, forKey: .myListenDuration)
        }
    }

    public var statusInfo: QishuiStatusInfo?
    public var friendRankings: FriendRankings?
    public var myListenDuration: MyListenDuration?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case friendRankings = "friend_rankings"
        case myListenDuration = "my_listen_duration"
    }

    public var resolvedListenDuration: MyListenDuration? {
        myListenDuration ?? friendRankings?.myListenDuration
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
    public struct MyUserState: Codable, Equatable, Sendable {
        public var followStatus: Int?
        public var blockedByMe: Bool?

        enum CodingKeys: String, CodingKey {
            case followStatus = "follow_status"
            case blockedByMe = "blocked_by_me"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.followStatus = QishuiFlexibleDecode.int(from: c, forKey: .followStatus)
            self.blockedByMe = QishuiFlexibleDecode.bool(from: c, forKey: .blockedByMe)
        }
    }

    public var user: QishuiUserProfile?
    public var artist: QishuiArtist?
    public var userArtistInfo: QishuiCommentUserArtistInfo?
    public var myUserState: MyUserState?
    public var followStatus: Int?

    enum CodingKeys: String, CodingKey {
        case user
        case artist
        case userArtistInfo = "user_artist_info"
        case myUserState = "my_user_state"
        case followStatus = "follow_status"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.user = try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .user)
        self.artist = try? c.decodeIfPresent(QishuiArtist.self, forKey: .artist)
        self.userArtistInfo = try? c.decodeIfPresent(QishuiCommentUserArtistInfo.self, forKey: .userArtistInfo)
        self.myUserState = try? c.decodeIfPresent(MyUserState.self, forKey: .myUserState)
        self.followStatus = QishuiFlexibleDecode.int(from: c, forKey: .followStatus) ?? self.myUserState?.followStatus
    }

    public var id: String {
        if let aid = artist?.id, !aid.isEmpty { return "artist:\(aid)" }
        if let uid = user?.id, !uid.isEmpty { return "user:\(uid)" }
        return UUID().uuidString
    }

    public var displayName: String {
        if let name = artist?.name, !name.isEmpty { return name }
        if let name = userArtistInfo?.artistBrief?.name, !name.isEmpty { return name }
        return user?.displayName ?? QishuiL10n.s("汽水用户")
    }

    public var subtitle: String? {
        if let count = artist?.countTracks, count > 0 {
            return QishuiL10n.s("音乐人 · \(count) 首单曲")
        }
        if userArtistInfo?.artistBrief != nil {
            return QishuiL10n.s("汽水音乐人")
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

    /// Official Qishui `FollowStatus` (`0` = 未关注, `1` = 已关注, `2` = 互相关注, `3` = 回关).
    public var resolvedFollowStatus: Int {
        if let s = followStatus { return s }
        if user?.isFollowing == true { return 1 }
        return 0
    }

    public var isFollowedByMe: Bool {
        let s = resolvedFollowStatus
        return s == 1 || s == 2
    }

    public var followButtonTitle: String {
        switch resolvedFollowStatus {
        case 2: return QishuiL10n.s("互相关注")
        case 1: return QishuiL10n.s("已关注")
        case 3: return QishuiL10n.s("回关")
        default: return QishuiL10n.s("关注")
        }
    }
}

public struct QishuiFollowListResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var followItems: [QishuiFollowItem]?
    public var totalCount: Int?
    public var hasMore: Bool?
    public var cursor: String?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case followItems = "follow_items"
        case totalCount = "total_count"
        case hasMore = "has_more"
        case cursor
        case nextCursor = "next_cursor"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.followItems = try? c.decodeIfPresent([QishuiFollowItem].self, forKey: .followItems)
        self.totalCount = QishuiFlexibleDecode.int(from: c, forKey: .totalCount)
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QishuiFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QishuiFlexibleDecode.string(from: c, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encodeIfPresent(followItems, forKey: .followItems)
        try c.encodeIfPresent(totalCount, forKey: .totalCount)
        try c.encodeIfPresent(hasMore, forKey: .hasMore)
        try c.encodeIfPresent(cursor, forKey: .cursor)
    }
}

/// Blocked user / artist item returned by `GET /luna/pc/me/block/list` (`GetBlockUserList`).
public struct QishuiBlockItem: Codable, Equatable, Identifiable, Sendable {
    public var userBrief: QishuiUserProfile?
    public var artistBrief: QishuiArtist?

    enum CodingKeys: String, CodingKey {
        case userBrief = "user_brief"
        case artistBrief = "artist_brief"
        case user
        case artist
    }

    public init(userBrief: QishuiUserProfile? = nil, artistBrief: QishuiArtist? = nil) {
        self.userBrief = userBrief
        self.artistBrief = artistBrief
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.userBrief = (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .userBrief))
            ?? (try? c.decodeIfPresent(QishuiUserProfile.self, forKey: .user))
        self.artistBrief = (try? c.decodeIfPresent(QishuiArtist.self, forKey: .artistBrief))
            ?? (try? c.decodeIfPresent(QishuiArtist.self, forKey: .artist))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(userBrief, forKey: .userBrief)
        try c.encodeIfPresent(artistBrief, forKey: .artistBrief)
    }

    public var id: String {
        if let aid = artistBrief?.id, !aid.isEmpty { return "artist:\(aid)" }
        if let uid = userBrief?.id, !uid.isEmpty { return "user:\(uid)" }
        return UUID().uuidString
    }

    public var targetID: String {
        if let aid = artistBrief?.id, !aid.isEmpty { return aid }
        return userBrief?.id ?? ""
    }

    public var itemType: String {
        if let aid = artistBrief?.id, !aid.isEmpty { return "artist" }
        return "user"
    }

    public var displayName: String {
        if let aname = artistBrief?.name, !aname.isEmpty { return aname }
        return userBrief?.displayName ?? QishuiL10n.s("已拉黑账号")
    }

    public var avatarURL: URL? {
        artistBrief?.avatarURL ?? userBrief?.bestAvatarURL
    }
}

public struct QishuiBlockListResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var items: [QishuiBlockItem]
    public var hasMore: Bool
    public var nextCursor: String

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case userArtistList = "user_artist_list"
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
        case cursor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QishuiStatusInfo.self, forKey: .statusInfo)
        self.items = (try? c.decodeIfPresent([QishuiBlockItem].self, forKey: .userArtistList)) ?? []
        self.hasMore = QishuiFlexibleDecode.bool(from: c, forKey: .hasMore) ?? false
        self.nextCursor = QishuiFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QishuiFlexibleDecode.string(from: c, forKey: .cursor)
            ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encode(items, forKey: .userArtistList)
        try c.encode(hasMore, forKey: .hasMore)
        try c.encode(nextCursor, forKey: .nextCursor)
    }
}

/// Official Qishui cloud privacy settings (`GET /luna/pc/me/privacy/setting` & `POST /luna/pc/user/me/privacy/setting`).
public struct QishuiPrivacySetting: Codable, Equatable, Sendable {
    /// `0` = 公开可见, `1` = 私密
    public var followInfoVisibility: Int
    /// `0` = 公开可见, `1` = 私密
    public var myFavoriteVisibility: Int
    /// `2` = 公开可见, `0` = 私密
    public var musicWallVisibility: Int
    /// `2` = 开启同步抖音音乐视频与点赞, `1` = 关闭
    public var syncVideoToLuna: Int
    /// `2` = 公开可见, `1` = 私密
    public var playlistAlbumVisibility: Int
    /// `0` = 公开可见, `1` = 私密
    public var createdPlaylistVisibility: Int

    enum CodingKeys: String, CodingKey {
        case followInfoVisibility = "follow_info_visibility"
        case myFavoriteVisibility = "my_favorite_visibility"
        case musicWallVisibility = "music_wall_visibility"
        case syncVideoToLuna = "sync_video_to_luna"
        case playlistAlbumVisibility = "playlist_album_visibility"
        case createdPlaylistVisibility = "created_playlist_visibility"
    }

    public init(
        followInfoVisibility: Int = 0,
        myFavoriteVisibility: Int = 0,
        musicWallVisibility: Int = 2,
        syncVideoToLuna: Int = 2,
        playlistAlbumVisibility: Int = 2,
        createdPlaylistVisibility: Int = 0
    ) {
        self.followInfoVisibility = followInfoVisibility
        self.myFavoriteVisibility = myFavoriteVisibility
        self.musicWallVisibility = musicWallVisibility
        self.syncVideoToLuna = syncVideoToLuna
        self.playlistAlbumVisibility = playlistAlbumVisibility
        self.createdPlaylistVisibility = createdPlaylistVisibility
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.followInfoVisibility = QishuiFlexibleDecode.int(from: c, forKey: .followInfoVisibility) ?? 0
        self.myFavoriteVisibility = QishuiFlexibleDecode.int(from: c, forKey: .myFavoriteVisibility) ?? 0
        self.musicWallVisibility = QishuiFlexibleDecode.int(from: c, forKey: .musicWallVisibility) ?? 0
        self.syncVideoToLuna = QishuiFlexibleDecode.int(from: c, forKey: .syncVideoToLuna) ?? 2
        self.playlistAlbumVisibility = QishuiFlexibleDecode.int(from: c, forKey: .playlistAlbumVisibility) ?? 2
        self.createdPlaylistVisibility = QishuiFlexibleDecode.int(from: c, forKey: .createdPlaylistVisibility) ?? 0
    }

    public var isFollowPublic: Bool {
        get { followInfoVisibility == 0 }
        set { followInfoVisibility = newValue ? 0 : 1 }
    }

    public var isFavoritePublic: Bool {
        get { myFavoriteVisibility == 0 }
        set { myFavoriteVisibility = newValue ? 0 : 1 }
    }

    public var isMusicWallPublic: Bool {
        get { musicWallVisibility == 2 }
        set { musicWallVisibility = newValue ? 2 : 0 }
    }

    public var isSyncDouyinEnabled: Bool {
        get { syncVideoToLuna == 2 }
        set { syncVideoToLuna = newValue ? 2 : 1 }
    }
}

public struct QishuiPrivacySettingResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?
    public var privacySetting: QishuiPrivacySetting?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case privacySetting = "privacy_setting"
    }
}

/// Official Qishui `听歌排行` (`GET /luna/me/music_wall`) response with top ranked songs, genre tags, and optional listen duration.
public struct QishuiMusicWallResponse: Sendable {
    public var tracks: [QishuiTrack]
    public var tags: [String]
    public var visibility: Int?
    public var listenDurationSeconds: Int?

    public init(
        tracks: [QishuiTrack] = [],
        tags: [String] = [],
        visibility: Int? = nil,
        listenDurationSeconds: Int? = nil
    ) {
        self.tracks = tracks
        self.tags = tags
        self.visibility = visibility
        self.listenDurationSeconds = listenDurationSeconds
    }
}

extension QishuiMusicWallResponse: Decodable {
    private enum CodingKeys: String, CodingKey {
        case tracks
        case tags
        case visibility
        case listenDuration = "listen_duration"
        case totalListenDuration = "total_listen_duration"
    }

    private struct TagWrapper: Decodable {
        var name: String?

        enum CodingKeys: String, CodingKey {
            case tag
            case name
            case text
            case tagName = "tag_name"
        }

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer(),
               let plain = try? single.decode(String.self) {
                self.name = plain
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.name = (try? c.decodeIfPresent(String.self, forKey: .tag))
                ?? (try? c.decodeIfPresent(String.self, forKey: .name))
                ?? (try? c.decodeIfPresent(String.self, forKey: .text))
                ?? (try? c.decodeIfPresent(String.self, forKey: .tagName))
        }
    }

    private struct TrackEntryWrapper: Decodable {
        var track: QishuiTrack?

        enum CodingKeys: String, CodingKey {
            case track
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let nested = try? c.decodeIfPresent(QishuiTrack.self, forKey: .track), !nested.id.isEmpty {
                self.track = nested
                return
            }
            if let direct = try? QishuiTrack(from: decoder), !direct.id.isEmpty {
                self.track = direct
                return
            }
            self.track = nil
        }
    }

    private struct NestedDurationInfo: Decodable {
        var duration: Int?
        var totalDuration: Int?
        var listenDuration: Int?
        var yearDuration: Int?

        enum CodingKeys: String, CodingKey {
            case duration
            case totalDuration = "total_duration"
            case listenDuration = "listen_duration"
            case yearDuration = "year_listen_duration"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.duration = QishuiFlexibleDecode.int(from: c, forKey: .duration)
            self.totalDuration = QishuiFlexibleDecode.int(from: c, forKey: .totalDuration)
            self.listenDuration = QishuiFlexibleDecode.int(from: c, forKey: .listenDuration)
            self.yearDuration = QishuiFlexibleDecode.int(from: c, forKey: .yearDuration)
        }

        var bestSeconds: Int? {
            let raw = totalDuration ?? yearDuration ?? listenDuration ?? duration
            guard let raw, raw > 0 else { return nil }
            // Normalize milliseconds vs seconds
            return raw > 500_000_000 ? raw / 1000 : raw
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let wrappedTracks = (try? c.decodeIfPresent([TrackEntryWrapper].self, forKey: .tracks)) ?? []
        self.tracks = wrappedTracks.compactMap(\.track)
        let wrappedTags = (try? c.decodeIfPresent([TagWrapper].self, forKey: .tags)) ?? []
        self.tags = wrappedTags.compactMap(\.name).filter { !$0.isEmpty }
        self.visibility = QishuiFlexibleDecode.int(from: c, forKey: .visibility)

        if let direct = QishuiFlexibleDecode.int(from: c, forKey: .listenDuration)
            ?? QishuiFlexibleDecode.int(from: c, forKey: .totalListenDuration),
           direct > 0 {
            self.listenDurationSeconds = direct > 500_000_000 ? direct / 1000 : direct
        } else if let nested = try? c.decodeIfPresent(NestedDurationInfo.self, forKey: .listenDuration) {
            self.listenDurationSeconds = nested.bestSeconds
        } else {
            self.listenDurationSeconds = nil
        }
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

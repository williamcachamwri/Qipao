import Foundation
import Support

/// Official Qipao membership tier (`vip_stage` / `membership_type`).
public enum QipaoVIPTier: String, Codable, Equatable, Hashable, Sendable {
    case none
    case vip
    case svip
}

/// Authenticated Qipao user account (`my_info` / `user_info` / `owner`).
public struct QipaoUserProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var nickname: String
    public var douyinID: String?
    public var signature: String?
    public var largerAvatarURL: QipaoURLInfo?
    public var mediumAvatarURL: QipaoURLInfo?
    public var thumbAvatarURL: QipaoURLInfo?
    public var isVIP: Bool?
    public var vipStage: String?
    public var artistBrief: QipaoArtist?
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
        largerAvatarURL: QipaoURLInfo? = nil,
        mediumAvatarURL: QipaoURLInfo? = nil,
        thumbAvatarURL: QipaoURLInfo? = nil,
        isVIP: Bool? = nil,
        vipStage: String? = nil,
        artistBrief: QipaoArtist? = nil,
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
        self.id = QipaoFlexibleDecode.string(from: c, forKey: .id) ?? ""
        self.nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        self.douyinID = try? c.decodeIfPresent(String.self, forKey: .douyinID)
        self.signature = try? c.decodeIfPresent(String.self, forKey: .signature)
        self.largerAvatarURL = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .largerAvatarURL)
        self.mediumAvatarURL = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .mediumAvatarURL)
        self.thumbAvatarURL = try? c.decodeIfPresent(QipaoURLInfo.self, forKey: .thumbAvatarURL)
        self.isVIP = QipaoFlexibleDecode.bool(from: c, forKey: .isVIP)
        self.vipStage = try? c.decodeIfPresent(String.self, forKey: .vipStage)
        self.artistBrief = try? c.decodeIfPresent(QipaoArtist.self, forKey: .artistBrief)
        self.gender = try? c.decodeIfPresent(String.self, forKey: .gender)
        self.age = QipaoFlexibleDecode.int(from: c, forKey: .age)
        self.displayLocations = try? c.decodeIfPresent([String].self, forKey: .displayLocations)
        self.school = try? c.decodeIfPresent(String.self, forKey: .school)
        self.lunaRegisterTime = QipaoFlexibleDecode.int64(from: c, forKey: .lunaRegisterTime)
        if let explicit = QipaoFlexibleDecode.bool(from: c, forKey: .isFollowing) {
            self.isFollowing = explicit
        } else if let status = QipaoFlexibleDecode.int(from: c, forKey: .followStatus) {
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

    /// Matches Qipao's `CommentBlock` (`vip_stage === "svip" ? "svip" : vip_stage === "vip" || vip_stage === "free_vip" ? "vip" : null`).
    public var vipTier: QipaoVIPTier {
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

public struct QipaoCommentsLikedDetail: Codable, Equatable, Sendable {
    public var count: Int?

    enum CodingKeys: String, CodingKey {
        case count
    }

    public init(count: Int? = nil) {
        self.count = count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.count = QipaoFlexibleDecode.int(from: c, forKey: .count)
    }
}

public struct QipaoUserStats: Codable, Equatable, Sendable {
    public var countFollower: Int?
    public var countFollowing: Int?
    public var countLunaFollower: Int?
    public var countLunaFollowing: Int?
    public var countCollectedTracks: Int?
    public var countCreatedPlaylists: Int?
    public var countCollectedPlaylists: Int?
    public var allCommentsLikedDetail: QipaoCommentsLikedDetail?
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
        allCommentsLikedDetail: QipaoCommentsLikedDetail? = nil,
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
        self.countFollower = QipaoFlexibleDecode.int(from: c, forKey: .countFollower)
        self.countFollowing = QipaoFlexibleDecode.int(from: c, forKey: .countFollowing)
        self.countLunaFollower = QipaoFlexibleDecode.int(from: c, forKey: .countLunaFollower)
        self.countLunaFollowing = QipaoFlexibleDecode.int(from: c, forKey: .countLunaFollowing)
        self.countCollectedTracks = QipaoFlexibleDecode.int(from: c, forKey: .countCollectedTracks)
        self.countCreatedPlaylists = QipaoFlexibleDecode.int(from: c, forKey: .countCreatedPlaylists)
        self.countCollectedPlaylists = QipaoFlexibleDecode.int(from: c, forKey: .countCollectedPlaylists)
        self.allCommentsLikedDetail = try? c.decodeIfPresent(QipaoCommentsLikedDetail.self, forKey: .allCommentsLikedDetail)
        self.listenDurationSeconds = QipaoFlexibleDecode.int(from: c, forKey: .totalListenDuration)
            ?? QipaoFlexibleDecode.int(from: c, forKey: .listenDuration)
            ?? QipaoFlexibleDecode.int(from: c, forKey: .totalListenTime)
        self.weekListenDurationSeconds = QipaoFlexibleDecode.int(from: c, forKey: .weekListenDuration)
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

/// Mobile Qipao cumulative & weekly listening statistics (`POST /luna/me/listen_stats`, `STNetProto.GetMyListenStatsRequest`).
public struct QipaoMyListenStatsResponse: Codable, Equatable, Sendable {
    public struct MyListenDuration: Codable, Equatable, Sendable {
        /// Cumulative all-time listening duration in seconds (e.g. `5578915` = 1549h 41m).
        public var totalDuration: Int?
        /// Current week listening duration in seconds (e.g. `181917` = 50h 31m).
        public var weekDuration: Int?
        public var weekRank: Int?
        public var likeCount: Int?
        public var subTitle: String?
        public var weekTitle: String?
        public var usersLikedMe: [QipaoUserProfile]?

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
            usersLikedMe: [QipaoUserProfile]? = nil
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
            self.totalDuration = QipaoFlexibleDecode.int(from: c, forKey: .totalDuration)
            self.weekDuration = QipaoFlexibleDecode.int(from: c, forKey: .weekDuration)
            self.weekRank = QipaoFlexibleDecode.int(from: c, forKey: .weekRank)
            self.likeCount = QipaoFlexibleDecode.int(from: c, forKey: .likeCount)
            self.subTitle = try? c.decodeIfPresent(String.self, forKey: .subTitle)
            self.weekTitle = try? c.decodeIfPresent(String.self, forKey: .weekTitle)
            self.usersLikedMe = try? c.decodeIfPresent([QipaoUserProfile].self, forKey: .usersLikedMe)
        }
    }

    public struct FriendRankingItem: Codable, Equatable, Identifiable, Sendable {
        public var userBrief: QipaoUserProfile?
        public var userArtistInfo: QipaoCommentUserArtistInfo?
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
            userBrief: QipaoUserProfile? = nil,
            userArtistInfo: QipaoCommentUserArtistInfo? = nil,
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
            self.userBrief = (try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .userBrief))
                ?? (try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .user))
            self.userArtistInfo = try? c.decodeIfPresent(QipaoCommentUserArtistInfo.self, forKey: .userArtistInfo)
            self.weekDuration = QipaoFlexibleDecode.int(from: c, forKey: .weekDuration)
            self.totalDuration = QipaoFlexibleDecode.int(from: c, forKey: .totalDuration)
            self.rank = QipaoFlexibleDecode.int(from: c, forKey: .rank)
                ?? QipaoFlexibleDecode.int(from: c, forKey: .weekRank)
            self.likedCount = QipaoFlexibleDecode.int(from: c, forKey: .likedCount)
                ?? QipaoFlexibleDecode.int(from: c, forKey: .likeCount)
            self.likedByMe = QipaoFlexibleDecode.bool(from: c, forKey: .likedByMe)
                ?? QipaoFlexibleDecode.bool(from: c, forKey: .isLiked)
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
            return userBrief?.displayName ?? QipaoL10n.s("汽水好友")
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
            self.total = QipaoFlexibleDecode.int(from: c, forKey: .total)
            self.rankings = try? c.decodeIfPresent([FriendRankingItem].self, forKey: .rankings)
            self.myListenDuration = try? c.decodeIfPresent(MyListenDuration.self, forKey: .myListenDuration)
        }
    }

    public var statusInfo: QipaoStatusInfo?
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
public struct QipaoMyInfoResponse: Codable, Equatable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var myInfo: QipaoUserProfile?
    public var myStats: QipaoUserStats?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case myInfo = "my_info"
        case myStats = "my_stats"
    }
}

/// Response from `POST /luna/pc/commerce/v2/commerce_info` (`GetCommerceInfo`).
public struct QipaoCommerceInfoResponse: Codable, Equatable, Sendable {
    public var statusInfo: QipaoStatusInfo?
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
            self.isMembership = QipaoFlexibleDecode.bool(from: c, forKey: .isMembership)
            self.membershipType = try? c.decodeIfPresent(String.self, forKey: .membershipType)
            self.expireTime = QipaoFlexibleDecode.int64(from: c, forKey: .expireTime)
        }

        public var vipTier: QipaoVIPTier {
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
public struct QipaoFollowItem: Codable, Equatable, Identifiable, Sendable {
    public struct MyUserState: Codable, Equatable, Sendable {
        public var followStatus: Int?
        public var blockedByMe: Bool?

        enum CodingKeys: String, CodingKey {
            case followStatus = "follow_status"
            case blockedByMe = "blocked_by_me"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.followStatus = QipaoFlexibleDecode.int(from: c, forKey: .followStatus)
            self.blockedByMe = QipaoFlexibleDecode.bool(from: c, forKey: .blockedByMe)
        }
    }

    public var user: QipaoUserProfile?
    public var artist: QipaoArtist?
    public var userArtistInfo: QipaoCommentUserArtistInfo?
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
        self.user = try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .user)
        self.artist = try? c.decodeIfPresent(QipaoArtist.self, forKey: .artist)
        self.userArtistInfo = try? c.decodeIfPresent(QipaoCommentUserArtistInfo.self, forKey: .userArtistInfo)
        self.myUserState = try? c.decodeIfPresent(MyUserState.self, forKey: .myUserState)
        self.followStatus = QipaoFlexibleDecode.int(from: c, forKey: .followStatus) ?? self.myUserState?.followStatus
    }

    public var id: String {
        if let aid = artist?.id, !aid.isEmpty { return "artist:\(aid)" }
        if let uid = user?.id, !uid.isEmpty { return "user:\(uid)" }
        return UUID().uuidString
    }

    public var displayName: String {
        if let name = artist?.name, !name.isEmpty { return name }
        if let name = userArtistInfo?.artistBrief?.name, !name.isEmpty { return name }
        return user?.displayName ?? QipaoL10n.s("汽水用户")
    }

    public var subtitle: String? {
        if let count = artist?.countTracks, count > 0 {
            return QipaoL10n.s("音乐人 · \(count) 首单曲")
        }
        if userArtistInfo?.artistBrief != nil {
            return QipaoL10n.s("汽水音乐人")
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

    public var navigableArtist: QipaoArtist? {
        artist ?? userArtistInfo?.artistBrief
    }

    /// Official Qipao `FollowStatus` (`0` = 未关注, `1` = 已关注, `2` = 互相关注, `3` = 回关).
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
        case 2: return QipaoL10n.s("互相关注")
        case 1: return QipaoL10n.s("已关注")
        case 3: return QipaoL10n.s("回关")
        default: return QipaoL10n.s("关注")
        }
    }
}

public struct QipaoFollowListResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var followItems: [QipaoFollowItem]?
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
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.followItems = try? c.decodeIfPresent([QipaoFollowItem].self, forKey: .followItems)
        self.totalCount = QipaoFlexibleDecode.int(from: c, forKey: .totalCount)
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
        self.cursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QipaoFlexibleDecode.string(from: c, forKey: .cursor)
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
public struct QipaoBlockItem: Codable, Equatable, Identifiable, Sendable {
    public var userBrief: QipaoUserProfile?
    public var artistBrief: QipaoArtist?

    enum CodingKeys: String, CodingKey {
        case userBrief = "user_brief"
        case artistBrief = "artist_brief"
        case user
        case artist
    }

    public init(userBrief: QipaoUserProfile? = nil, artistBrief: QipaoArtist? = nil) {
        self.userBrief = userBrief
        self.artistBrief = artistBrief
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.userBrief = (try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .userBrief))
            ?? (try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .user))
        self.artistBrief = (try? c.decodeIfPresent(QipaoArtist.self, forKey: .artistBrief))
            ?? (try? c.decodeIfPresent(QipaoArtist.self, forKey: .artist))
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
        return userBrief?.displayName ?? QipaoL10n.s("已拉黑账号")
    }

    public var avatarURL: URL? {
        artistBrief?.avatarURL ?? userBrief?.bestAvatarURL
    }
}

public struct QipaoBlockListResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var items: [QipaoBlockItem]
    public var hasMore: Bool
    public var nextCursor: String

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case userArtistList = "user_artist_list"
        case items
        case blockList = "block_list"
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
        case cursor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.items = (try? c.decodeIfPresent([QipaoBlockItem].self, forKey: .userArtistList))
            ?? (try? c.decodeIfPresent([QipaoBlockItem].self, forKey: .items))
            ?? (try? c.decodeIfPresent([QipaoBlockItem].self, forKey: .blockList))
            ?? []
        let parsedCursor = QipaoFlexibleDecode.string(from: c, forKey: .nextCursor)
            ?? QipaoFlexibleDecode.string(from: c, forKey: .cursor)
            ?? ""
        self.nextCursor = parsedCursor
        self.hasMore = QipaoFlexibleDecode.bool(from: c, forKey: .hasMore)
            ?? (!parsedCursor.isEmpty && !self.items.isEmpty)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(statusInfo, forKey: .statusInfo)
        try c.encode(items, forKey: .userArtistList)
        try c.encode(hasMore, forKey: .hasMore)
        try c.encode(nextCursor, forKey: .nextCursor)
    }
}

/// Official Qipao cloud privacy settings (`GET /luna/pc/me/privacy/setting` & `POST /luna/pc/user/me/privacy/setting`).
public struct QipaoPrivacySetting: Codable, Equatable, Sendable {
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
        self.followInfoVisibility = QipaoFlexibleDecode.int(from: c, forKey: .followInfoVisibility) ?? 0
        self.myFavoriteVisibility = QipaoFlexibleDecode.int(from: c, forKey: .myFavoriteVisibility) ?? 0
        self.musicWallVisibility = QipaoFlexibleDecode.int(from: c, forKey: .musicWallVisibility) ?? 0
        self.syncVideoToLuna = QipaoFlexibleDecode.int(from: c, forKey: .syncVideoToLuna) ?? 2
        self.playlistAlbumVisibility = QipaoFlexibleDecode.int(from: c, forKey: .playlistAlbumVisibility) ?? 2
        self.createdPlaylistVisibility = QipaoFlexibleDecode.int(from: c, forKey: .createdPlaylistVisibility) ?? 0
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

public struct QipaoPrivacySettingResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var privacySetting: QipaoPrivacySetting?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
        case privacySetting = "privacy_setting"
    }
}

/// Official Qipao `听歌排行` (`GET /luna/me/music_wall`) response with top ranked songs, genre tags, and optional listen duration.
public struct QipaoMusicWallResponse: Sendable {
    public var tracks: [QipaoTrack]
    public var tags: [String]
    public var visibility: Int?
    public var listenDurationSeconds: Int?

    public init(
        tracks: [QipaoTrack] = [],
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

extension QipaoMusicWallResponse: Decodable {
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
            if let v = try? c.decode(String.self, forKey: .tag) {
                self.name = v
            } else if let v = try? c.decode(String.self, forKey: .name) {
                self.name = v
            } else if let v = try? c.decode(String.self, forKey: .text) {
                self.name = v
            } else {
                self.name = try? c.decode(String.self, forKey: .tagName)
            }
        }
    }

    private struct TrackEntryWrapper: Decodable {
        var track: QipaoTrack?

        enum CodingKeys: String, CodingKey {
            case track
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let nested = try? c.decodeIfPresent(QipaoTrack.self, forKey: .track), !nested.id.isEmpty {
                self.track = nested
                return
            }
            if let direct = try? QipaoTrack(from: decoder), !direct.id.isEmpty {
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
            self.duration = QipaoFlexibleDecode.int(from: c, forKey: .duration)
            self.totalDuration = QipaoFlexibleDecode.int(from: c, forKey: .totalDuration)
            self.listenDuration = QipaoFlexibleDecode.int(from: c, forKey: .listenDuration)
            self.yearDuration = QipaoFlexibleDecode.int(from: c, forKey: .yearDuration)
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
        self.visibility = QipaoFlexibleDecode.int(from: c, forKey: .visibility)

        if let direct = QipaoFlexibleDecode.int(from: c, forKey: .listenDuration)
            ?? QipaoFlexibleDecode.int(from: c, forKey: .totalListenDuration),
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
public struct QipaoPublicUserInfoResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
    public var userInfo: QipaoUserProfile?
    public var userStats: QipaoUserStats?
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
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
        self.userInfo = (try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .userInfo))
            ?? (try? c.decodeIfPresent(QipaoUserProfile.self, forKey: .user))
        self.userStats = (try? c.decodeIfPresent(QipaoUserStats.self, forKey: .userStats))
            ?? (try? c.decodeIfPresent(QipaoUserStats.self, forKey: .stats))
        if let explicit = QipaoFlexibleDecode.bool(from: c, forKey: .isFollowing) {
            self.isFollowing = explicit
        } else if let status = QipaoFlexibleDecode.int(from: c, forKey: .followStatus) {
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
public struct QipaoShareInfoResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?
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
        self.statusInfo = try? c.decodeIfPresent(QipaoStatusInfo.self, forKey: .statusInfo)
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

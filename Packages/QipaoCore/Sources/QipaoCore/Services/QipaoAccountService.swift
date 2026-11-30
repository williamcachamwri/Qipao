import Foundation
import Support

/// 账号资料、会员订阅、隐私设置与播放历史接口服务
public final class QipaoAccountService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// 获取当前登录用户的个人资料与曲库统计概览
    public func getMyInfo() async throws -> QipaoMyInfoResponse {
        try await client.get("/luna/pc/me")
    }

    /// 获取累计与本周听歌时长及好友周榜数据
    public func getMyListenStats() async throws -> QipaoMyListenStatsResponse {
        try await client.postDictionary("/luna/me/listen_stats", body: [:])
    }

    /// 为好友周榜上的听歌时长记录点赞或取消点赞
    public func setFriendListenDurationLiked(userID: String, liked: Bool = true) async throws {
        guard !userID.isEmpty else { return }
        let body: [String: Any] = [
            "to_user_id": userID,
            "user_id": userID,
            "action_type": liked ? 1 : 2
        ]
        _ = try await client.postDictionary("/luna/user/listen_duration/like", body: body) as QipaoEmptyResponse
    }

    /// 创建官方云端好友一起听房间并返回分享链接与房间状态
    public func createListenTogetherRoomFull(
        trackID: String?,
        mediaType: String = "track"
    ) async -> QipaoListenTogetherRoom? {
        struct WireResponse: Decodable {
            struct MemberEntry: Decodable {
                var userBrief: QipaoUserProfile?
                enum CodingKeys: String, CodingKey { case userBrief = "user_brief" }
            }
            struct MembersBox: Decodable {
                var members: [MemberEntry]?
            }
            struct RoomPayload: Decodable {
                var roomID: String?
                var id: String?
                var convID: String?
                var creatorUID: String?
                var createdAtMs: Int64?
                var status: Int?
                var members: MembersBox?
                enum CodingKeys: String, CodingKey {
                    case roomID = "room_id"
                    case id
                    case convID = "conv_id"
                    case creatorUID = "creator_uid"
                    case createdAtMs = "created_at_ms"
                    case status
                    case members
                }
            }
            struct SharePayload: Decodable {
                var shareTitle: String?
                var shareDesc: String?
                var shareLink: String?
                enum CodingKeys: String, CodingKey {
                    case shareTitle = "share_title"
                    case shareDesc = "share_desc"
                    case shareLink = "share_link"
                }
            }
            var room: RoomPayload?
            var shareInfo: SharePayload?
            enum CodingKeys: String, CodingKey {
                case room
                case shareInfo = "share_info"
            }
        }

        var body: [String: Any] = ["room_type": 1]
        if let trackID, !trackID.isEmpty, !trackID.hasPrefix("local:"), !trackID.hasPrefix("aicreate_") {
            // 一起听建房接口仅接受音频单曲实体，视频播放时省略初始曲目字段
            let isAudioTrack = (mediaType != "ugc_video" && mediaType != "mv" && mediaType != "video")
            if isAudioTrack {
                body["media"] = ["id": trackID, "type": "track"]
            }
        }
        guard let resp: WireResponse = try? await client.postDictionary("/luna/social/mate/room/create", body: body),
              let rid = resp.room?.roomID ?? resp.room?.id,
              !rid.isEmpty else {
            return nil
        }
        let members = (resp.room?.members?.members ?? []).compactMap(\.userBrief)
        return QipaoListenTogetherRoom(
            roomID: rid,
            convID: resp.room?.convID,
            creatorUID: resp.room?.creatorUID,
            createdAtMs: resp.room?.createdAtMs,
            status: resp.room?.status ?? 1,
            members: members,
            shareTitle: resp.shareInfo?.shareTitle,
            shareDesc: resp.shareInfo?.shareDesc,
            shareLink: resp.shareInfo?.shareLink
        )
    }

    public func createListenTogetherRoom(trackID: String, mediaType: String = "track") async -> String? {
        await createListenTogetherRoomFull(trackID: trackID, mediaType: mediaType)?.roomID
    }

    /// 轮询指定一起听房间的在线成员与当前曲目状态
    public func getListenTogetherRoomInfo(roomID: String) async -> QipaoListenTogetherRoom? {
        guard !roomID.isEmpty else { return nil }
        struct InfoResp: Decodable {
            struct MemberEntry: Decodable {
                var userBrief: QipaoUserProfile?
                enum CodingKeys: String, CodingKey { case userBrief = "user_brief" }
            }
            struct MembersBox: Decodable {
                var members: [MemberEntry]?
            }
            struct RoomPayload: Decodable {
                var roomID: String?
                var convID: String?
                var creatorUID: String?
                var createdAtMs: Int64?
                var status: Int?
                var members: MembersBox?
                enum CodingKeys: String, CodingKey {
                    case roomID = "room_id"
                    case convID = "conv_id"
                    case creatorUID = "creator_uid"
                    case createdAtMs = "created_at_ms"
                    case status
                    case members
                }
            }
            var room: RoomPayload?
        }
        guard let resp: InfoResp = try? await client.postDictionary(
            "/luna/social/mate/room/info",
            body: ["room_id": roomID, "pack_members": true]
        ), let r = resp.room else {
            return nil
        }
        let members = (r.members?.members ?? []).compactMap(\.userBrief)
        return QipaoListenTogetherRoom(
            roomID: r.roomID ?? roomID,
            convID: r.convID,
            creatorUID: r.creatorUID,
            createdAtMs: r.createdAtMs,
            status: r.status ?? 1,
            members: members
        )
    }

    /// 查询当前账号的会员等级与商业权益详情
    public func getCommerceInfo() async throws -> QipaoCommerceInfoResponse {
        try await client.postDictionary(
            "/luna/pc/commerce/v2/commerce_info",
            body: [
                "includes": ["membership", "benefit_base"]
            ]
        )
    }

    /// 拉取云端账号最近播放的歌曲与视频列表
    public func getRecentlyPlayed(cursor: String = "", count: Int = 200) async throws -> QipaoRecentMediaResponse {
        try await client.get(
            "/luna/pc/me/recently-played-media",
            query: [
                "cursor": cursor,
                "count": String(count),
                "media_type": "",
                "scene": ""
            ]
        )
    }

    /// 拉取当前登录用户收藏的歌单、专辑与关注歌手混合列表
    public func getMyMixedCollections(cursor: String = "", count: Int = 200) async throws -> QipaoMixedCollectionsResponse {
        try await client.get(
            "/luna/pc/me/collection/mixed",
            query: [
                "cursor": cursor,
                "count": String(count)
            ],
            extraQueryItems: [
                URLQueryItem(name: "item_types", value: "album"),
                URLQueryItem(name: "item_types", value: "playlist"),
                URLQueryItem(name: "item_types", value: "artist")
            ]
        )
    }

    /// 获取指定汽水用户的公开个人主页资料与统计信息
    public func getUserInfo(userID: String) async throws -> QipaoPublicUserInfoResponse {
        if let primary: QipaoPublicUserInfoResponse = try? await client.get(
            "/luna/users/\(userID)",
            query: ["user_id": userID]
        ) {
            return primary
        }
        return try await client.get(
            "/luna/pc/users/\(userID)",
            query: ["user_id": userID]
        )
    }

    /// 获取指定汽水用户公开创建的歌单列表
    public func getUserPlaylists(userID: String, cursor: String = "0", count: Int = 60) async throws -> [QipaoPlaylist] {
        let resp: QipaoMyPlaylistsResponse = try await client.get(
            "/luna/pc/user/playlist",
            query: [
                "user_id": userID,
                "cursor": cursor,
                "count": String(count),
                "scene": "1"
            ]
        )
        return resp.playlists ?? []
    }

    /// 获取指定汽水用户公开收藏的歌单、专辑与歌手列表
    public func getUserMixedCollections(userID: String, cursor: String = "", count: Int = 100) async throws -> QipaoMixedCollectionsResponse {
        try await client.get(
            "/luna/pc/user/collection/mixed",
            query: [
                "user_id": userID,
                "cursor": cursor,
                "count": String(count)
            ],
            extraQueryItems: [
                URLQueryItem(name: "item_types", value: "playlist"),
                URLQueryItem(name: "item_types", value: "album"),
                URLQueryItem(name: "item_types", value: "artist")
            ]
        )
    }

    /// 关注或取消关注指定汽水用户
    public func setUserFollowed(userID: String, followed: Bool) async throws {
        let path = followed ? "/luna/pc/me/follow" : "/luna/pc/me/unfollow"
        _ = try await client.postDictionary(path, body: ["user_id": userID]) as QipaoEmptyResponse
    }

    /// 从云端播放历史中批量移除指定歌曲或视频记录
    public func deleteRecentlyPlayed(items: [(id: String, type: String)]) async throws {
        guard !items.isEmpty else { return }
        let media = items.map { item in
            ["id": item.id, "type": QipaoCatalogService.wireMediaType(item.type)]
        }
        _ = try await client.postDictionary(
            "/luna/pc/me/recently-played-media/delete",
            body: ["media": media]
        ) as QipaoEmptyResponse
    }

    /// 分页获取指定用户的关注歌手与用户列表（支持汽水与抖音双来源）
    public func getFollowingList(
        userID: String,
        cursor: String = "",
        count: Int = 50,
        scene: Int = 2
    ) async throws -> QipaoFollowListResponse {
        let query = [
            "user_id": userID,
            "cursor": cursor,
            "count": String(count),
            "scene": String(scene)
        ]
        if let primary: QipaoFollowListResponse = try? await client.get(
            "/luna/users/\(userID)/following",
            query: query
        ) {
            return primary
        }
        return try await client.get(
            "/luna/pc/users/\(userID)/following",
            query: query
        )
    }

    /// 分页获取指定用户的粉丝列表（支持汽水与抖音双来源）
    public func getFollowerList(
        userID: String,
        cursor: String = "",
        count: Int = 50,
        scene: Int = 2
    ) async throws -> QipaoFollowListResponse {
        let query = [
            "user_id": userID,
            "cursor": cursor,
            "count": String(count),
            "scene": String(scene)
        ]
        if let primary: QipaoFollowListResponse = try? await client.get(
            "/luna/users/\(userID)/follower",
            query: query
        ) {
            return primary
        }
        return try await client.get(
            "/luna/pc/users/\(userID)/follower",
            query: query
        )
    }

    /// 向云端账号上报单曲或视频播放记录
    public func appendRecentlyPlayed(trackID: String, mediaType: String = "track") async throws {
        let normalizedType = QipaoCatalogService.wireMediaType(mediaType)
        let body: [String: Any] = [
            "media": [
                ["id": trackID, "type": normalizedType]
            ]
        ]
        _ = try await client.postDictionary("/luna/pc/me/recently-played-media", body: body) as QipaoEmptyResponse
    }

    /// 获取登录用户的音乐墙听歌排行、口味标签与累计时长
    public func getMusicWall() async throws -> QipaoMusicWallResponse {
        try await client.get("/luna/me/music_wall")
    }

    /// 分页获取当前账号已拉黑的用户与歌手列表
    public func getBlockUserList(cursor: String = "", count: Int = 50) async throws -> QipaoBlockListResponse {
        let query = [
            "cursor": cursor,
            "count": String(count)
        ]
        if let mobile: QipaoBlockListResponse = try? await client.get("/luna/me/block/list", query: query) {
            return mobile
        }
        return try await client.get("/luna/pc/me/block/list", query: query)
    }

    /// 将指定用户或歌手加入或移出云端黑名单
    public func setBlocked(id: String, itemType: String = "user", blocked: Bool) async throws {
        guard !id.isEmpty else { return }
        let path = blocked ? "/luna/me/block_v2" : "/luna/me/block_v2/cancel"
        let wireItemType = (itemType.lowercased() == "artist") ? "artist" : "user"
        let body: [String: Any] = [
            "block_items": [
                [
                    "id": id,
                    "item_type": wireItemType
                ]
            ]
        ]
        _ = try await client.postDictionary(path, body: body) as QipaoEmptyResponse
    }

    /// 分页获取当前用户发布或同步的音乐视频列表
    public func getMyVideoList(cursor: String = "0", count: Int = 30) async throws -> QipaoMyVideoListResponse {
        try await client.get(
            "/luna/me/video_list",
            query: [
                "cursor": cursor.isEmpty ? "0" : cursor,
                "count": String(max(1, count))
            ]
        )
    }

    /// 查询会员到期时间、剩余无损下载额度与每日免费会员领取状态
    public func fetchFreeVIPStatus() async throws -> QipaoFreeVIPStatus {
        struct WireResp: Decodable {
            struct DownloadEnt: Decodable {
                var remaining: Int?
                var total: Int?
                enum CodingKeys: String, CodingKey {
                    case remaining = "remaining_download_quota"
                    case total = "total_download_quota"
                }
            }
            struct SubsInfo: Decodable {
                var expireDate: String?
                var isVIP: Bool?
                var vipStage: String?
                var autoRenew: Bool?
                var downloadEntitlement: DownloadEnt?
                enum CodingKeys: String, CodingKey {
                    case expireDate = "expire_date"
                    case isVIP = "is_vip"
                    case vipStage = "vip_stage"
                    case autoRenew = "auto_renew_status"
                    case downloadEntitlement = "download_entitlement"
                }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    self.expireDate = QipaoFlexibleDecode.string(from: c, forKey: .expireDate)
                    self.isVIP = QipaoFlexibleDecode.bool(from: c, forKey: .isVIP)
                    self.vipStage = try? c.decodeIfPresent(String.self, forKey: .vipStage)
                    self.autoRenew = QipaoFlexibleDecode.bool(from: c, forKey: .autoRenew)
                    self.downloadEntitlement = try? c.decodeIfPresent(DownloadEnt.self, forKey: .downloadEntitlement)
                }
            }
            struct RedeemInfo: Decodable {
                var redeemStatus: Int?
                var succText: String?
                var failText: String?
                enum CodingKeys: String, CodingKey {
                    case redeemStatus = "redeem_status"
                    case succText = "redeem_succ_text"
                    case failText = "redeem_fail_text"
                }
            }
            struct ActivityDetail: Decodable {
                var totalDays: Int?
                enum CodingKeys: String, CodingKey {
                    case totalDays = "total_redeem_days"
                }
            }
            var subsInfo: SubsInfo?
            var redeemInfo: RedeemInfo?
            var activityDetail: ActivityDetail?
            enum CodingKeys: String, CodingKey {
                case subsInfo = "subs_info"
                case redeemInfo = "redeem_free_vip_info"
                case activityDetail = "free_vip_activity_detail"
            }
        }

        let resp: WireResp = try await client.postDictionary(
            "/luna/commerce/vip/redeem",
            body: ["first_request": true]
        )
        let expTs = resp.subsInfo?.expireDate.flatMap { Int64($0) }
        return QipaoFreeVIPStatus(
            isVIP: resp.subsInfo?.isVIP ?? false,
            vipStage: resp.subsInfo?.vipStage ?? "",
            expireTimestamp: expTs,
            autoRenew: resp.subsInfo?.autoRenew ?? false,
            remainingDownloadQuota: resp.subsInfo?.downloadEntitlement?.remaining ?? 0,
            totalDownloadQuota: resp.subsInfo?.downloadEntitlement?.total ?? 0,
            redeemStatus: resp.redeemInfo?.redeemStatus ?? 0,
            redeemSuccText: resp.redeemInfo?.succText ?? "",
            redeemFailText: resp.redeemInfo?.failText ?? "",
            totalRedeemDays: resp.activityDetail?.totalDays ?? 0
        )
    }

    /// 领取每日免费畅听会员权益并返回最新状态
    public func claimFreeDailyVIP() async throws -> (succeeded: Bool, message: String, updatedStatus: QipaoFreeVIPStatus?) {
        struct ApplyResp: Decodable {
            var applyStatus: Int?
            var toast: String?
            enum CodingKeys: String, CodingKey {
                case applyStatus = "apply_status"
                case toast
            }
        }
        let apply: ApplyResp? = try? await client.postDictionary("/luna/commerce/v2/apply_free_vip", body: [:])
        let statusAfter = try? await fetchFreeVIPStatus()
        if let toast = apply?.toast?.trimmingCharacters(in: .whitespacesAndNewlines), !toast.isEmpty {
            let ok = (apply?.applyStatus == 0 || apply?.applyStatus == 1)
            return (ok, toast, statusAfter)
        }
        if let succ = statusAfter?.redeemSuccText.trimmingCharacters(in: .whitespacesAndNewlines), !succ.isEmpty {
            return (true, succ, statusAfter)
        }
        if apply?.applyStatus == 0 || apply?.applyStatus == 1 {
            return (true, QipaoL10n.s("已领取今日免费 VIP 权益"), statusAfter)
        }
        if statusAfter?.isVIP == true {
            return (true, QipaoL10n.s("当前账号已享有 VIP 权益（今日免费额度无需重复领取）"), statusAfter)
        }
        return (false, QipaoL10n.s("当前账号暂不符合今日免费领 VIP 活动条件"), statusAfter)
    }

    /// 拉取官方会员权益说明列表
    public func fetchVIPPrivileges() async throws -> [QipaoVIPPrivilegeItem] {
        let raw = try await client.sendRaw(
            method: "POST",
            path: "/luna/commerce/v2/commerce_config",
            jsonBody: Data("{}".utf8)
        )
        guard let root = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any],
              let map = root["privilege_map"] as? [String: [String: Any]] else {
            return []
        }
        let preferredOrder = ["hi_res", "lossless", "spatial", "vip_song", "download", "sound_effect"]
        var items: [QipaoVIPPrivilegeItem] = []
        var seen = Set<String>()
        for key in preferredOrder {
            if let entry = map[key],
               let name = entry["name"] as? String, !name.isEmpty {
                let desc = (entry["desc"] as? String) ?? ""
                items.append(QipaoVIPPrivilegeItem(key: key, name: name, desc: desc))
                seen.insert(key)
            }
        }
        for (key, entry) in map.sorted(by: { $0.key < $1.key }) where !seen.contains(key) {
            if let name = entry["name"] as? String, !name.isEmpty {
                let desc = (entry["desc"] as? String) ?? ""
                items.append(QipaoVIPPrivilegeItem(key: key, name: name, desc: desc))
            }
        }
        return items
    }

    /// 读取云端个人主页与听歌动态隐私可见性开关
    public func getPrivacySetting() async throws -> QipaoPrivacySetting {
        let resp: QipaoPrivacySettingResponse = try await client.get("/luna/pc/me/privacy/setting")
        return resp.privacySetting ?? QipaoPrivacySetting()
    }

    /// 更新云端个人主页与听歌动态隐私可见性开关
    public func updatePrivacySetting(_ setting: QipaoPrivacySetting) async throws {
        let body: [String: Any] = [
            "follow_info_visibility": setting.followInfoVisibility,
            "my_favorite_visibility": setting.myFavoriteVisibility,
            "music_wall_visibility": setting.musicWallVisibility,
            "sync_video_to_luna": setting.syncVideoToLuna,
            "playlist_album_visibility": setting.playlistAlbumVisibility,
            "created_playlist_visibility": setting.createdPlaylistVisibility
        ]
        _ = try await client.postDictionary("/luna/pc/user/me/privacy/setting", body: body) as QipaoEmptyResponse
    }

    /// 更新当前登录用户的昵称、简介签名、性别或已上传头像标识
    public func updateMyProfile(
        nickname: String,
        signature: String,
        gender: String?,
        avatarURI: String? = nil
    ) async -> Bool {
        var body: [String: Any] = [
            "nickname": nickname,
            "signature": signature
        ]
        if let gender, !gender.isEmpty {
            body["gender"] = gender
        }
        if let avatarURI, !avatarURI.isEmpty {
            body["avatar_uri"] = avatarURI
        }
        let candidatePaths = [
            "/luna/me/update",
            "/luna/pc/me/update",
            "/luna/user/update"
        ]
        for path in candidatePaths {
            if let _: QipaoEmptyResponse = try? await client.postDictionary(path, body: body) {
                return true
            }
        }
        return false
    }
}

public struct QipaoEmptyResponse: Codable, Sendable {
    public var statusInfo: QipaoStatusInfo?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
    }
}

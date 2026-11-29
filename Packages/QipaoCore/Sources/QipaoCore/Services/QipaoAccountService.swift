import Foundation
import Support

/// Account, profile, subscription, and recent playback endpoints (`/luna/pc/me/*`).
public final class QipaoAccountService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/me` — returns the signed-in Qipao user profile and library statistics.
    public func getMyInfo() async throws -> QipaoMyInfoResponse {
        try await client.get("/luna/pc/me")
    }

    /// `POST /luna/me/listen_stats` (`STNetProto.GetMyListenStatsRequest`) — returns cumulative all-time and weekly listening seconds and Friend Weekly Leaderboard from Qipao's mobile stats service.
    public func getMyListenStats() async throws -> QipaoMyListenStatsResponse {
        try await client.postDictionary("/luna/me/listen_stats", body: [:])
    }

    /// `POST /luna/user/listen_duration/like` (`STNetProto.UserListenDurationActionRequest`) — likes or unlikes a friend's weekly listening duration on the leaderboard.
    public func setFriendListenDurationLiked(userID: String, liked: Bool = true) async throws {
        guard !userID.isEmpty else { return }
        let body: [String: Any] = [
            "to_user_id": userID,
            "user_id": userID,
            "action_type": liked ? 1 : 2
        ]
        _ = try await client.postDictionary("/luna/user/listen_duration/like", body: body) as QipaoEmptyResponse
    }

    /// `POST /luna/social/mate/room/create` (`STNetProto.ListenTogetherCreateRoomRequest`) — creates an official Qishui
    /// cloud `好友一起听` room (`room_type = 1`) and returns the server `room_id` + `music.douyin.com/qishui/share/mate_room` invite link.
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
            // Mate room endpoint expects track entity or omits media when starting from a video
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

    /// `POST /luna/social/mate/room/info` — polls live membership & status of an active Qishui `一起听` room.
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

    /// `POST /luna/pc/commerce/v2/commerce_info` — returns official VIP / SVIP membership entitlement.
    public func getCommerceInfo() async throws -> QipaoCommerceInfoResponse {
        try await client.postDictionary(
            "/luna/pc/commerce/v2/commerce_info",
            body: [
                "includes": ["membership", "benefit_base"]
            ]
        )
    }

    /// `GET /luna/pc/me/recently-played-media` — returns recently played songs and videos on the cloud account.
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

    /// `GET /luna/pc/me/collection/mixed` — returns playlists, albums, and artists collected by the signed-in user (`Me` page).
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

    /// `GET /luna/users/{user_id}` — fetches another Qipao user's public profile and statistics.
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

    /// `GET /luna/pc/user/playlist` — fetches public playlists created by another Qipao user.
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

    /// `GET /luna/pc/user/collection/mixed` — fetches playlists, albums, and artists collected by another Qipao user.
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

    /// `POST /luna/pc/me/follow` or `/luna/pc/me/unfollow` — follows or unfollows a Qipao user.
    public func setUserFollowed(userID: String, followed: Bool) async throws {
        let path = followed ? "/luna/pc/me/follow" : "/luna/pc/me/unfollow"
        _ = try await client.postDictionary(path, body: ["user_id": userID]) as QipaoEmptyResponse
    }

    /// `POST /luna/pc/me/recently-played-media/delete` — removes one or more tracks/videos from Qipao cloud playback history.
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

    /// `GET /luna/users/{user_id}/following` — returns followed artists and users (`FollowListSceneType`: `2` = SourceLuna 汽水音乐, `1` = SourceAweme 抖音同步).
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

    /// `GET /luna/users/{user_id}/follower` — returns followers (`FollowListSceneType`: `2` = SourceLuna 汽水音乐, `1` = SourceAweme 抖音同步).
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

    /// `POST /luna/pc/me/recently-played-media` — records a song or video play on the Qipao cloud account.
    public func appendRecentlyPlayed(trackID: String, mediaType: String = "track") async throws {
        let normalizedType = QipaoCatalogService.wireMediaType(mediaType)
        let body: [String: Any] = [
            "media": [
                ["id": trackID, "type": normalizedType]
            ]
        ]
        _ = try await client.postDictionary("/luna/pc/me/recently-played-media", body: body) as QipaoEmptyResponse
    }

    /// `GET /luna/me/music_wall` — returns the signed-in user's top ranked tracks, music taste tags, and optional listen duration.
    public func getMusicWall() async throws -> QipaoMusicWallResponse {
        try await client.get("/luna/me/music_wall")
    }

    /// `GET /luna/me/block/list` — fetches blocked users and artists (`STNetProto.GetBlockUserListResponse`).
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

    /// `POST /luna/me/block_v2` or `/luna/me/block_v2/cancel` (`STNetProto.CommitBlockV2Request`) — blocks or unblocks a user (`"user"`) or artist (`"artist"`).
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

    /// `GET /luna/me/video_list` (`STNetProto.GetMyVideoListRequest`) — fetches user-published / synced Qishui videos.
    public func getMyVideoList(cursor: String = "0", count: Int = 30) async throws -> QipaoMyVideoListResponse {
        try await client.get(
            "/luna/me/video_list",
            query: [
                "cursor": cursor.isEmpty ? "0" : cursor,
                "count": String(max(1, count))
            ]
        )
    }

    /// `POST /luna/commerce/vip/redeem` (`first_request: true`) — fetches live VIP expiry, remaining lossless download quota, and daily free VIP status.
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

    /// `POST /luna/commerce/v2/apply_free_vip` + `POST /luna/commerce/vip/redeem` — claims daily free VIP when eligible.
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

    /// `POST /luna/commerce/v2/commerce_config` — fetches official Qishui VIP privilege descriptions (`Hi-Res`, `无损`, etc.).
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

    /// `GET /luna/pc/me/privacy/setting` — reads cloud privacy visibility toggles (`SettingPrivacyMenu`).
    public func getPrivacySetting() async throws -> QipaoPrivacySetting {
        let resp: QipaoPrivacySettingResponse = try await client.get("/luna/pc/me/privacy/setting")
        return resp.privacySetting ?? QipaoPrivacySetting()
    }

    /// `POST /luna/pc/user/me/privacy/setting` — updates cloud privacy visibility toggles.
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

    /// `POST /luna/me/update` (`STNetProto.UpdateLunaUserRequestV2`) — updates signed-in user's nickname, bio/signature, gender, or ImageX avatar URI.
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

import Foundation

/// Account, profile, subscription, and recent playback endpoints (`/luna/pc/me/*`).
public final class QishuiAccountService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/me` — returns the signed-in Qishui user profile and library statistics.
    public func getMyInfo() async throws -> QishuiMyInfoResponse {
        try await client.get("/luna/pc/me")
    }

    /// `POST /luna/me/listen_stats` (`STNetProto.GetMyListenStatsRequest`) — returns cumulative all-time and weekly listening seconds and Friend Weekly Leaderboard from Qishui's mobile stats service.
    public func getMyListenStats() async throws -> QishuiMyListenStatsResponse {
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
        _ = try await client.postDictionary("/luna/user/listen_duration/like", body: body) as QishuiEmptyResponse
    }

    /// Attempts `POST /luna/social/mate/room/create` (`STNetProto` ListenTogether room creation); returns server `room_id` if issued.
    public func createListenTogetherRoom(trackID: String, mediaType: String = "track") async -> String? {
        struct RoomCreateResp: Decodable {
            struct RoomInfo: Decodable {
                var roomID: String?
                var id: String?
                enum CodingKeys: String, CodingKey {
                    case roomID = "room_id"
                    case id
                }
            }
            var roomID: String?
            var room: RoomInfo?
            var roomInfo: RoomInfo?
            enum CodingKeys: String, CodingKey {
                case roomID = "room_id"
                case room
                case roomInfo = "room_info"
            }
        }
        let normalizedType = (mediaType == "ugc_video" || mediaType == "mv" || mediaType == "video") ? "video" : "track"
        let body: [String: Any] = [
            "media": ["id": trackID, "type": normalizedType],
            "track_id": trackID
        ]
        if let resp: RoomCreateResp = try? await client.postDictionary("/luna/social/mate/room/create", body: body) {
            let id = resp.roomID ?? resp.room?.roomID ?? resp.room?.id ?? resp.roomInfo?.roomID ?? resp.roomInfo?.id
            if let id, !id.isEmpty { return id }
        }
        return nil
    }

    /// `POST /luna/pc/commerce/v2/commerce_info` — returns official VIP / SVIP membership entitlement.
    public func getCommerceInfo() async throws -> QishuiCommerceInfoResponse {
        try await client.postDictionary(
            "/luna/pc/commerce/v2/commerce_info",
            body: [
                "includes": ["membership", "benefit_base"]
            ]
        )
    }

    /// `GET /luna/pc/me/recently-played-media` — returns recently played songs and videos on the cloud account.
    public func getRecentlyPlayed(cursor: String = "", count: Int = 200) async throws -> QishuiRecentMediaResponse {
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
    public func getMyMixedCollections(cursor: String = "", count: Int = 200) async throws -> QishuiMixedCollectionsResponse {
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

    /// `GET /luna/users/{user_id}` — fetches another Qishui user's public profile and statistics.
    public func getUserInfo(userID: String) async throws -> QishuiPublicUserInfoResponse {
        if let primary: QishuiPublicUserInfoResponse = try? await client.get(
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

    /// `GET /luna/pc/user/playlist` — fetches public playlists created by another Qishui user.
    public func getUserPlaylists(userID: String, cursor: String = "0", count: Int = 60) async throws -> [QishuiPlaylist] {
        let resp: QishuiMyPlaylistsResponse = try await client.get(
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

    /// `GET /luna/pc/user/collection/mixed` — fetches playlists, albums, and artists collected by another Qishui user.
    public func getUserMixedCollections(userID: String, cursor: String = "", count: Int = 100) async throws -> QishuiMixedCollectionsResponse {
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

    /// `POST /luna/pc/me/follow` or `/luna/pc/me/unfollow` — follows or unfollows a Qishui user.
    public func setUserFollowed(userID: String, followed: Bool) async throws {
        let path = followed ? "/luna/pc/me/follow" : "/luna/pc/me/unfollow"
        _ = try await client.postDictionary(path, body: ["user_id": userID]) as QishuiEmptyResponse
    }

    /// `POST /luna/pc/me/recently-played-media/delete` — removes one or more tracks/videos from Qishui cloud playback history.
    public func deleteRecentlyPlayed(items: [(id: String, type: String)]) async throws {
        guard !items.isEmpty else { return }
        let media = items.map { item in
            let normalizedType = (item.type == "ugc_video" || item.type == "mv" || item.type == "video") ? "video" : "track"
            return ["id": item.id, "type": normalizedType]
        }
        _ = try await client.postDictionary(
            "/luna/pc/me/recently-played-media/delete",
            body: ["media": media]
        ) as QishuiEmptyResponse
    }

    /// `GET /luna/users/{user_id}/following` — returns followed artists and users (`FollowListSceneType`: `2` = SourceLuna 汽水音乐, `1` = SourceAweme 抖音同步).
    public func getFollowingList(
        userID: String,
        cursor: String = "",
        count: Int = 50,
        scene: Int = 2
    ) async throws -> QishuiFollowListResponse {
        let query = [
            "user_id": userID,
            "cursor": cursor,
            "count": String(count),
            "scene": String(scene)
        ]
        if let primary: QishuiFollowListResponse = try? await client.get(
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
    ) async throws -> QishuiFollowListResponse {
        let query = [
            "user_id": userID,
            "cursor": cursor,
            "count": String(count),
            "scene": String(scene)
        ]
        if let primary: QishuiFollowListResponse = try? await client.get(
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

    /// `POST /luna/pc/me/recently-played-media` — records a song or video play on the Qishui cloud account.
    public func appendRecentlyPlayed(trackID: String, mediaType: String = "track") async throws {
        let normalizedType = (mediaType == "ugc_video" || mediaType == "mv" || mediaType == "video") ? "video" : "track"
        let body: [String: Any] = [
            "media": [
                ["id": trackID, "type": normalizedType]
            ]
        ]
        _ = try await client.postDictionary("/luna/pc/me/recently-played-media", body: body) as QishuiEmptyResponse
    }

    /// `GET /luna/me/music_wall` — returns the signed-in user's top ranked tracks, music taste tags, and optional listen duration.
    public func getMusicWall() async throws -> QishuiMusicWallResponse {
        try await client.get("/luna/me/music_wall")
    }

    /// `GET /luna/pc/me/block/list` — fetches blocked users and artists (`GetBlockUserList`).
    public func getBlockUserList(cursor: String = "", count: Int = 50) async throws -> QishuiBlockListResponse {
        try await client.get(
            "/luna/pc/me/block/list",
            query: [
                "cursor": cursor,
                "count": String(count)
            ]
        )
    }

    /// `POST /luna/pc/me/block_v2` or `/luna/pc/me/block_v2/cancel` — blocks or unblocks a user or artist (`CommitBlockV2` / `CancelBlockV2`).
    public func setBlocked(id: String, itemType: String = "user", blocked: Bool) async throws {
        guard !id.isEmpty else { return }
        let path = blocked ? "/luna/pc/me/block_v2" : "/luna/pc/me/block_v2/cancel"
        let normalizedType = itemType == "artist" ? "artist" : "user"
        let body: [String: Any] = [
            "block_items": [
                [
                    "id": id,
                    "item_type": normalizedType
                ]
            ]
        ]
        _ = try await client.postDictionary(path, body: body) as QishuiEmptyResponse
    }

    /// `GET /luna/pc/me/privacy/setting` — reads cloud privacy visibility toggles (`SettingPrivacyMenu`).
    public func getPrivacySetting() async throws -> QishuiPrivacySetting {
        let resp: QishuiPrivacySettingResponse = try await client.get("/luna/pc/me/privacy/setting")
        return resp.privacySetting ?? QishuiPrivacySetting()
    }

    /// `POST /luna/pc/user/me/privacy/setting` — updates cloud privacy visibility toggles.
    public func updatePrivacySetting(_ setting: QishuiPrivacySetting) async throws {
        let body: [String: Any] = [
            "follow_info_visibility": setting.followInfoVisibility,
            "my_favorite_visibility": setting.myFavoriteVisibility,
            "music_wall_visibility": setting.musicWallVisibility,
            "sync_video_to_luna": setting.syncVideoToLuna,
            "playlist_album_visibility": setting.playlistAlbumVisibility,
            "created_playlist_visibility": setting.createdPlaylistVisibility
        ]
        _ = try await client.postDictionary("/luna/pc/user/me/privacy/setting", body: body) as QishuiEmptyResponse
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
            if let _: QishuiEmptyResponse = try? await client.postDictionary(path, body: body) {
                return true
            }
        }
        return false
    }
}

public struct QishuiEmptyResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
    }
}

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

    /// `GET /luna/pc/users/{user_id}` — fetches another Qishui user's public profile and statistics.
    public func getUserInfo(userID: String) async throws -> QishuiPublicUserInfoResponse {
        try await client.get(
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

    /// `GET /luna/pc/users/{user_id}/following` — returns followed artists and users (`scene = 1` Luna).
    public func getFollowingList(userID: String, cursor: String = "", count: Int = 50) async throws -> QishuiFollowListResponse {
        try await client.get(
            "/luna/pc/users/\(userID)/following",
            query: [
                "cursor": cursor,
                "count": String(count),
                "scene": "1"
            ]
        )
    }

    /// `GET /luna/pc/users/{user_id}/follower` — returns followers (`scene = 1` Luna).
    public func getFollowerList(userID: String, cursor: String = "", count: Int = 50) async throws -> QishuiFollowListResponse {
        try await client.get(
            "/luna/pc/users/\(userID)/follower",
            query: [
                "cursor": cursor,
                "count": String(count),
                "scene": "1"
            ]
        )
    }

    /// `POST /luna/pc/me/recently-played-media` — records a song or video play on the Qishui cloud account.
    public func appendRecentlyPlayed(trackID: String, mediaType: String = "track") async throws {
        let normalizedType = (mediaType == "ugc_video" || mediaType == "mv") ? "video" : "track"
        let body: [String: Any] = [
            "media": [
                ["id": trackID, "type": normalizedType]
            ]
        ]
        _ = try await client.postDictionary("/luna/pc/me/recently-played-media", body: body) as QishuiEmptyResponse
    }
}

public struct QishuiEmptyResponse: Codable, Sendable {
    public var statusInfo: QishuiStatusInfo?

    enum CodingKeys: String, CodingKey {
        case statusInfo = "status_info"
    }
}

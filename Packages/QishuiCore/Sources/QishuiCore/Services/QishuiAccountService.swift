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

    /// `GET /luna/pc/me/collection/mixed` — returns playlists and albums collected by the signed-in user (`Me` page).
    public func getMyMixedCollections(cursor: String = "", count: Int = 200) async throws -> QishuiMixedCollectionsResponse {
        try await client.get(
            "/luna/pc/me/collection/mixed",
            query: [
                "cursor": cursor,
                "count": String(count)
            ],
            extraQueryItems: [
                URLQueryItem(name: "item_types", value: "album"),
                URLQueryItem(name: "item_types", value: "playlist")
            ]
        )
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

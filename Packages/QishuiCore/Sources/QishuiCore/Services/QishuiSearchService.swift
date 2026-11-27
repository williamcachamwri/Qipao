import Foundation

/// Live search autocomplete (`Sug`) and multi-entity catalog search (`Search`).
public final class QishuiSearchService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/sug` — returns live autocomplete suggestions as the user types.
    public func suggest(query: String) async throws -> [QishuiSugItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let resp: QishuiSugResponse = try await client.get(
            "/luna/pc/sug",
            query: ["q": trimmed]
        )
        return resp.sugs ?? []
    }

    /// `GET /luna/pc/search/{search_type}` — searches all, tracks, playlists, albums, or artists.
    public func search(
        query: String,
        type: QishuiSearchType = .track,
        cursor: String = "0",
        method: String = "input",
        searchID: String = UUID().uuidString
    ) async throws -> QishuiSearchResponse {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return QishuiSearchResponse(statusInfo: nil, resultGroups: [])
        }
        return try await client.get(
            "/luna/pc/search/\(type.rawValue)",
            query: [
                "q": trimmed,
                "cursor": cursor,
                "search_method": method,
                "search_id": searchID,
                "debug_params": "",
                "from_search_id": "",
                "search_scene": ""
            ]
        )
    }
}

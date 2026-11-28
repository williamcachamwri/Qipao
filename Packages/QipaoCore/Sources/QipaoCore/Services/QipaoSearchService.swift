import Foundation

/// Live search autocomplete (`Sug`) and multi-entity catalog search (`Search`).
public final class QipaoSearchService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/sug` — returns live autocomplete suggestions as the user types.
    public func suggest(query: String) async throws -> [QipaoSugItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let resp: QipaoSugResponse = try await client.get(
            "/luna/pc/sug",
            query: ["q": trimmed]
        )
        return resp.sugs ?? []
    }

    /// `GET /luna/pc/search/{search_type}` — searches all, tracks, playlists, albums, or artists.
    public func search(
        query: String,
        type: QipaoSearchType = .track,
        cursor: String = "0",
        method: String = "input",
        searchID: String = UUID().uuidString
    ) async throws -> QipaoSearchResponse {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return QipaoSearchResponse(statusInfo: nil, resultGroups: [])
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

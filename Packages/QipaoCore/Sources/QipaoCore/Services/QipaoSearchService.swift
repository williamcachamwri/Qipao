import Foundation
import Support

/// Live search autocomplete (`Sug`), multi-entity catalog search (`Search`), and `#话题` Hashtag search.
public final class QipaoSearchService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    public static func cleanHashtagToken(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet(charactersIn: "#＃").union(.whitespacesAndNewlines))
    }

    /// `GET /luna/pc/sug` — returns live autocomplete suggestions as the user types.
    public func suggest(query: String) async throws -> [QipaoSugItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lookup = Self.cleanHashtagToken(trimmed)
        guard !lookup.isEmpty else { return [] }
        let resp: QipaoSugResponse = try await client.get(
            "/luna/pc/sug",
            query: ["q": lookup]
        )
        var sugs = resp.sugs ?? []
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("＃") {
            let hashItem = QipaoSugItem(
                suggestion: "#\(lookup)",
                contentType: "hashtag",
                groupID: nil
            )
            if !sugs.contains(where: { $0.suggestion.caseInsensitiveCompare(hashItem.suggestion) == .orderedSame }) {
                sugs.insert(hashItem, at: 0)
            }
        }
        return sugs
    }

    /// `GET /luna/pc/search/{search_type}` — searches all, tracks, playlists, albums, artists, or `#hashtag` topics.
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
        // `/luna/pc/search/hashtag` returns 1000004 on Qishui's backend; route `.hashtag` via `/luna/pc/search/all` with `#` prefix.
        let endpointScope = (type == .hashtag) ? QipaoSearchType.all.rawValue : type.rawValue
        let effectiveQuery: String = {
            if type == .hashtag {
                let clean = Self.cleanHashtagToken(trimmed)
                return clean.isEmpty ? trimmed : "#\(clean)"
            }
            return trimmed
        }()
        return try await client.get(
            "/luna/pc/search/\(endpointScope)",
            query: [
                "q": effectiveQuery,
                "cursor": cursor,
                "search_method": method,
                "search_id": searchID,
                "debug_params": "",
                "from_search_id": "",
                "search_scene": ""
            ]
        )
    }

    /// Searches both official Qishui `#话题` community topics (`/luna/hashtag/recommend`) and Douyin/Qishui `#hashtag`
    /// music & video content (`/luna/pc/search/all?q=#<tag>` + live video `#tag` extraction).
    public func searchHashtags(
        query: String,
        recommended: [QipaoHashtagInfo] = [],
        extraVideoPool: [QipaoTrack] = [],
        searchID: String = UUID().uuidString
    ) async throws -> (hashtags: [QipaoHashtagSearchResult], tracks: [QipaoTrack], playlists: [QipaoPlaylist]) {
        let clean = Self.cleanHashtagToken(query)
        guard !clean.isEmpty else {
            let defaults = recommended.map { info in
                QipaoHashtagSearchResult(
                    hashtagID: info.id,
                    cleanTitle: info.text,
                    subtitle: info.description ?? info.prompt,
                    coverURL: nil,
                    viewCount: info.viewCount ?? 0,
                    actCount: info.actCount ?? 0,
                    matchCount: 0,
                    isOfficialTopic: true
                )
            }
            return (defaults, [], [])
        }

        async let recsTask: [QipaoHashtagInfo] = {
            if !recommended.isEmpty { return recommended }
            let resp: QipaoHashtagRecommendResponse? = try? await client.get("/luna/hashtag/recommend")
            return resp?.recommendHashtags ?? []
        }()
        async let allRespTask = try? search(
            query: "#\(clean)",
            type: .hashtag,
            cursor: "0",
            searchID: searchID
        )
        async let videoTabTask: QipaoFeedSongTabResponse? = extraVideoPool.isEmpty
            ? (try? await client.postDictionary("/luna/feed/video-tab", body: ["count": 12, "full_media": true]))
            : nil

        let (allRecommended, searchResp, videoTabResp) = await (recsTask, allRespTask, videoTabTask)
        let searchedTracks = searchResp?.tracks ?? []
        let searchedPlaylists = searchResp?.playlists ?? []
        let videoCandidates = extraVideoPool + (videoTabResp?.tracks ?? [])

        // Merge any video tracks whose title, artist, or `#hashtags` match `clean`
        var trackSeen = Set(searchedTracks.map(\.id))
        var combinedTracks = searchedTracks
        for v in videoCandidates where !v.id.isEmpty {
            let matchesVideo = v.name.localizedCaseInsensitiveContains(clean)
                || (v.rawDescription?.localizedCaseInsensitiveContains(clean) == true)
                || v.extractedHashtags.contains(where: { $0.localizedCaseInsensitiveContains(clean) })
            if matchesVideo, trackSeen.insert(v.id).inserted {
                combinedTracks.insert(v, at: min(combinedTracks.count, 2))
            }
        }

        var results: [QipaoHashtagSearchResult] = []
        var seenTags = Set<String>()

        // 1. Official community `#话题` matching `clean`
        for info in allRecommended where !info.text.isEmpty {
            let cleanInfo = Self.cleanHashtagToken(info.text)
            let matches = cleanInfo.localizedCaseInsensitiveContains(clean)
                || clean.localizedCaseInsensitiveContains(cleanInfo)
                || (info.description?.localizedCaseInsensitiveContains(clean) == true)
                || (info.prompt?.localizedCaseInsensitiveContains(clean) == true)
            guard matches else { continue }
            let key = cleanInfo.lowercased()
            guard seenTags.insert(key).inserted else { continue }
            results.append(
                QipaoHashtagSearchResult(
                    hashtagID: info.id,
                    cleanTitle: cleanInfo,
                    subtitle: info.description ?? info.prompt,
                    coverURL: combinedTracks.first?.coverURL(sidePixels: 320) ?? searchedPlaylists.first?.coverURL,
                    viewCount: info.viewCount ?? 0,
                    actCount: info.actCount ?? 0,
                    matchCount: combinedTracks.count,
                    isOfficialTopic: true
                )
            )
        }

        // 2. Extracted `#hashtag` tags from matching tracks & Douyin videos
        var tagCounts: [String: (display: String, count: Int, cover: URL?, sampleTitle: String?)] = [:]
        for item in combinedTracks + videoCandidates {
            let itemMatchesQuery = item.name.localizedCaseInsensitiveContains(clean)
                || (item.rawDescription?.localizedCaseInsensitiveContains(clean) == true)
                || item.extractedHashtags.contains(where: { $0.localizedCaseInsensitiveContains(clean) })
            for rawTag in item.extractedHashtags {
                let tagClean = Self.cleanHashtagToken(rawTag)
                guard !tagClean.isEmpty else { continue }
                let tagMatches = tagClean.localizedCaseInsensitiveContains(clean)
                    || clean.localizedCaseInsensitiveContains(tagClean)
                    || itemMatchesQuery
                guard tagMatches else { continue }
                let lower = tagClean.lowercased()
                var entry = tagCounts[lower] ?? (
                    display: tagClean,
                    count: 0,
                    cover: item.coverURL(sidePixels: 320),
                    sampleTitle: item.name
                )
                entry.count += 1
                if entry.cover == nil {
                    entry.cover = item.coverURL(sidePixels: 320)
                }
                tagCounts[lower] = entry
            }
        }

        let sortedExtracted = tagCounts.values.sorted { lhs, rhs in
            let lExact = lhs.display.localizedCaseInsensitiveContains(clean)
            let rExact = rhs.display.localizedCaseInsensitiveContains(clean)
            if lExact != rExact { return lExact }
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.display < rhs.display
        }

        for entry in sortedExtracted.prefix(16) {
            let lower = entry.display.lowercased()
            guard seenTags.insert(lower).inserted else { continue }
            results.append(
                QipaoHashtagSearchResult(
                    hashtagID: nil,
                    cleanTitle: entry.display,
                    subtitle: entry.sampleTitle,
                    coverURL: entry.cover,
                    matchCount: entry.count,
                    isOfficialTopic: false
                )
            )
        }

        // 3. Ensure exact `#<clean>` topic card is always first if not already matched identically
        let exactLower = clean.lowercased()
        if let existingIdx = results.firstIndex(where: { $0.cleanTitle.lowercased() == exactLower }) {
            if existingIdx > 0 {
                let exactItem = results.remove(at: existingIdx)
                results.insert(exactItem, at: 0)
            }
        } else {
            let cover = combinedTracks.first?.coverURL(sidePixels: 320) ?? searchedPlaylists.first?.coverURL
            let sub = searchedPlaylists.first?.title ?? combinedTracks.first?.name
            results.insert(
                QipaoHashtagSearchResult(
                    hashtagID: nil,
                    cleanTitle: clean,
                    subtitle: sub,
                    coverURL: cover,
                    matchCount: combinedTracks.count + searchedPlaylists.count,
                    isOfficialTopic: false
                ),
                at: 0
            )
        }

        return (results, combinedTracks, searchedPlaylists)
    }
}

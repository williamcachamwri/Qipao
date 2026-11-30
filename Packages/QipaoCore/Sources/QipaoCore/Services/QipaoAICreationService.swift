import Foundation

/// 对齐汽水移动端 `STNetProto.GenCreationAction` 的云端创作动作枚举。
public enum QipaoAICreationAction: Int, Sendable {
    /// 全新创作（`action = 0`）。
    case create = 0
    /// 基于已有 `creation_id` 重新编辑生成（`action = 1`，需在 `creation_spec.creation_id` 中携带原作品 ID）。
    case reEdit = 1
    /// 对生成失败的作品重试生成（`action = 2`，需携带失败作品的 `creation_spec.creation_id`）。
    case retry = 2
}

/// Official Qishui Cloud AI Song Creation Studio service (`/luna/ai/creation/*`),
/// supporting config & style tags, real-time SSE lyric composition/polishing, cloud vocal song generation,
/// live progress polling, and synced library management (`list`, `get_spec`, `update`, `publish`, `delete`).
public final class QipaoAICreationService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/ai/creation/config?scene=0` — fetches official genre/vocal/mood tags and prompt limits.
    public func getConfig() async throws -> QipaoAICreationConfig {
        let resp: QipaoAICreationConfigResponse = try await client.get(
            "/luna/ai/creation/config",
            query: ["scene": "0"]
        )
        return resp.creationConfig ?? QipaoAICreationConfig()
    }

    /// `POST /luna/ai/creation/list` + `POST /luna/ai/creation/progress` — returns the user's cloud AI creations
    /// hydrated with fresh signed `preview_url`, `player_infos`, `cover_url`, and full `[verse]/[chorus]` lyrics.
    public func listCreations(
        cursor: String = "",
        count: Int = 20,
        authorName: String = "汽水 AI 创作"
    ) async throws -> (items: [QipaoAICreationItem], nextCursor: String, hasMore: Bool) {
        struct ListResponse: Decodable {
            var progressInfoList: [QipaoAICreationItem]?
            var progressInfos: [QipaoAICreationItem]?
            var hasMore: Bool?
            var cursor: String?

            enum CodingKeys: String, CodingKey {
                case progressInfoList = "progress_info_list"
                case progressInfos = "progress_infos"
                case hasMore = "has_more"
                case cursor
            }
        }

        let resp: ListResponse = try await client.postDictionary(
            "/luna/ai/creation/list",
            body: [
                "cursor": cursor,
                "count": max(1, count),
                "creation_type": 1
            ]
        )
        var baseItems = resp.progressInfoList ?? resp.progressInfos ?? []
        let ids = baseItems.map(\.creationID).filter { !$0.isEmpty }
        if !ids.isEmpty,
           let hydrated = try? await fetchProgress(creationIDs: ids, authorName: authorName),
           !hydrated.isEmpty {
            let byID = Dictionary(uniqueKeysWithValues: hydrated.map { ($0.creationID, $0) })
            baseItems = baseItems.map { item in
                byID[item.creationID] ?? item
            }
        } else {
            registerStreams(for: baseItems, authorName: authorName)
        }
        let next = resp.cursor ?? ""
        return (baseItems, next, resp.hasMore ?? false)
    }

    /// `POST /luna/ai/creation/progress` — fetches full audio stream URLs, lyrics, cover art, and generation status.
    public func fetchProgress(
        creationIDs: [String],
        authorName: String = "汽水 AI 创作"
    ) async throws -> [QipaoAICreationItem] {
        let validIDs = creationIDs.filter { !$0.isEmpty }
        guard !validIDs.isEmpty else { return [] }

        struct ProgressResponse: Decodable {
            var progressInfos: [QipaoAICreationItem]?
            var progressInfoList: [QipaoAICreationItem]?

            enum CodingKeys: String, CodingKey {
                case progressInfos = "progress_infos"
                case progressInfoList = "progress_info_list"
            }
        }

        let resp: ProgressResponse = try await client.postDictionary(
            "/luna/ai/creation/progress",
            body: ["creation_ids": validIDs]
        )
        let items = resp.progressInfos ?? resp.progressInfoList ?? []
        registerStreams(for: items, authorName: authorName)
        return items
    }

    /// `POST /luna/ai/creation/lyrics_enrich` — generates or polishes structured `[intro]/[verse]/[chorus]` lyrics via Qishui's AI Lyricist SSE endpoint.
    public func enrichLyrics(
        prompt: String,
        existingLyric: String = "",
        optimizeExisting: Bool = false
    ) async throws -> String {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLyric = existingLyric.trimmingCharacters(in: .whitespacesAndNewlines)
        let enrichType = (optimizeExisting && !trimmedLyric.isEmpty) ? 2 : 1
        let bodyData = try JSONSerialization.data(withJSONObject: [
            "prompt": trimmedPrompt,
            "lyric": trimmedLyric,
            "enrich_type": enrichType
        ])
        let rawBytes = try await client.sendRaw(
            method: "POST",
            path: "/luna/ai/creation/lyrics_enrich",
            jsonBody: bodyData
        )
        let parsed = Self.parseSSEMessageStream(rawBytes)
        if !parsed.isEmpty {
            return parsed
        }
        // Fallback if server returned plain JSON `{ "lyric": "..." }`
        if let dict = (try? JSONSerialization.jsonObject(with: rawBytes)) as? [String: Any],
           let text = (dict["lyric"] as? String) ?? (dict["message"] as? String),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw QipaoAPIError.emptyResponseBody
    }

    /// Parses Server-Sent Events (`data: {"message":"..."}`) returned by `/luna/ai/creation/lyrics_enrich`.
    public static func parseSSEMessageStream(_ data: Data) -> String {
        let rawText = String(decoding: data, as: UTF8.self)
        var assembled = ""
        for line in rawText.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let range = trimmed.range(of: "data:") else { continue }
            let jsonSlice = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard !jsonSlice.isEmpty, jsonSlice != "[DONE]",
                  let jsonData = jsonSlice.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] else {
                continue
            }
            if let chunk = obj["message"] as? String {
                assembled += chunk
            } else if let content = obj["content"] as? String {
                assembled += content
            }
        }
        return assembled.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 构造与汽水移动端 `STNetProto.GenCreationRequest.bodyParams()` 完全一致的请求体：
    /// 顶层仅保留 snake_case 键（`creation_spec`、`action`、`creation_type`），避免携带多余 camelCase 字段或将新建误传为 `reEdit(1)` 触发 `1000004`。
    public static func buildGenRequestBody(
        prompt: String,
        lyric: String = "",
        title: String = "",
        selectedTags: [String: String] = [:],
        tagCatalog: [QipaoAICreationTagGroup] = [],
        action: QipaoAICreationAction = .create,
        sourceCreationID: String? = nil
    ) -> [String: Any] {
        var tagPayload: [[String: Any]] = []
        for group in tagCatalog {
            if let chosenID = selectedTags[group.id],
               let item = group.tagItems.first(where: { $0.id == chosenID }) {
                tagPayload.append([
                    "id": group.id,
                    "text": group.text,
                    "tag_items": [
                        ["id": item.id, "text": item.text]
                    ]
                ])
            }
        }

        let trimmedCID = sourceCreationID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effectiveAction: QipaoAICreationAction = {
            if (action == .reEdit || action == .retry), trimmedCID.isEmpty {
                return .create
            }
            return action
        }()

        var spec: [String: Any] = [
            "prompt": prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            "tags": tagPayload
        ]
        if !trimmedCID.isEmpty && (effectiveAction == .reEdit || effectiveAction == .retry) {
            spec["creation_id"] = trimmedCID
        }
        let cleanLyric = lyric.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanLyric.isEmpty {
            spec["lyric"] = cleanLyric
        }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty {
            spec["title"] = cleanTitle
        }

        return [
            "creation_spec": spec,
            "action": effectiveAction.rawValue,
            "creation_type": 1
        ]
    }

    /// `POST /luna/ai/creation/gen` (`STNetProto.GenCreationRequest`) — 触发汽水云端 AI 人声编曲合成。
    public func generateSong(
        prompt: String,
        lyric: String = "",
        title: String = "",
        selectedTags: [String: String] = [:],
        tagCatalog: [QipaoAICreationTagGroup] = [],
        action: QipaoAICreationAction = .create,
        sourceCreationID: String? = nil,
        authorName: String = "汽水 AI 创作"
    ) async throws -> QipaoAICreationItem {
        struct GenResponse: Decodable {
            var statusInfo: QipaoStatusInfo?
            var progressInfo: QipaoAICreationItem?

            enum CodingKeys: String, CodingKey {
                case statusInfo = "status_info"
                case progressInfo = "progress_info"
            }
        }

        let body = Self.buildGenRequestBody(
            prompt: prompt,
            lyric: lyric,
            title: title,
            selectedTags: selectedTags,
            tagCatalog: tagCatalog,
            action: action,
            sourceCreationID: sourceCreationID
        )
        let resp: GenResponse = try await client.postDictionary("/luna/ai/creation/gen", body: body)
        guard let item = resp.progressInfo, !item.creationID.isEmpty else {
            throw QipaoAPIError.emptyResponseBody
        }
        registerStreams(for: [item], authorName: authorName)
        return item
    }

    /// `POST /luna/ai/creation/get_spec` — fetches original prompt, lyrics, and style tags of an AI creation.
    public func getCreationSpec(creationID: String) async throws -> QipaoAICreationSpecDetail? {
        struct SpecResp: Decodable {
            var creationSpec: QipaoAICreationSpecDetail?
            enum CodingKeys: String, CodingKey {
                case creationSpec = "creation_spec"
            }
        }
        let resp: SpecResp = try await client.postDictionary(
            "/luna/ai/creation/get_spec",
            body: ["creation_id": creationID]
        )
        return resp.creationSpec
    }

    /// `POST /luna/ai/creation/update` — renames a cloud AI creation.
    public func renameCreation(creationID: String, title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !creationID.isEmpty, !trimmed.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/ai/creation/update",
            body: ["creation_id": creationID, "title": trimmed]
        ) as QipaoEmptyResponse
    }

    /// `POST /luna/ai/creation/publish` — publishes a finished draft AI creation to the user's Qishui profile.
    public func publishCreation(creationID: String) async throws {
        guard !creationID.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/ai/creation/publish",
            body: ["creation_id": creationID]
        ) as QipaoEmptyResponse
    }

    /// `POST /luna/ai/creation/delete` — deletes one or more AI creations from Qishui Cloud.
    public func deleteCreations(creationIDs: [String]) async throws {
        let valid = creationIDs.filter { !$0.isEmpty }
        guard !valid.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/ai/creation/delete",
            body: ["creation_ids": valid]
        ) as QipaoEmptyResponse
    }

    public func registerStreams(for items: [QipaoAICreationItem], authorName: String = "汽水 AI 创作") {
        for item in items {
            let track = item.asPlayableTrack(fallbackAuthor: authorName)
            let preview = item.audioCreation?.previewURL.flatMap(URL.init(string:))
            let infos = item.audioCreation?.playerInfos ?? []
            let lyric = item.resolvedLyricText
            if preview != nil || !infos.isEmpty || lyric != nil {
                QipaoDirectStreamRegistry.shared.register(
                    trackID: track.id,
                    previewURL: preview,
                    playerInfos: infos,
                    plainLyrics: lyric,
                    isVideo: false,
                    trackMetadata: track
                )
            }
        }
    }
}

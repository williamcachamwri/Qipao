import Foundation

/// 云端智能歌曲创作动作类型枚举
public enum QipaoAICreationAction: Int, Sendable {
    /// 全新生成作品
    case create = 0
    /// 基于已有作品编号重新编辑生成
    case reEdit = 1
    /// 对生成失败的作品重新发起合成
    case retry = 2
}

/// 汽水云端智能歌曲创作工坊接口服务
public final class QipaoAICreationService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// 拉取官方智能创作曲风、人声、心情标签及字数上限配置
    public func getConfig() async throws -> QipaoAICreationConfig {
        let resp: QipaoAICreationConfigResponse = try await client.get(
            "/luna/ai/creation/config",
            query: ["scene": "0"]
        )
        return resp.creationConfig ?? QipaoAICreationConfig()
    }

    /// 拉取用户智能创作列表并补齐最新试听流、封面与生成进度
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

    /// 批量查询指定创作任务的音频流地址、歌词、封面与合成状态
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

    /// 通过流式事件接口生成或润色结构化主副歌歌词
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
        // 兼容服务端直接返回普通对象包裹歌词文本的回退情形
        if let dict = (try? JSONSerialization.jsonObject(with: rawBytes)) as? [String: Any],
           let text = (dict["lyric"] as? String) ?? (dict["message"] as? String),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw QipaoAPIError.emptyResponseBody
    }

    /// 解析服务端事件流载荷并拼接完整歌词文本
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

    /// 严格按下划线命名规范构造与移动端一致的云端作曲请求体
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

    /// 触发汽水云端智能人声编曲合成任务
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

    /// 查询指定智能创作作品的原始提示词、歌词与风格参数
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

    /// 修改云端智能创作作品标题
    public func renameCreation(creationID: String, title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !creationID.isEmpty, !trimmed.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/ai/creation/update",
            body: ["creation_id": creationID, "title": trimmed]
        ) as QipaoEmptyResponse
    }

    /// 将已完成的智能创作草稿正式发布至个人主页
    public func publishCreation(creationID: String) async throws {
        guard !creationID.isEmpty else { return }
        _ = try await client.postDictionary(
            "/luna/ai/creation/publish",
            body: ["creation_id": creationID]
        ) as QipaoEmptyResponse
    }

    /// 从云端批量删除一个或多个智能创作作品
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

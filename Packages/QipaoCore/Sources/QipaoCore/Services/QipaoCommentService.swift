import CryptoKit
import Foundation
import zlib

public enum QipaoImageUploadScene: Int, Sendable {
    /// 问题反馈与举报附件图片存储桶
    case feedback = 0
    /// 歌曲与视频评论配图存储桶
    case comment = 1
    /// 自定义歌单封面与用户头像存储桶
    case playlistCover = 4
}

public struct QipaoPendingCommentImage: Sendable, Identifiable {
    public let id = UUID()
    public let data: Data
    public let width: Int
    public let height: Int
    public let localPreviewURL: URL

    public init(data: Data, width: Int, height: Int, localPreviewURL: URL) {
        self.data = data
        self.width = width
        self.height = height
        self.localPreviewURL = localPreviewURL
    }
}

/// 跨边缘缓存保持评论点赞状态与新发评论一致性的线程安全持久化存储
public final class QipaoCommentDiggStore: @unchecked Sendable {
    public static let shared = QipaoCommentDiggStore()

    private static let diggDefaultsKey = "qipao.diggedCommentBaselines.v1"
    private let lock = NSLock()
    /// 记录点赞前服务端基准赞数以修正边缘节点延迟
    private var diggedBaselines: [String: Int]
    /// 按目标媒体分组暂存当前会话新发布的一级评论
    private var recentCreatedByTarget: [String: [QipaoComment]] = [:]

    private init() {
        if let raw = UserDefaults.standard.dictionary(forKey: Self.diggDefaultsKey) as? [String: Int] {
            self.diggedBaselines = raw
        } else {
            self.diggedBaselines = [:]
        }
    }

    public func isDigged(commentID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return diggedBaselines[commentID] != nil
    }

    public func setDigged(commentID: String, digged: Bool, currentCount: Int) {
        guard !commentID.isEmpty else { return }
        lock.lock()
        if digged {
            if diggedBaselines[commentID] == nil {
                diggedBaselines[commentID] = max(0, currentCount)
            }
            if diggedBaselines.count > 2_000, let dropKey = diggedBaselines.keys.first {
                diggedBaselines.removeValue(forKey: dropKey)
            }
        } else {
            diggedBaselines.removeValue(forKey: commentID)
        }
        let snapshot = diggedBaselines
        lock.unlock()
        UserDefaults.standard.set(snapshot, forKey: Self.diggDefaultsKey)
    }

    public func recordCreated(_ comment: QipaoComment, trackID: String, groupType: Int) {
        let key = "\(groupType):\(trackID)"
        lock.lock()
        var list = recentCreatedByTarget[key] ?? []
        list.removeAll { $0.id == comment.id }
        list.insert(comment, at: 0)
        recentCreatedByTarget[key] = Array(list.prefix(30))
        lock.unlock()
    }

    public func removeDeleted(commentID: String) {
        lock.lock()
        diggedBaselines.removeValue(forKey: commentID)
        for key in recentCreatedByTarget.keys {
            recentCreatedByTarget[key]?.removeAll { $0.id == commentID }
        }
        let snapshot = diggedBaselines
        lock.unlock()
        UserDefaults.standard.set(snapshot, forKey: Self.diggDefaultsKey)
    }

    public func hydrate(_ comments: [QipaoComment], trackID: String? = nil, groupType: Int? = nil, includeRecentCreated: Bool = false) -> [QipaoComment] {
        lock.lock()
        let baselines = diggedBaselines
        let createdList: [QipaoComment] = {
            guard includeRecentCreated, let trackID, let groupType else { return [] }
            return recentCreatedByTarget["\(groupType):\(trackID)"] ?? []
        }()
        lock.unlock()

        func apply(_ c: QipaoComment) -> QipaoComment {
            var copy = c
            if let base = baselines[copy.id] {
                if !copy.isDigged {
                    copy.isDigged = true
                    if copy.countDigged <= base {
                        copy.countDigged = base + 1
                    }
                }
            }
            if let replies = copy.replyComments, !replies.isEmpty {
                copy.replyComments = replies.map(apply)
            }
            return copy
        }

        var hydrated = comments.map(apply)
        if !createdList.isEmpty {
            let existingIDs = Set(hydrated.map(\.id))
            let missingOwn = createdList.filter { !existingIDs.contains($0.id) }.map(apply)
            if !missingOwn.isEmpty {
                hydrated.insert(contentsOf: missingOwn, at: 0)
            }
        }
        return hydrated
    }
}

/// 官方评论列表、楼中楼回复、点赞、发布、举报与配图上传服务
public final class QipaoCommentService: Sendable {
    public let client: QipaoHTTPClient

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
    }

    /// 将媒体实体类型映射为评论接口对应的分组编号
    public static func groupType(forMediaType mediaType: String) -> Int {
        switch mediaType.lowercased() {
        case "ugc_video": return 1
        case "mv", "video": return 2
        case "ugc_clip": return 3
        case "playlist": return 4
        default: return 0
        }
    }

    /// 分页获取曲目、视频或歌单的一级热评与最新评论列表
    public func listComments(
        trackID: String,
        groupType: Int = 0,
        cursor: String = "",
        count: Int = 20,
        sortType: Int = 0
    ) async throws -> QipaoCommentsResponse {
        var query: [String: String] = [
            "group_id": trackID,
            "group_type": String(groupType),
            "cursor": cursor,
            "count": String(count),
            "image_strategy": "2"
        ]
        if sortType > 0 {
            query["sort_type"] = String(sortType)
        }
        var resp: QipaoCommentsResponse = try await client.get("/luna/pc/comments", query: query)
        let hydrated = QipaoCommentDiggStore.shared.hydrate(
            resp.comments ?? [],
            trackID: trackID,
            groupType: groupType,
            includeRecentCreated: cursor.isEmpty || cursor == "0"
        )
        resp.comments = hydrated
        if let curCount = resp.count {
            resp.count = max(curCount, hydrated.count)
        } else if !hydrated.isEmpty {
            resp.count = hydrated.count
        }
        return resp
    }

    /// 分页获取指定一级评论下的二级楼中楼回复列表
    public func listReplies(
        commentID: String,
        trackID: String,
        groupType: Int = 0,
        cursor: String = "",
        count: Int = 20
    ) async throws -> QipaoRepliesResponse {
        var resp: QipaoRepliesResponse = try await client.get(
            "/luna/pc/comments/\(commentID)/replies",
            query: [
                "group_id": trackID,
                "group_type": String(groupType),
                "cursor": cursor,
                "count": String(count),
                "image_strategy": "2"
            ]
        )
        if let replies = resp.replyInfos {
            resp.replyInfos = QipaoCommentDiggStore.shared.hydrate(replies)
        }
        return resp
    }

    /// 对评论或回复执行点赞与取消点赞并同步本地边缘缓存基准
    public func setCommentDigged(
        trackID: String,
        groupType: Int = 0,
        commentID: String,
        replyID: String? = nil,
        serviceID: String? = nil,
        currentCount: Int = 0,
        digged: Bool
    ) async throws {
        let targetDiggID = (replyID?.isEmpty == false) ? replyID! : commentID
        var body: [String: Any] = [
            "comment_id": commentID,
            "reply_id": replyID ?? "",
            "group_id": trackID,
            "type": digged ? 1 : 3,
            "scene_name": "comment_detail"
        ]
        if groupType != 0 {
            body["group_type"] = groupType
        }
        if let serviceID, !serviceID.isEmpty, serviceID != "luna" {
            body["service_id"] = serviceID
        }
        _ = try await client.postDictionary("/luna/pc/comments/action", body: body) as QipaoEmptyResponse
        QipaoCommentDiggStore.shared.setDigged(
            commentID: targetDiggID,
            digged: digged,
            currentCount: currentCount
        )
    }

    /// 上报媒体分享计数至汽水云端
    public func reportShareCount(itemID: String, itemType: String) async {
        guard !itemID.isEmpty else { return }
        _ = try? await client.postDictionary(
            "/luna/pc/count/shared",
            body: [
                "item_id": itemID,
                "item_type": itemType
            ]
        ) as QipaoEmptyResponse
    }

    /// 轻量查询指定媒体的评论总数
    public func fetchCommentCount(trackID: String, groupType: Int = 0) async -> Int {
        guard !trackID.isEmpty, !trackID.hasPrefix("local:") else { return 0 }
        let resp = try? await listComments(trackID: trackID, groupType: groupType, cursor: "", count: 1)
        return resp?.count ?? resp?.comments?.count ?? 0
    }

    /// 发布带原生表情标注与可选配图的一级评论或回复
    public func createComment(
        trackID: String,
        groupType: Int = 0,
        text: String,
        attachedImages: [QipaoPendingCommentImage] = [],
        replyToCommentID: String? = nil,
        replyToReply: QipaoComment? = nil,
        author: QipaoUserProfile? = nil
    ) async throws -> QipaoComment? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachedImages.isEmpty else { return nil }
        let effectiveText = trimmed

        var uploadedImageDicts: [[String: Any]] = []
        var optimisticImages: [QipaoCommentImage] = []
        for pending in attachedImages {
            optimisticImages.append(QipaoCommentImage(localFileURL: pending.localPreviewURL))
            guard let uploadedURI = try await uploadImageToImageX(pending, scene: .comment),
                  !uploadedURI.isEmpty else {
                throw QipaoAPIError.businessError(code: -2, message: "图片上传失败，请检查网络后重试")
            }
            uploadedImageDicts.append([
                "uri": uploadedURI,
                "width": max(1, pending.width),
                "height": max(1, pending.height)
            ])
        }

        let segments = QipaoEmojiCatalog.shared.tokenize(effectiveText, textExtra: nil)
        var textExtraDicts: [[String: Any]] = []
        var typedExtras: [QipaoCommentTextExtra] = []
        var utf16Cursor = 0
        for seg in segments {
            switch seg {
            case .text(let str):
                utf16Cursor += str.utf16.count
            case .mention(let str, _, _):
                utf16Cursor += str.utf16.count
            case .emoji(let name, _, _):
                let token = "[\(name)]"
                let len = token.utf16.count
                let start = utf16Cursor
                let end = utf16Cursor + len
                utf16Cursor = end
                textExtraDicts.append([
                    "start": start,
                    "end": end,
                    "type": 65280,
                    "emoji_name": name
                ])
                typedExtras.append(
                    QipaoCommentTextExtra(
                        start: start,
                        end: end,
                        type: 65280,
                        emojiName: name
                    )
                )
            }
        }

        var body: [String: Any] = [
            "group_id": trackID,
            "group_type": groupType,
            "comment_type": uploadedImageDicts.isEmpty ? 0 : 1,
            "hashtags": [String](),
            "reply_id": replyToCommentID ?? "",
            "reply_to_reply_id": replyToReply?.id ?? "",
            "reply_to_user_id": replyToReply?.user?.id ?? "",
            "text": effectiveText,
            "text_extra": textExtraDicts
        ]
        if !uploadedImageDicts.isEmpty {
            body["image_list"] = uploadedImageDicts
        }
        let resp: QipaoCreateCommentResponse = try await client.postDictionary(
            "/luna/pc/comments/create",
            body: body
        )
        if var full = resp.comment {
            if (full.imageList?.isEmpty ?? true), !optimisticImages.isEmpty {
                full.imageList = optimisticImages
            }
            if replyToCommentID == nil || replyToCommentID?.isEmpty == true {
                QipaoCommentDiggStore.shared.recordCreated(full, trackID: trackID, groupType: groupType)
            }
            return full
        }
        guard let newID = resp.createdCommentID, !newID.isEmpty else {
            return nil
        }
        let built = QipaoComment(
            id: newID,
            content: effectiveText,
            countDigged: 0,
            countReply: 0,
            isDigged: false,
            serviceID: groupType == 1 ? "aweme" : "luna",
            timeCreated: Int64(Date().timeIntervalSince1970),
            canDelete: true,
            user: author,
            textExtra: typedExtras.isEmpty ? nil : typedExtras,
            imageList: optimisticImages.isEmpty ? nil : optimisticImages,
            replyTo: replyToReply
        )
        if replyToCommentID == nil || replyToCommentID?.isEmpty == true {
            QipaoCommentDiggStore.shared.recordCreated(built, trackID: trackID, groupType: groupType)
        }
        return built
    }

    /// 举报违规或垃圾评论内容
    public func reportComment(
        commentID: String,
        reasonCode: Int,
        description: String = ""
    ) async throws {
        let body: [String: Any] = [
            "content_id": commentID,
            "report_type": 2,
            "report_reason_code": reasonCode,
            "description": description,
            "image_uris": [String]()
        ]
        _ = try await client.postDictionary("/luna/pc/report", body: body) as QipaoEmptyResponse
    }

    // MARK: - 字节跳动图像云临时凭证申请与分步上传

    /// 上传原始图片字节至字节图像云并返回提交后的资源标识
    public func uploadImageData(
        _ data: Data,
        width: Int = 600,
        height: Int = 600,
        scene: QipaoImageUploadScene = .playlistCover
    ) async throws -> String? {
        let dummyURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        let item = QipaoPendingCommentImage(data: data, width: width, height: height, localPreviewURL: dummyURL)
        if let uri = try? await uploadImageToImageX(item, scene: scene), !uri.isEmpty {
            return uri
        }
        if scene != .comment {
            return try await uploadImageToImageX(item, scene: .comment)
        }
        return nil
    }

    private struct UploaderInfoResponse: Decodable {
        struct UploaderInfo: Decodable {
            struct SecurityToken: Decodable {
                var accessKeyID: String?
                var secretAccessKey: String?
                var sessionToken: String?

                enum CodingKeys: String, CodingKey {
                    case accessKeyID = "access_key_id"
                    case secretAccessKey = "secret_access_key"
                    case sessionToken = "session_token"
                }
            }
            var serviceID: String?
            var securityToken: SecurityToken?

            enum CodingKeys: String, CodingKey {
                case serviceID = "service_id"
                case securityToken = "security_token"
            }
        }
        var uploaderInfo: UploaderInfo?

        enum CodingKeys: String, CodingKey {
            case uploaderInfo = "uploader_info"
        }
    }

    private func uploadImageToImageX(
        _ item: QipaoPendingCommentImage,
        scene: QipaoImageUploadScene = .comment
    ) async throws -> String? {
        let infoResp: UploaderInfoResponse = try await client.get(
            "/luna/pc/video/uploader",
            query: ["upload_type": "0", "scene": String(scene.rawValue), "sdk_version": "1"]
        )
        guard let serviceID = infoResp.uploaderInfo?.serviceID, !serviceID.isEmpty,
              let ak = infoResp.uploaderInfo?.securityToken?.accessKeyID, !ak.isEmpty,
              let sk = infoResp.uploaderInfo?.securityToken?.secretAccessKey, !sk.isEmpty,
              let sts = infoResp.uploaderInfo?.securityToken?.sessionToken, !sts.isEmpty else {
            return nil
        }

        // 第一步使用哈希消息认证码签名申请图像上传存储槽位
        let applyQuery = [
            ("Action", "ApplyImageUpload"),
            ("FileSize", String(item.data.count)),
            ("NeedFallback", "true"),
            ("ServiceId", serviceID),
            ("Version", "2018-08-01")
        ]
        let applyReq = Self.makeAWS4SignedRequest(
            method: "GET",
            host: "imagex.bytedanceapi.com",
            queryPairs: applyQuery,
            body: Data(),
            accessKey: ak,
            secretKey: sk,
            sessionToken: sts
        )
        let (applyData, _) = try await URLSession.shared.data(for: applyReq)
        guard let applyJSON = try? JSONSerialization.jsonObject(with: applyData) as? [String: Any],
              let resultObj = applyJSON["Result"] as? [String: Any],
              let uploadAddr = resultObj["UploadAddress"] as? [String: Any],
              let hosts = uploadAddr["UploadHosts"] as? [String], let uploadHost = hosts.first,
              let storeInfos = uploadAddr["StoreInfos"] as? [[String: Any]], let firstStore = storeInfos.first,
              let storeURI = firstStore["StoreUri"] as? String,
              let storeAuth = firstStore["Auth"] as? String,
              let sessionKey = uploadAddr["SessionKey"] as? String else {
            return nil
        }

        // 第二步将原始图片字节直传至对象存储节点
        guard let tosURL = URL(string: "https://\(uploadHost)/upload/v1/\(storeURI)") else { return nil }
        var tosReq = URLRequest(url: tosURL)
        tosReq.httpMethod = "POST"
        tosReq.setValue(storeAuth, forHTTPHeaderField: "Authorization")
        tosReq.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let crc = item.data.withUnsafeBytes { ptr -> uLong in
            let initial = crc32(0, nil, 0)
            guard let base = ptr.bindMemory(to: Bytef.self).baseAddress else { return initial }
            return crc32(initial, base, uInt(item.data.count))
        }
        tosReq.setValue(String(format: "%08x", UInt32(crc & 0xffff_ffff)), forHTTPHeaderField: "Content-CRC32")
        tosReq.httpBody = item.data
        _ = try await URLSession.shared.data(for: tosReq)

        // 第三步提交上传会话密钥以确认图像资源生效
        let commitBody = try JSONSerialization.data(withJSONObject: ["SessionKey": sessionKey])
        let commitQuery = [
            ("Action", "CommitImageUpload"),
            ("ServiceId", serviceID),
            ("Version", "2018-08-01")
        ]
        let commitReq = Self.makeAWS4SignedRequest(
            method: "POST",
            host: "imagex.bytedanceapi.com",
            queryPairs: commitQuery,
            body: commitBody,
            accessKey: ak,
            secretKey: sk,
            sessionToken: sts
        )
        let (commitData, _) = try await URLSession.shared.data(for: commitReq)
        if let commitJSON = try? JSONSerialization.jsonObject(with: commitData) as? [String: Any],
           let commitRes = commitJSON["Result"] as? [String: Any],
           let pluginRes = commitRes["Results"] as? [[String: Any]],
           let finalURI = pluginRes.first?["Uri"] as? String, !finalURI.isEmpty {
            return finalURI
        }
        return storeURI
    }

    private static func makeAWS4SignedRequest(
        method: String,
        host: String,
        queryPairs: [(String, String)],
        body: Data,
        accessKey: String,
        secretKey: String,
        sessionToken: String
    ) -> URLRequest {
        let sorted = queryPairs.sorted { $0.0 < $1.0 }
        let canonicalQuery = sorted.map { k, v in
            "\(awsPercentEncode(k))=\(awsPercentEncode(v))"
        }.joined(separator: "&")

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let now = Date()
        let amzDate = formatter.string(from: now)
        let dateStamp = String(amzDate.prefix(8))

        let payloadHash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let canonicalHeaders = "host:\(host)\nx-amz-date:\(amzDate)\nx-amz-security-token:\(sessionToken)\n"
        let signedHeaders = "host;x-amz-date;x-amz-security-token"
        let canonicalRequest = "\(method)\n/\n\(canonicalQuery)\n\(canonicalHeaders)\n\(signedHeaders)\n\(payloadHash)"
        let canonicalRequestHash = SHA256.hash(data: Data(canonicalRequest.utf8)).map { String(format: "%02x", $0) }.joined()

        let region = "cn-north-1"
        let service = "imagex"
        let credentialScope = "\(dateStamp)/\(region)/\(service)/aws4_request"
        let stringToSign = "AWS4-HMAC-SHA256\n\(amzDate)\n\(credentialScope)\n\(canonicalRequestHash)"

        func hmac(_ key: Data, _ msg: String) -> Data {
            Data(HMAC<SHA256>.authenticationCode(for: Data(msg.utf8), using: SymmetricKey(data: key)))
        }
        let kDate = hmac(Data("AWS4\(secretKey)".utf8), dateStamp)
        let kRegion = hmac(kDate, region)
        let kService = hmac(kRegion, service)
        let kSigning = hmac(kService, "aws4_request")
        let signature = HMAC<SHA256>.authenticationCode(
            for: Data(stringToSign.utf8),
            using: SymmetricKey(data: kSigning)
        ).map { String(format: "%02x", $0) }.joined()

        let authHeader = "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(credentialScope), SignedHeaders=\(signedHeaders), Signature=\(signature)"
        let url = URL(string: "https://\(host)/?\(canonicalQuery)")!
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(host, forHTTPHeaderField: "Host")
        req.setValue(amzDate, forHTTPHeaderField: "X-Amz-Date")
        req.setValue(sessionToken, forHTTPHeaderField: "X-Amz-Security-Token")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        if !body.isEmpty {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return req
    }

    private static func awsPercentEncode(_ str: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return str.addingPercentEncoding(withAllowedCharacters: allowed) ?? str
    }

    /// 删除当前登录用户自己发布的评论或回复
    public func deleteComment(
        commentID: String,
        replyID: String? = nil
    ) async throws {
        var body: [String: Any] = [
            "comment_id": commentID
        ]
        if let replyID, !replyID.isEmpty {
            body["reply_id"] = replyID
        }
        _ = try await client.postDictionary("/luna/pc/comments/delete", body: body) as QipaoEmptyResponse
        QipaoCommentDiggStore.shared.removeDeleted(commentID: (replyID?.isEmpty == false) ? replyID! : commentID)
    }
}

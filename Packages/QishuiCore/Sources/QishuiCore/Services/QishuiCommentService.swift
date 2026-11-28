import CryptoKit
import Foundation
import zlib

public enum QishuiImageUploadScene: Int, Sendable {
    /// Feedback / report attachment bucket (`b829550vbb`).
    case feedback = 0
    /// Song / video comment image bucket (`p14lwwcsbr`, `biz_tag=aweme_comment`).
    case comment = 1
    /// Custom playlist cover / avatar bucket (`0wx4r9yasq`).
    case playlistCover = 4
}

public struct QishuiPendingCommentImage: Sendable, Identifiable {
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

/// Official Qishui Music comment service (`ListComments`, `ListReplies`, `CommentAction`, `CreateComment`, `DeleteComment`)
/// matching `/Users/wica/Qishui/packages/renderers/main/src/main.ts` (`CommentModel`, lines 27702–27920).
public final class QishuiCommentService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// Maps Qishui `media_type` (`track`, `ugc_video`, `mv`, `ugc_clip`, `playlist`) to GoAPI comment `group_type`.
    public static func groupType(forMediaType mediaType: String) -> Int {
        switch mediaType.lowercased() {
        case "ugc_video": return 1
        case "mv", "video": return 2
        case "ugc_clip": return 3
        case "playlist": return 4
        default: return 0
        }
    }

    /// `GET /luna/pc/comments` (`group_type=0` for tracks, `image_strategy=2`, `sort_type`: `0` = 最热, `1` = 最新).
    public func listComments(
        trackID: String,
        groupType: Int = 0,
        cursor: String = "",
        count: Int = 20,
        sortType: Int = 0
    ) async throws -> QishuiCommentsResponse {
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
        return try await client.get("/luna/pc/comments", query: query)
    }

    /// `GET /luna/pc/comments/{comment_id}/replies` — fetches level-2 replies for a top-level comment.
    public func listReplies(
        commentID: String,
        trackID: String,
        groupType: Int = 0,
        cursor: String = "",
        count: Int = 20
    ) async throws -> QishuiRepliesResponse {
        try await client.get(
            "/luna/pc/comments/\(commentID)/replies",
            query: [
                "group_id": trackID,
                "group_type": String(groupType),
                "cursor": cursor,
                "count": String(count),
                "image_strategy": "2"
            ]
        )
    }

    /// `POST /luna/pc/comments/action` — likes (`type=1`) or unlikes (`type=3`) a comment or reply (`scene_name="comment_detail"`).
    public func setCommentDigged(
        trackID: String,
        commentID: String,
        replyID: String? = nil,
        digged: Bool
    ) async throws {
        var body: [String: Any] = [
            "group_id": trackID,
            "comment_id": commentID,
            "type": digged ? 1 : 3,
            "scene_name": "comment_detail"
        ]
        if let replyID, !replyID.isEmpty {
            body["reply_id"] = replyID
        }
        _ = try await client.postDictionary("/luna/pc/comments/action", body: body) as QishuiEmptyResponse
    }

    /// Quick lightweight query returning total comment count for a media item (`count=1`).
    public func fetchCommentCount(trackID: String, groupType: Int = 0) async -> Int {
        guard !trackID.isEmpty, !trackID.hasPrefix("local:") else { return 0 }
        let resp = try? await listComments(trackID: trackID, groupType: groupType, cursor: "", count: 1)
        return resp?.count ?? resp?.comments?.count ?? 0
    }

    /// `POST /luna/pc/comments/create` — posts a top-level comment or reply on a song (`CommentModel.requestCreateComment`),
    /// including Qishui native emoji `[比心]` `text_extra` spans (`type = 65280`) and optional `image_list` attachments.
    public func createComment(
        trackID: String,
        groupType: Int = 0,
        text: String,
        attachedImages: [QishuiPendingCommentImage] = [],
        replyToCommentID: String? = nil,
        replyToReply: QishuiComment? = nil,
        author: QishuiUserProfile? = nil
    ) async throws -> QishuiComment? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachedImages.isEmpty else { return nil }
        let effectiveText = trimmed

        var uploadedImageDicts: [[String: Any]] = []
        var optimisticImages: [QishuiCommentImage] = []
        for pending in attachedImages {
            optimisticImages.append(QishuiCommentImage(localFileURL: pending.localPreviewURL))
            guard let uploadedURI = try await uploadImageToImageX(pending, scene: .comment),
                  !uploadedURI.isEmpty else {
                throw QishuiAPIError.businessError(code: -2, message: "图片上传失败，请检查网络后重试")
            }
            uploadedImageDicts.append([
                "uri": uploadedURI,
                "width": max(1, pending.width),
                "height": max(1, pending.height)
            ])
        }

        let segments = QishuiEmojiCatalog.shared.tokenize(effectiveText, textExtra: nil)
        var textExtraDicts: [[String: Any]] = []
        var typedExtras: [QishuiCommentTextExtra] = []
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
                    QishuiCommentTextExtra(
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
        let resp: QishuiCreateCommentResponse = try await client.postDictionary(
            "/luna/pc/comments/create",
            body: body
        )
        if var full = resp.comment {
            if (full.imageList?.isEmpty ?? true), !optimisticImages.isEmpty {
                full.imageList = optimisticImages
            }
            return full
        }
        guard let newID = resp.createdCommentID, !newID.isEmpty else {
            return nil
        }
        return QishuiComment(
            id: newID,
            content: effectiveText,
            countDigged: 0,
            countReply: 0,
            isDigged: false,
            timeCreated: Int64(Date().timeIntervalSince1970),
            canDelete: true,
            user: author,
            textExtra: typedExtras.isEmpty ? nil : typedExtras,
            imageList: optimisticImages.isEmpty ? nil : optimisticImages,
            replyTo: replyToReply
        )
    }

    /// `POST /luna/pc/report` — reports an inappropriate or spam comment (`report_type = 2`).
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
        _ = try await client.postDictionary("/luna/pc/report", body: body) as QishuiEmptyResponse
    }

    // MARK: - ByteDance ImageX STS Upload (`GET /luna/pc/video/uploader` + `ApplyImageUpload` + TOS + `CommitImageUpload`)

    /// Uploads raw JPEG/PNG image bytes to ByteDance ImageX and returns the committed `Uri` (used for custom playlist covers & comment images).
    public func uploadImageData(
        _ data: Data,
        width: Int = 600,
        height: Int = 600,
        scene: QishuiImageUploadScene = .playlistCover
    ) async throws -> String? {
        let dummyURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        let item = QishuiPendingCommentImage(data: data, width: width, height: height, localPreviewURL: dummyURL)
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
        _ item: QishuiPendingCommentImage,
        scene: QishuiImageUploadScene = .comment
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

        // 1. ApplyImageUpload (AWS4-HMAC-SHA256 signed GET)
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

        // 2. Direct TOS Upload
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

        // 3. CommitImageUpload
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

    /// `POST /luna/pc/comments/delete` — deletes a comment or reply owned by the signed-in user.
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
        _ = try await client.postDictionary("/luna/pc/comments/delete", body: body) as QishuiEmptyResponse
    }
}

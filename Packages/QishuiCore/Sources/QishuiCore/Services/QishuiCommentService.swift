import Foundation

/// Official Qishui Music comment service (`ListComments`, `ListReplies`, `CommentAction`, `CreateComment`, `DeleteComment`)
/// matching `/Users/wica/Qishui/packages/renderers/main/src/main.ts` (`CommentModel`, lines 27702–27920).
public final class QishuiCommentService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/comments` (`group_type=0` for tracks, `image_strategy=2` = `CommentImageDisplayStrategy.image`).
    public func listComments(
        trackID: String,
        groupType: Int = 0,
        cursor: String = "",
        count: Int = 20
    ) async throws -> QishuiCommentsResponse {
        try await client.get(
            "/luna/pc/comments",
            query: [
                "group_id": trackID,
                "group_type": String(groupType),
                "cursor": cursor,
                "count": String(count),
                "image_strategy": "2"
            ]
        )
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

    /// `POST /luna/pc/comments/create` — posts a top-level comment or reply on a song (`CommentModel.requestCreateComment`).
    public func createComment(
        trackID: String,
        groupType: Int = 0,
        text: String,
        replyToCommentID: String? = nil,
        replyToReply: QishuiComment? = nil,
        author: QishuiUserProfile? = nil
    ) async throws -> QishuiComment? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let body: [String: Any] = [
            "group_id": trackID,
            "group_type": groupType,
            "comment_type": 0,
            "hashtags": [String](),
            "reply_id": replyToCommentID ?? "",
            "reply_to_reply_id": replyToReply?.id ?? "",
            "reply_to_user_id": replyToReply?.user?.id ?? "",
            "text": trimmed,
            "text_extra": [[String: Any]]()
        ]
        let resp: QishuiCreateCommentResponse = try await client.postDictionary(
            "/luna/pc/comments/create",
            body: body
        )
        if let full = resp.comment {
            return full
        }
        guard let newID = resp.createdCommentID, !newID.isEmpty else {
            return nil
        }
        return QishuiComment(
            id: newID,
            content: trimmed,
            countDigged: 0,
            countReply: 0,
            isDigged: false,
            timeCreated: Int64(Date().timeIntervalSince1970),
            canDelete: true,
            user: author,
            replyTo: replyToReply
        )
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

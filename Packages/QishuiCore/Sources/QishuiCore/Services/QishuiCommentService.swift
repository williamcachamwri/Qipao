import Foundation

/// Live song comments, reply threads, likes (`digg`), and comment creation (`/luna/pc/comments*`).
public final class QishuiCommentService: Sendable {
    public let client: QishuiHTTPClient

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
    }

    /// `GET /luna/pc/comments` (`group_type=0` for tracks, `4` for playlists).
    public func listComments(
        trackID: String,
        cursor: String = "",
        count: Int = 20
    ) async throws -> QishuiCommentsResponse {
        try await client.get(
            "/luna/pc/comments",
            query: [
                "group_id": trackID,
                "group_type": "0",
                "cursor": cursor,
                "count": String(count),
                "image_strategy": "1"
            ]
        )
    }

    /// `GET /luna/pc/comments/{comment_id}/replies` — fetches level-2 replies for a top-level comment.
    public func listReplies(
        commentID: String,
        trackID: String,
        cursor: String = "",
        count: Int = 20
    ) async throws -> QishuiRepliesResponse {
        try await client.get(
            "/luna/pc/comments/\(commentID)/replies",
            query: [
                "group_id": trackID,
                "group_type": "0",
                "cursor": cursor,
                "count": String(count),
                "image_strategy": "1"
            ]
        )
    }

    /// `POST /luna/pc/comments/action` — likes (`type=1`) or unlikes (`type=2`) a comment.
    public func setCommentDigged(
        trackID: String,
        commentID: String,
        replyID: String? = nil,
        digged: Bool
    ) async throws {
        var body: [String: Any] = [
            "group_id": trackID,
            "comment_id": commentID,
            "type": digged ? 1 : 2
        ]
        if let replyID, !replyID.isEmpty {
            body["reply_id"] = replyID
        }
        _ = try await client.postDictionary("/luna/pc/comments/action", body: body) as QishuiEmptyResponse
    }

    /// `POST /luna/pc/comments/create` — posts a new comment or reply on a song.
    public func createComment(
        trackID: String,
        text: String,
        replyToCommentID: String? = nil
    ) async throws -> QishuiComment? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var body: [String: Any] = [
            "group_id": trackID,
            "group_type": 0,
            "text": trimmed
        ]
        if let replyToCommentID, !replyToCommentID.isEmpty {
            body["reply_id"] = replyToCommentID
        }
        let resp: QishuiCreateCommentResponse = try await client.postDictionary(
            "/luna/pc/comments/create",
            body: body
        )
        return resp.comment
    }
}

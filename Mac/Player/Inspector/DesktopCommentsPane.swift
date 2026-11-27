import QishuiCore
import SwiftUI
import TelegramDesignSystem

/// Live Qishui Music song comments inspector (`GET /luna/pc/comments`, level-2 replies, digg/like, and comment posting).
struct DesktopCommentsPane: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QishuiCatalogController

    var presentation: DesktopQueuePresentation = .inspector

    @State private var comments: [QishuiComment] = []
    @State private var totalCount = 0
    @State private var cursor = ""
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var composerText = ""
    @State private var isSending = false
    @State private var expandedReplies: [String: [QishuiComment]] = [:]

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()
                .overlay(presentation == .nowPlaying ? Color.white.opacity(0.12) : Color.primary.opacity(0.08))

            if isLoading && comments.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Đang tải bình luận Qishui…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if comments.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("Chưa có bình luận nào cho bài này.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(comments) { comment in
                            commentCell(comment)

                            Divider()
                                .overlay(
                                    presentation == .nowPlaying
                                        ? Color.white.opacity(0.08)
                                        : Color.primary.opacity(0.06)
                                )
                        }

                        if hasMore {
                            Button {
                                Task { await loadMore() }
                            } label: {
                                Text(isLoading ? "Đang tải thêm…" : "Xem thêm bình luận")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(MusicTint.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoading)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .scrollContentBackground(.hidden)
            }

            if let track = player.current, !track.uniqueId.hasPrefix("local:") {
                composerBar(trackID: track.uniqueId)
            }
        }
        .padding(.top, presentation == .inspector ? 44 : 8)
        .padding(.bottom, presentation == .nowPlaying ? 58 : 0)
        .task(id: player.current?.uniqueId) {
            await reloadForCurrentTrack()
        }
    }

    private var header: some View {
        HStack {
            Text("Bình luận")
                .font(.system(size: 14.5, weight: .bold))
            if totalCount > 0 {
                Text(totalCount.formatted())
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: .capsule)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private func commentCell(_ comment: QishuiComment) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                DesktopArtworkView(
                    url: comment.user?.bestAvatarURL,
                    side: 26,
                    cornerRadius: 13
                )
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text(comment.user?.nickname ?? "Người nghe")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.88))
                        .lineLimit(1)

                    if let ts = comment.timeCreated {
                        Text(formatRelativeDate(ts, ip: comment.ipLabel))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button {
                    Task { await toggleDigg(comment) }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: comment.isDigged ? "heart.fill" : "heart")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(comment.isDigged ? MusicTint.accent : .secondary)
                        if comment.countDigged > 0 {
                            Text(comment.countDigged.formatted())
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            Text(comment.content)
                .font(.system(size: 12.5))
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 34)

            let inlineReplies = expandedReplies[comment.id] ?? (comment.replyComments ?? [])
            if !inlineReplies.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(inlineReplies.prefix(expandedReplies[comment.id] != nil ? 20 : 2)) { reply in
                        (Text("\(reply.user?.nickname ?? "Ẩn danh"): ")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        + Text(reply.content)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.primary.opacity(0.84)))
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 7))
                .padding(.leading, 34)
            }

            if comment.countReply > 2 && expandedReplies[comment.id] == nil {
                Button {
                    Task { await loadReplies(for: comment) }
                } label: {
                    Text("Xem toàn bộ \(comment.countReply) phản hồi")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MusicTint.accent)
                }
                .buttonStyle(.plain)
                .padding(.leading, 34)
            }
        }
    }

    private func composerBar(trackID: String) -> some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(presentation == .nowPlaying ? Color.white.opacity(0.12) : Color.primary.opacity(0.08))

            HStack(spacing: 8) {
                TextField("Viết bình luận…", text: $composerText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.07), in: .capsule)
                    .onSubmit {
                        Task { await submitComment(trackID: trackID) }
                    }

                Button {
                    Task { await submitComment(trackID: trackID) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(
                            composerText.trimmingCharacters(in: .whitespaces).isEmpty
                                ? Color.secondary.opacity(0.4)
                                : MusicTint.accent
                        )
                }
                .buttonStyle(.plain)
                .disabled(composerText.trimmingCharacters(in: .whitespaces).isEmpty || isSending)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private func reloadForCurrentTrack() async {
        comments = []
        totalCount = 0
        cursor = ""
        hasMore = false
        expandedReplies = [:]
        guard let track = player.current, !track.uniqueId.hasPrefix("local:") else { return }

        isLoading = true
        defer { isLoading = false }
        guard let resp = try? await catalog.commentService.listComments(trackID: track.uniqueId, count: 20) else {
            return
        }
        comments = resp.comments ?? []
        totalCount = resp.count ?? comments.count
        cursor = resp.cursor ?? ""
        hasMore = resp.hasMore ?? false
    }

    private func loadMore() async {
        guard let track = player.current, !isLoading, hasMore else { return }
        isLoading = true
        defer { isLoading = false }
        guard let resp = try? await catalog.commentService.listComments(
            trackID: track.uniqueId,
            cursor: cursor,
            count: 20
        ) else { return }
        let existing = Set(comments.map(\.id))
        let fresh = (resp.comments ?? []).filter { !existing.contains($0.id) }
        comments.append(contentsOf: fresh)
        cursor = resp.cursor ?? ""
        hasMore = resp.hasMore ?? false
    }

    private func loadReplies(for comment: QishuiComment) async {
        guard let track = player.current else { return }
        if let resp = try? await catalog.commentService.listReplies(
            commentID: comment.id,
            trackID: track.uniqueId,
            count: 20
        ), let replies = resp.replyInfos, !replies.isEmpty {
            expandedReplies[comment.id] = replies
        }
    }

    private func toggleDigg(_ comment: QishuiComment) async {
        guard let track = player.current,
              let idx = comments.firstIndex(where: { $0.id == comment.id }) else { return }
        let target = !comments[idx].isDigged
        comments[idx].isDigged = target
        comments[idx].countDigged = max(0, comments[idx].countDigged + (target ? 1 : -1))
        try? await catalog.commentService.setCommentDigged(
            trackID: track.uniqueId,
            commentID: comment.id,
            digged: target
        )
    }

    private func submitComment(trackID: String) async {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        if let created = try? await catalog.commentService.createComment(trackID: trackID, text: trimmed) {
            comments.insert(created, at: 0)
            totalCount += 1
            composerText = ""
        }
    }

    private func formatRelativeDate(_ epoch: Int64, ip: String?) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .abbreviated
        let rel = fmt.localizedString(for: date, relativeTo: Date())
        if let ip, !ip.isEmpty {
            return "\(rel) · \(ip)"
        }
        return rel
    }
}

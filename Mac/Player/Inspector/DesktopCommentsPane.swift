import AppKit
import QishuiCore
import SwiftUI
import TelegramDesignSystem

/// Official Qishui Music (`汽水音乐`) Song Comments & Replies Inspector (`CommentPanel` + `CommentBlock` + `CommentDouyinEmojiPanel`).
///
/// Supports:
/// - Level-1 song comments (`GET /luna/pc/comments` with `image_strategy=2`) and infinite pagination
/// - Level-2 full reply threads (`GET /luna/pc/comments/{id}/replies`) with parent header & pagination
/// - Inline Qishui native emoji rendering (`[比心]`, `[流泪]`, `[666]`, all 226 stickers) + `@mention` highlighting
/// - Official Qishui `CommentVipBadge` (`VIP` & `SVIP`), `ThumbUpSolid`/`ThumbUpOutline` digg (`type=1` / `type=3`), quote replies (`回复 @xxx：`), comment images, and `DeleteComment`
/// - Interactive native Qishui Emoji Picker popover (`所有表情`)
struct DesktopCommentsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var session: QishuiSession

    var presentation: DesktopQueuePresentation = .inspector

    // Level-1 state
    @State private var comments: [QishuiComment] = []
    @State private var totalCount = 0
    @State private var cursor = ""
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var promptPlaceholder = "说点什么…"
    @State private var expandedCommentIDs: Set<String> = []

    // Level-2 reply detail view state
    @State private var activeReplyParent: QishuiComment?
    @State private var level2Replies: [QishuiComment] = []
    @State private var level2Cursor = ""
    @State private var level2HasMore = false
    @State private var isLoadingLevel2 = false

    // Composer & emoji picker state
    @State private var composerText = ""
    @State private var isSending = false
    @State private var quoteParentComment: QishuiComment?
    @State private var quoteTargetReply: QishuiComment?
    @State private var isEmojiPopoverPresented = false
    @FocusState private var isComposerFocused: Bool

    private static let maxCommentLength = 280

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()
                .overlay(separatorColor)

            if activeReplyParent != nil {
                level2ThreadBody
            } else {
                level1ListBody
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

    private var separatorColor: Color {
        presentation == .nowPlaying ? Color.white.opacity(0.10) : Color.primary.opacity(0.08)
    }

    // MARK: - Header (`评论 （count）` / `< X 条回复`)

    private var header: some View {
        HStack(spacing: 8) {
            if let parent = activeReplyParent {
                Button {
                    closeReplyThread()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(Self.formatAbbreviatedCount(max(parent.countReply, level2Replies.count))) 条回复")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 2) {
                    Text("评论")
                        .font(.system(size: 14.5, weight: .bold))
                    if totalCount > 0 {
                        Text("（\(Self.formatAbbreviatedCount(totalCount))）")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    // MARK: - Level 1 List

    @ViewBuilder private var level1ListBody: some View {
        if isLoading && comments.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在加载评论…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage, comments.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 24))
                    .foregroundStyle(.tertiary)
                Text(errorMessage)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                Button("重试") {
                    Task { await reloadForCurrentTrack() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if comments.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("暂无评论，快来抢沙发吧")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(comments) { comment in
                        VStack(alignment: .leading, spacing: 8) {
                            commentBlock(
                                comment,
                                parentComment: comment,
                                replyTarget: nil,
                                isIndented: false
                            )

                            let previewReplies = comment.replyComments ?? []
                            if !previewReplies.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(previewReplies.prefix(2)) { reply in
                                        commentBlock(
                                            reply,
                                            parentComment: comment,
                                            replyTarget: reply,
                                            isIndented: true
                                        )
                                    }
                                }
                                .padding(.leading, 38)
                            }

                            if comment.countReply > 0 {
                                expandRepliesButton(for: comment)
                                    .padding(.leading, 38)
                            }
                        }

                        Divider()
                            .overlay(
                                presentation == .nowPlaying
                                    ? Color.white.opacity(0.07)
                                    : Color.primary.opacity(0.06)
                            )
                    }

                    if hasMore {
                        Button {
                            Task { await loadMoreComments() }
                        } label: {
                            HStack(spacing: 6) {
                                if isLoading {
                                    ProgressView().controlSize(.mini)
                                }
                                Text(isLoading ? "加载中…" : "加载更多")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(MusicTint.accent)
                            }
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
    }

    // MARK: - Level 2 Full Reply Thread

    @ViewBuilder private var level2ThreadBody: some View {
        if let parent = activeReplyParent {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    commentBlock(
                        parent,
                        parentComment: parent,
                        replyTarget: nil,
                        isIndented: false
                    )

                    Divider()
                        .overlay(separatorColor)

                    if isLoadingLevel2 && level2Replies.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在加载回复…")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else if level2Replies.isEmpty {
                        Text("暂无更多回复")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(level2Replies) { reply in
                            commentBlock(
                                reply,
                                parentComment: parent,
                                replyTarget: reply,
                                isIndented: true
                            )

                            Divider()
                                .overlay(
                                    presentation == .nowPlaying
                                        ? Color.white.opacity(0.06)
                                        : Color.primary.opacity(0.05)
                                )
                        }

                        if level2HasMore {
                            Button {
                                Task { await loadMoreReplies() }
                            } label: {
                                HStack(spacing: 6) {
                                    if isLoadingLevel2 {
                                        ProgressView().controlSize(.mini)
                                    }
                                    Text(isLoadingLevel2 ? "加载中…" : "加载更多回复")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(MusicTint.accent)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoadingLevel2)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Official `CommentBlock`

    private func commentBlock(
        _ item: QishuiComment,
        parentComment: QishuiComment,
        replyTarget: QishuiComment?,
        isIndented: Bool
    ) -> some View {
        let avatarSide: CGFloat = isIndented ? 22 : 28
        let isQuoted = activeQuotedComment?.id == item.id
        let isExpanded = expandedCommentIDs.contains(item.id)
        let shouldCollapse = !isExpanded && item.content.count > 180
        let replyPrefix = item.replyTo.map { "回复 @\($0.authorName)：" } ?? ""

        return HStack(alignment: .top, spacing: 10) {
            Button {
                navigateToAuthor(of: item)
            } label: {
                DesktopArtworkView(
                    url: item.authorAvatarURL,
                    side: avatarSide,
                    cornerRadius: avatarSide / 2
                )
                .frame(width: avatarSide, height: avatarSide)
                .clipShape(Circle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 5) {
                    Button {
                        navigateToAuthor(of: item)
                    } label: {
                        Text(item.authorName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.86))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)

                    if item.authorVIPTier != .none {
                        QishuiCommentVIPBadge(tier: item.authorVIPTier)
                    }

                    Spacer(minLength: 4)
                }

                if !item.content.isEmpty || !replyPrefix.isEmpty {
                    QishuiRichCommentText(
                        prefix: replyPrefix,
                        content: item.content,
                        textExtra: item.textExtra,
                        fontSize: isIndented ? 12.5 : 13,
                        emojiHeight: isIndented ? 18 : 20
                    )
                    .lineSpacing(2.5)
                    .lineLimit(shouldCollapse ? 6 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                }

                if let images = item.imageList, let firstImage = images.first, let previewURL = firstImage.previewURL {
                    Button {
                        if let full = firstImage.fullSizeURL {
                            openURL(full)
                        }
                    } label: {
                        DesktopArtworkView(url: previewURL, side: 124, cornerRadius: 8)
                            .frame(width: 124, height: 124)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }

                if let quoted = item.replyTo, !quoted.content.isEmpty {
                    HStack(spacing: 7) {
                        Capsule()
                            .fill(Color.primary.opacity(0.28))
                            .frame(width: 1.5)

                        QishuiRichCommentText(
                            prefix: "",
                            content: quoted.content,
                            textExtra: quoted.textExtra,
                            fontSize: 11.5,
                            emojiHeight: 15,
                            textColor: .secondary
                        )
                        .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }

                HStack(spacing: 10) {
                    if let ts = item.timeCreated {
                        Text(Self.formatRelativeDate(ts, ip: item.ipLabel))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }

                    if shouldCollapse {
                        Button("展开") {
                            expandedCommentIDs.insert(item.id)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    }

                    Button(isQuoted ? "取消回复" : "回复") {
                        if isQuoted {
                            clearQuote()
                        } else {
                            setQuote(parent: parentComment, reply: replyTarget)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isQuoted ? MusicTint.accent : .secondary)

                    if canDelete(item) {
                        Button("删除") {
                            Task { await deleteComment(item, parentComment: parentComment, replyTarget: replyTarget) }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary.opacity(0.8))
                    }
                }
                .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task {
                    await toggleDigg(
                        target: item,
                        parentCommentID: parentComment.id,
                        replyID: replyTarget?.id
                    )
                }
            } label: {
                VStack(spacing: 2) {
                    QishuiThumbUpIcon(isDigged: item.isDigged, side: 15)
                        .foregroundStyle(item.isDigged ? MusicTint.accent : Color.secondary.opacity(0.82))

                    if item.countDigged > 0 {
                        Text(Self.formatAbbreviatedCount(item.countDigged))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(item.isDigged ? MusicTint.accent : .secondary)
                    }
                }
                .frame(minWidth: 24)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(item.isDigged ? "取消点赞" : "点赞")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button(isQuoted ? "取消回复" : "回复", systemImage: "arrowshape.turn.up.left") {
                if isQuoted {
                    clearQuote()
                } else {
                    setQuote(parent: parentComment, reply: replyTarget)
                }
            }
            if !item.content.isEmpty {
                Button("复制评论", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.content, forType: .string)
                }
            }
            if canDelete(item) {
                Divider()
                Button("删除评论", systemImage: "trash", role: .destructive) {
                    Task { await deleteComment(item, parentComment: parentComment, replyTarget: replyTarget) }
                }
            }
        }
    }

    private func expandRepliesButton(for comment: QishuiComment) -> some View {
        Button {
            Task { await openReplyThread(for: comment) }
        } label: {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 16, height: 1)

                Text("展开 \(Self.formatAbbreviatedCount(comment.countReply)) 条回复")
                    .font(.system(size: 11.5, weight: .medium))

                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Composer Bar + Native Qishui Emoji Picker (`CommentInput` + `CommentDouyinEmojiPanel`)

    private var activeQuotedComment: QishuiComment? {
        quoteTargetReply ?? quoteParentComment
    }

    private var effectivePlaceholder: String {
        if let quoted = activeQuotedComment {
            return "回复 @\(quoted.authorName)"
        }
        if let parent = activeReplyParent {
            return "回复 @\(parent.authorName)"
        }
        return promptPlaceholder.isEmpty ? "说点什么…" : promptPlaceholder
    }

    private func composerBar(trackID: String) -> some View {
        let remaining = Self.maxCommentLength - composerText.count
        let trimmedEmpty = composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 0) {
            Divider()
                .overlay(separatorColor)

            if let quoted = activeQuotedComment {
                HStack(spacing: 6) {
                    QishuiRichCommentText(
                        prefix: "回复 @\(quoted.authorName)：",
                        content: quoted.content,
                        textExtra: quoted.textExtra,
                        fontSize: 11.5,
                        emojiHeight: 15,
                        textColor: .secondary
                    )
                    .lineLimit(1)

                    Spacer(minLength: 4)

                    Button {
                        clearQuote()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("取消回复")
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 2)
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField(effectivePlaceholder, text: $composerText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .focused($isComposerFocused)
                        .onSubmit {
                            Task { await submitComment(trackID: trackID) }
                        }

                    if remaining <= 20 {
                        Text("\(remaining)")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(remaining < 0 ? Color.red : Color.secondary)
                    }

                    Button {
                        isEmojiPopoverPresented.toggle()
                    } label: {
                        Image(systemName: isEmojiPopoverPresented ? "face.smiling.inverse" : "face.smiling")
                            .font(.system(size: 15))
                            .foregroundStyle(isEmojiPopoverPresented ? MusicTint.accent : .secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .help("选择表情")
                    .popover(isPresented: $isEmojiPopoverPresented, arrowEdge: .top) {
                        QishuiEmojiPickerPopover { emoji in
                            composerText.append(emoji.token)
                            isComposerFocused = true
                        } onClose: {
                            isEmojiPopoverPresented = false
                        }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.07), in: .capsule)

                Button {
                    Task { await submitComment(trackID: trackID) }
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(
                            (trimmedEmpty || remaining < 0)
                                ? Color.secondary.opacity(0.38)
                                : Color.white
                        )
                        .frame(width: 28, height: 28)
                        .background(
                            (trimmedEmpty || remaining < 0)
                                ? Color.primary.opacity(0.06)
                                : MusicTint.accent,
                            in: .circle
                        )
                }
                .buttonStyle(.plain)
                .disabled(trimmedEmpty || remaining < 0 || isSending)
                .help("发送评论")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    // MARK: - Actions & Networking

    private func canDelete(_ item: QishuiComment) -> Bool {
        if item.canDelete { return true }
        if let myID = session.profile?.id, !myID.isEmpty, item.user?.id == myID {
            return true
        }
        return false
    }

    private func setQuote(parent: QishuiComment, reply: QishuiComment?) {
        quoteParentComment = parent
        quoteTargetReply = reply
        isComposerFocused = true
    }

    private func clearQuote() {
        quoteParentComment = nil
        quoteTargetReply = nil
    }

    private func closeReplyThread() {
        activeReplyParent = nil
        level2Replies = []
        level2Cursor = ""
        level2HasMore = false
        clearQuote()
    }

    private func navigateToAuthor(of item: QishuiComment) {
        if let artist = item.userArtistInfo?.artistBrief, !artist.id.isEmpty {
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = false
            }
            model.ui.navigate(to: .artist(artist))
            return
        }
        guard let usr = item.user, !usr.id.isEmpty else { return }
        if usr.id == session.profile?.id {
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = false
            }
            model.ui.openProfile()
            return
        }
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
            model.ui.isNowPlayingPresented = false
        }
        model.ui.navigate(to: .user(usr))
    }

    private func reloadForCurrentTrack() async {
        comments = []
        totalCount = 0
        cursor = ""
        hasMore = false
        errorMessage = nil
        expandedCommentIDs = []
        closeReplyThread()
        guard let track = player.current, !track.uniqueId.hasPrefix("local:") else { return }

        isLoading = true
        defer { isLoading = false }
        do {
            let resp = try await catalog.commentService.listComments(trackID: track.uniqueId, count: 20)
            guard !Task.isCancelled else { return }
            comments = resp.comments ?? []
            totalCount = resp.count ?? comments.count
            catalog.updateCachedCommentCount(for: track.uniqueId, count: totalCount)
            cursor = resp.cursor ?? ""
            hasMore = resp.hasMore ?? false
            if let prompts = resp.prompts, let picked = prompts.randomElement(), !picked.isEmpty {
                promptPlaceholder = picked
            } else {
                promptPlaceholder = "说点什么…"
            }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func loadMoreComments() async {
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

    private func openReplyThread(for parent: QishuiComment) async {
        guard let track = player.current else { return }
        clearQuote()
        activeReplyParent = parent
        level2Replies = parent.replyComments ?? []
        level2Cursor = ""
        level2HasMore = false
        isLoadingLevel2 = true
        defer { isLoadingLevel2 = false }

        do {
            let resp = try await catalog.commentService.listReplies(
                commentID: parent.id,
                trackID: track.uniqueId,
                cursor: "",
                count: 20
            )
            guard activeReplyParent?.id == parent.id else { return }
            if let fetched = resp.replyInfos, !fetched.isEmpty {
                level2Replies = fetched
            }
            level2Cursor = resp.cursor ?? ""
            level2HasMore = resp.hasMore ?? false
        } catch {
            // Keep inline preview replies visible if network fails
        }
    }

    private func loadMoreReplies() async {
        guard let track = player.current,
              let parent = activeReplyParent,
              !isLoadingLevel2,
              level2HasMore else { return }
        isLoadingLevel2 = true
        defer { isLoadingLevel2 = false }
        guard let resp = try? await catalog.commentService.listReplies(
            commentID: parent.id,
            trackID: track.uniqueId,
            cursor: level2Cursor,
            count: 20
        ) else { return }
        let existing = Set(level2Replies.map(\.id))
        let fresh = (resp.replyInfos ?? []).filter { !existing.contains($0.id) }
        level2Replies.append(contentsOf: fresh)
        level2Cursor = resp.cursor ?? ""
        level2HasMore = resp.hasMore ?? false
    }

    private func toggleDigg(
        target: QishuiComment,
        parentCommentID: String,
        replyID: String?
    ) async {
        guard let track = player.current else { return }
        let nextDigged = !target.isDigged
        mutateComment(id: target.id) { item in
            item.isDigged = nextDigged
            item.countDigged = max(0, item.countDigged + (nextDigged ? 1 : -1))
        }
        do {
            try await catalog.commentService.setCommentDigged(
                trackID: track.uniqueId,
                commentID: parentCommentID,
                replyID: replyID,
                digged: nextDigged
            )
        } catch {
            mutateComment(id: target.id) { item in
                item.isDigged = !nextDigged
                item.countDigged = max(0, item.countDigged + (nextDigged ? -1 : 1))
            }
        }
    }

    private func submitComment(trackID: String) async {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }

        let targetParentID = quoteParentComment?.id ?? activeReplyParent?.id
        let targetReply = quoteTargetReply

        guard let created = try? await catalog.commentService.createComment(
            trackID: trackID,
            text: trimmed,
            replyToCommentID: targetParentID,
            replyToReply: targetReply,
            author: session.profile
        ) else {
            catalog.showToast("评论发布失败，请稍后重试")
            return
        }

        if activeReplyParent != nil, let parentID = targetParentID {
            level2Replies.insert(created, at: 0)
            activeReplyParent?.countReply += 1
            if let idx = comments.firstIndex(where: { $0.id == parentID }) {
                comments[idx].countReply += 1
                var previews = comments[idx].replyComments ?? []
                previews.insert(created, at: 0)
                comments[idx].replyComments = previews
            }
        } else if let parentID = targetParentID,
                  let idx = comments.firstIndex(where: { $0.id == parentID }) {
            comments[idx].countReply += 1
            var previews = comments[idx].replyComments ?? []
            previews.insert(created, at: 0)
            comments[idx].replyComments = previews
        } else {
            comments.insert(created, at: 0)
        }

        totalCount += 1
        catalog.updateCachedCommentCount(for: trackID, count: totalCount)
        composerText = ""
        clearQuote()
        catalog.showToast("评论已发布")
    }

    private func deleteComment(
        _ item: QishuiComment,
        parentComment: QishuiComment,
        replyTarget: QishuiComment?
    ) async {
        do {
            try await catalog.commentService.deleteComment(
                commentID: parentComment.id,
                replyID: replyTarget?.id
            )
            if replyTarget != nil {
                level2Replies.removeAll { $0.id == item.id }
                if activeReplyParent?.id == parentComment.id {
                    activeReplyParent?.countReply = max(0, (activeReplyParent?.countReply ?? 1) - 1)
                }
                if let idx = comments.firstIndex(where: { $0.id == parentComment.id }) {
                    comments[idx].countReply = max(0, comments[idx].countReply - 1)
                    comments[idx].replyComments?.removeAll { $0.id == item.id }
                }
                totalCount = max(0, totalCount - 1)
            } else {
                let removedTotal = 1 + item.countReply
                comments.removeAll { $0.id == item.id }
                totalCount = max(0, totalCount - removedTotal)
                if activeReplyParent?.id == item.id {
                    closeReplyThread()
                }
            }
            if let trackID = player.current?.uniqueId {
                catalog.updateCachedCommentCount(for: trackID, count: totalCount)
            }
            catalog.showToast("评论已删除")
        } catch {
            catalog.showToast("删除失败，请稍后重试")
        }
    }

    private func mutateComment(id: String, _ transform: (inout QishuiComment) -> Void) {
        for idx in comments.indices {
            if comments[idx].id == id {
                transform(&comments[idx])
            }
            if var replies = comments[idx].replyComments {
                var changed = false
                for rIdx in replies.indices where replies[rIdx].id == id {
                    transform(&replies[rIdx])
                    changed = true
                }
                if changed {
                    comments[idx].replyComments = replies
                }
            }
        }
        if var parent = activeReplyParent, parent.id == id {
            transform(&parent)
            activeReplyParent = parent
        }
        for idx in level2Replies.indices where level2Replies[idx].id == id {
            transform(&level2Replies[idx])
        }
    }

    // MARK: - Official Qishui Formatting (`getRelativeTime` & `abbreviateNumberPinyin`)

    private static func formatRelativeDate(_ epoch: Int64, ip: String?) -> String {
        let now = Date()
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let minutes = seconds / 60
        let hours = seconds / 3600
        let days = seconds / 86_400

        let rel: String
        if minutes < 1 {
            rel = "刚刚"
        } else if minutes < 60 {
            rel = "\(minutes) 分钟前"
        } else if hours < 24 {
            rel = "\(hours) 小时前"
        } else if days < 7 {
            rel = "\(days) 天前"
        } else {
            let cal = Calendar.current
            let comps = cal.dateComponents([.year, .month, .day], from: date)
            let nowYear = cal.component(.year, from: now)
            if comps.year == nowYear {
                rel = "\(comps.month ?? 1)-\(comps.day ?? 1)"
            } else {
                rel = "\(comps.year ?? nowYear)-\(comps.month ?? 1)-\(comps.day ?? 1)"
            }
        }

        if let ip, !ip.isEmpty {
            return "\(rel) · \(ip)"
        }
        return rel
    }

    private static func formatAbbreviatedCount(_ count: Int) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000.0)
        }
        if count >= 10_000 {
            return String(format: "%.1fw", Double(count) / 10_000.0)
        }
        return "\(count)"
    }
}

// MARK: - Inline Rich Comment Renderer (`[比心]`, `[流泪]`, `@mention`)

struct QishuiRichCommentText: View {
    let prefix: String
    let content: String
    let textExtra: [QishuiCommentTextExtra]?
    var fontSize: CGFloat = 13
    var emojiHeight: CGFloat = 20
    var textColor: Color = .primary

    var body: some View {
        composedText
            .font(.system(size: fontSize))
            .foregroundStyle(textColor.opacity(textColor == .primary ? 0.90 : 1.0))
    }

    private var composedText: Text {
        var acc = prefix.isEmpty
            ? Text(verbatim: "")
            : Text(verbatim: prefix).foregroundColor(.secondary)

        let segments = QishuiEmojiCatalog.shared.tokenize(content, textExtra: textExtra)
        for seg in segments {
            switch seg {
            case .text(let str):
                acc = acc + Text(verbatim: str)
            case .mention(let mention, _, _):
                acc = acc + Text(verbatim: mention).foregroundColor(MusicTint.accent)
            case .emoji(let name, _, _):
                if let nsImg = QishuiEmojiCatalog.shared.inlineImage(forName: name, height: emojiHeight) {
                    acc = acc + Text("\(Image(nsImage: nsImg))").baselineOffset(-3.5)
                } else {
                    acc = acc + Text(verbatim: "[\(name)]")
                }
            }
        }
        return acc
    }
}

// MARK: - Official Qishui Native Emoji Picker (`CommentDouyinEmojiPanel` — `所有表情`)

private struct QishuiEmojiPickerPopover: View {
    let onSelect: (QishuiEmojiItem) -> Void
    let onClose: () -> Void

    @State private var hoveredID: String?
    private let emojis = QishuiEmojiCatalog.shared.keyboardEmojis
    private let columns = Array(repeating: GridItem(.fixed(36), spacing: 6), count: 7)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("所有表情")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(emojis) { item in
                        Button {
                            onSelect(item)
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(hoveredID == item.id ? Color.primary.opacity(0.09) : Color.clear)

                                if let img = QishuiEmojiCatalog.shared.image(forResourceName: item.resourceName) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFit()
                                        .frame(width: 26, height: 26)
                                }
                            }
                            .frame(width: 36, height: 36)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
                        }
                        .help(item.name)
                    }
                }
                .padding(12)
            }
        }
        .frame(width: 312, height: 276)
    }
}

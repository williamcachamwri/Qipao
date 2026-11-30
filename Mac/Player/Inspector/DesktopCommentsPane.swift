import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

/// 歌曲与视频评论面板目标实体描述。
struct DesktopCommentTarget: Equatable {
    let entityID: String
    let mediaType: String
    var title: String?

    var groupType: Int {
        QipaoCommentService.groupType(forMediaType: mediaType)
    }
}

struct DesktopCommentsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var session: QipaoSession

    var presentation: DesktopQueuePresentation = .inspector
    var customTarget: DesktopCommentTarget?
    var onCommentCountChanged: ((Int) -> Void)?

    enum CommentSortMode: Int, CaseIterable, Identifiable {
        case hot = 0
        case latest = 1

        var id: Int { rawValue }
        var label: String { tr(self == .hot ? "最热" : "最新") }
    }

    // 一级评论列表状态
    @State private var sortMode: CommentSortMode = .hot
    @State private var comments: [QipaoComment] = []
    @State private var totalCount = 0
    @State private var cursor = ""
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var promptPlaceholder = "说点什么…"
    @State private var expandedCommentIDs: Set<String> = []
    @State private var reportingComment: QipaoComment?
    @State private var pendingImages: [QipaoPendingCommentImage] = []

    // 二级回复详情状态
    @State private var activeReplyParent: QipaoComment?
    @State private var level2Replies: [QipaoComment] = []
    @State private var level2Cursor = ""
    @State private var level2HasMore = false
    @State private var isLoadingLevel2 = false

    // 评论输入框与表情面板状态
    @State private var composerText = ""
    @State private var isSending = false
    @State private var quoteParentComment: QipaoComment?
    @State private var quoteTargetReply: QipaoComment?
    @State private var isEmojiPopoverPresented = false
    @FocusState private var isComposerFocused: Bool

    private static let maxCommentLength = 280

    private var effectiveTarget: DesktopCommentTarget? {
        if let customTarget, !customTarget.entityID.isEmpty {
            return customTarget
        }
        guard let track = player.current else { return nil }
        return DesktopCommentTarget(
            entityID: track.uniqueId,
            mediaType: track.qipaoMediaType,
            title: track.displayTitle
        )
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let activeTarget = effectiveTarget
        VStack(spacing: 0) {
            header

            Divider()
                .overlay(separatorColor)

            if activeReplyParent != nil {
                level2ThreadBody
            } else {
                level1ListBody
            }

            if let activeTarget, !activeTarget.entityID.hasPrefix("local:") {
                composerBar(trackID: activeTarget.entityID)
            }
        }
        .padding(.top, presentation == .inspector ? 44 : 8)
        .padding(.bottom, presentation == .nowPlaying ? 58 : 0)
        .task(id: "\(activeTarget?.entityID ?? "")|\(activeTarget?.mediaType ?? "")|\(sortMode.rawValue)") {
            await reloadForCurrentTrack()
        }
        .sheet(item: $reportingComment) { target in
            DesktopReportCommentSheet(comment: target) { code, desc in
                reportingComment = nil
                Task {
                    try? await catalog.commentService.reportComment(
                        commentID: target.id,
                        reasonCode: code,
                        description: desc
                    )
                    catalog.showToast("已提交举报，感谢你维护社区环境")
                }
            }
        }
    }

    private var separatorColor: Color {
        presentation == .nowPlaying ? Color.white.opacity(0.10) : Color.primary.opacity(0.08)
    }

    // MARK: - 评论区顶部导航栏（总数与热评/最新切换）

    private var header: some View {
        let isDarkStage = (presentation == .nowPlaying)
        return HStack(spacing: 8) {
            if let parent = activeReplyParent {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                        closeReplyThread()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(tr("\(Self.formatAbbreviatedCount(max(parent.countReply, level2Replies.count))) 条回复"))
                            .font(.system(size: 13, weight: .bold))
                    }
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        overDarkBackdrop: isDarkStage,
                        horizontalPadding: 10,
                        verticalPadding: 4
                    )
                )
            } else {
                HStack(spacing: 2) {
                    Text(tr("评论"))
                        .font(.system(size: 14.5, weight: .bold))
                    if totalCount > 0 {
                        Text(AppLocalization.shared.language == .en
                            ? " (\(Self.formatAbbreviatedCount(totalCount)))"
                            : "（\(Self.formatAbbreviatedCount(totalCount))）")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            if activeReplyParent == nil {
                PlayerLiquidGlassGroup(spacing: 5) {
                    HStack(spacing: 5) {
                        ForEach(CommentSortMode.allCases) { mode in
                            let selected = sortMode == mode
                            Button {
                                guard sortMode != mode else { return }
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80)) {
                                    sortMode = mode
                                }
                            } label: {
                                Text(mode.label)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? (isDarkStage ? .white : MusicTint.accent) : .secondary)
                            }
                            .buttonStyle(
                                PlayerGlassCapsuleButtonStyle(
                                    tint: selected ? MusicTint.accent : nil,
                                    isSelected: selected,
                                    overDarkBackdrop: isDarkStage,
                                    horizontalPadding: 8.5,
                                    verticalPadding: 3.5
                                )
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    // MARK: - 一级评论列表视图

    @ViewBuilder private var level1ListBody: some View {
        if isLoading && comments.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text(tr("正在加载评论…"))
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
                Button(tr("重试")) {
                    Task { await reloadForCurrentTrack() }
                }
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        tint: MusicTint.accent,
                        overDarkBackdrop: presentation == .nowPlaying,
                        horizontalPadding: 14,
                        verticalPadding: 5.5
                    )
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if comments.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text(tr("暂无评论，快来抢沙发吧"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(comments.enumerated()), id: \.element.id) { idx, comment in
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
                        .onAppear {
                            if hasMore, !isLoading, idx >= max(0, comments.count - 6) {
                                Task { await loadMoreComments() }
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
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                                .padding(.vertical, 8)
                            Spacer()
                        }
                        .onAppear {
                            if !isLoading {
                                Task { await loadMoreComments() }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - 二级完整回复树视图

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
                            Text(tr("正在加载回复…"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else if level2Replies.isEmpty {
                        Text(tr("暂无更多回复"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(Array(level2Replies.enumerated()), id: \.element.id) { idx, reply in
                            commentBlock(
                                reply,
                                parentComment: parent,
                                replyTarget: reply,
                                isIndented: true
                            )
                            .onAppear {
                                if level2HasMore, !isLoadingLevel2, idx >= max(0, level2Replies.count - 5) {
                                    Task { await loadMoreReplies() }
                                }
                            }

                            Divider()
                                .overlay(
                                    presentation == .nowPlaying
                                        ? Color.white.opacity(0.06)
                                        : Color.primary.opacity(0.05)
                                )
                        }

                        if level2HasMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(.vertical, 8)
                                Spacer()
                            }
                            .onAppear {
                                if !isLoadingLevel2 {
                                    Task { await loadMoreReplies() }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - 单条评论块视图

    private func commentBlock(
        _ item: QipaoComment,
        parentComment: QipaoComment,
        replyTarget: QipaoComment?,
        isIndented: Bool
    ) -> some View {
        let avatarSide: CGFloat = isIndented ? 22 : 28
        let isQuoted = activeQuotedComment?.id == item.id
        let isExpanded = expandedCommentIDs.contains(item.id)
        let shouldCollapse = !isExpanded && item.content.count > 180
        let replyPrefix = item.replyTo.map { tr("回复 @\($0.authorName)：") } ?? ""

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
            .buttonStyle(PlayerSpringInteractiveButtonStyle())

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
                    .buttonStyle(PlayerSpringInteractiveButtonStyle())

                    if item.authorVIPTier != .none {
                        QipaoCommentVIPBadge(tier: item.authorVIPTier)
                    }

                    Spacer(minLength: 4)
                }

                if !item.content.isEmpty || !replyPrefix.isEmpty {
                    QipaoRichCommentText(
                        prefix: replyPrefix,
                        content: item.content,
                        textExtra: item.textExtra,
                        fontSize: isIndented ? 12.5 : 13,
                        emojiHeight: isIndented ? 18 : 20
                    )
                    .equatable()
                    .lineSpacing(2.5)
                    .lineLimit(shouldCollapse ? 6 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                    let mentions = Self.extractNavigableMentions(from: item)
                    if !mentions.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(mentions, id: \.key) { m in
                                Button {
                                    navigateToMention(m)
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "at")
                                            .font(.system(size: 9.5, weight: .bold))
                                        Text(m.label)
                                            .font(.system(size: 11, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(MusicTint.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(MusicTint.accent.opacity(0.11), in: .capsule)
                                }
                                .buttonStyle(PlayerSpringInteractiveButtonStyle())
                                .help(tr("查看被提及用户主页"))
                            }
                        }
                    }
                }

                if let images = item.imageList, !images.isEmpty {
                    commentImageGallery(images, authorName: item.authorName)
                        .padding(.top, 2)
                }

                if let quoted = item.replyTo, (!quoted.content.isEmpty || (quoted.imageList?.isEmpty == false)) {
                    VStack(alignment: .leading, spacing: 5) {
                        if !quoted.content.isEmpty {
                            HStack(spacing: 7) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.28))
                                    .frame(width: 1.5)

                                QipaoRichCommentText(
                                    prefix: "",
                                    content: quoted.content,
                                    textExtra: quoted.textExtra,
                                    fontSize: 11.5,
                                    emojiHeight: 15,
                                    textColor: .secondary
                                )
                                .equatable()
                                .lineLimit(2)
                            }
                        }
                        if let qImages = quoted.imageList, !qImages.isEmpty {
                            commentImageGallery(qImages, authorName: quoted.authorName, compactThumb: true)
                                .padding(.leading, 8)
                        }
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
                        Button(tr("展开")) {
                            expandedCommentIDs.insert(item.id)
                        }
                        .buttonStyle(PlayerSpringInteractiveButtonStyle())
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    }

                    Button(tr(isQuoted ? "取消回复" : "回复")) {
                        if isQuoted {
                            clearQuote()
                        } else {
                            setQuote(parent: parentComment, reply: replyTarget)
                        }
                    }
                    .buttonStyle(PlayerSpringInteractiveButtonStyle())
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isQuoted ? MusicTint.accent : .secondary)

                    if canDelete(item) {
                        Button(tr("删除")) {
                            Task { await deleteComment(item, parentComment: parentComment, replyTarget: replyTarget) }
                        }
                        .buttonStyle(PlayerSpringInteractiveButtonStyle())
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
                    QipaoThumbUpIcon(isDigged: item.isDigged, side: 15)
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
            .buttonStyle(PlayerSpringInteractiveButtonStyle())
            .help(tr(item.isDigged ? "取消点赞" : "点赞"))
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button(isQuoted ? tr("取消回复") : tr("回复 @\(item.authorName)"), systemImage: "arrowshape.turn.up.left") {
                if isQuoted {
                    clearQuote()
                } else {
                    setQuote(parent: parentComment, reply: replyTarget)
                }
            }
            if !item.content.isEmpty {
                Button(tr("复制评论"), systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.content, forType: .string)
                    catalog.showToast("已复制评论内容")
                }
            }
            Button(tr("查看「\(item.authorName)」主页"), systemImage: "person.crop.circle") {
                navigateToAuthor(of: item)
            }
            if let imgs = item.imageList, !imgs.isEmpty {
                Button(tr("查看评论配图"), systemImage: "photo") {
                    DesktopCommentImagePreviewController.shared.present(
                        images: imgs,
                        initialIndex: 0,
                        authorName: item.authorName
                    )
                }
            }
            Divider()
            if canDelete(item) {
                Button(tr("删除评论"), systemImage: "trash", role: .destructive) {
                    Task { await deleteComment(item, parentComment: parentComment, replyTarget: replyTarget) }
                }
            } else {
                Button(tr("举报评论…"), systemImage: "exclamationmark.bubble") {
                    reportingComment = item
                }
                if let authorID = item.user?.id, !authorID.isEmpty, authorID != session.profile?.id {
                    Button(tr("拉黑「@\(item.authorName)」"), systemImage: "hand.raised.slash", role: .destructive) {
                        let targetName = item.authorName
                        Task {
                            await catalog.setAccountBlocked(id: authorID, itemType: "user", name: targetName, blocked: true)
                            comments.removeAll { $0.user?.id == authorID }
                            level2Replies.removeAll { $0.user?.id == authorID }
                        }
                    }
                }
            }
        }
    }

    private func expandRepliesButton(for comment: QipaoComment) -> some View {
        Button {
            Task { await openReplyThread(for: comment) }
        } label: {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 16, height: 1)

                Text(tr("展开 \(Self.formatAbbreviatedCount(comment.countReply)) 条回复"))
                    .font(.system(size: 11.5, weight: .medium))

                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
    }

    // MARK: - 评论输入栏与原生表情选择器

    private var activeQuotedComment: QipaoComment? {
        quoteTargetReply ?? quoteParentComment
    }

    private var effectivePlaceholder: String {
        if let quoted = activeQuotedComment {
            return tr("回复 @\(quoted.authorName)")
        }
        if let parent = activeReplyParent {
            return tr("回复 @\(parent.authorName)")
        }
        if promptPlaceholder.isEmpty || promptPlaceholder == "说点什么…" {
            return tr("说点什么…")
        }
        if AppLocalization.shared.language == .en {
            let translated = tr(promptPlaceholder)
            if translated == promptPlaceholder {
                return tr("说点什么…")
            }
            return translated
        }
        return tr(promptPlaceholder)
    }

    private func composerBar(trackID: String) -> some View {
        let remaining = Self.maxCommentLength - composerText.count
        let trimmedEmpty = composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingImages.isEmpty

        return VStack(spacing: 0) {
            Divider()
                .overlay(separatorColor)

            if !pendingImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                    ForEach(pendingImages) { pending in
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    DesktopCommentImagePreviewController.shared.present(
                                        images: pendingImages.map { QipaoCommentImage(localFileURL: $0.localPreviewURL) },
                                        initialIndex: pendingImages.firstIndex(where: { $0.id == pending.id }) ?? 0,
                                        authorName: session.profile?.displayName ?? tr("我")
                                    )
                                } label: {
                                    DesktopArtworkView(url: pending.localPreviewURL, side: 48, cornerRadius: 7)
                                        .frame(width: 48, height: 48)
                                        .clipShape(.rect(cornerRadius: 7, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.7)
                                        }
                                }
                                .buttonStyle(PlayerSpringInteractiveButtonStyle())

                                Button {
                                    pendingImages.removeAll { $0.id == pending.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.white, .black.opacity(0.72))
                                }
                                .buttonStyle(PlayerSpringInteractiveButtonStyle())
                                .offset(x: 5, y: -5)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 2)
                }
            }

            if let quoted = activeQuotedComment {
                HStack(spacing: 6) {
                    QipaoRichCommentText(
                        prefix: tr("回复 @\(quoted.authorName)："),
                        content: quoted.content,
                        textExtra: quoted.textExtra,
                        fontSize: 11.5,
                        emojiHeight: 15,
                        textColor: .secondary
                    )
                    .equatable()
                    .lineLimit(1)

                    Spacer(minLength: 4)

                    Button {
                        clearQuote()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(PlayerSpringInteractiveButtonStyle())
                    .help(tr("取消回复"))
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
                            pickCommentImageFromDisk()
                        } label: {
                            Image(systemName: pendingImages.isEmpty ? "photo.badge.plus" : "photo.fill")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(pendingImages.isEmpty ? Color.secondary : MusicTint.accent)
                        }
                        .buttonStyle(
                            PlayerGlassCircleButtonStyle(
                                size: 24,
                                tint: pendingImages.isEmpty ? nil : MusicTint.accent,
                                isSelected: !pendingImages.isEmpty,
                                overDarkBackdrop: presentation == .nowPlaying
                            )
                        )
                        .disabled(pendingImages.count >= 3)
                        .help(tr("添加评论图片（右键可从剪贴板粘贴图片）"))
                        .contextMenu {
                            Button(tr("从文件选择图片…"), systemImage: "photo") {
                                pickCommentImageFromDisk()
                            }
                            Button(tr("粘贴剪贴板图片"), systemImage: "doc.on.clipboard") {
                                pasteCommentImageFromClipboard()
                            }
                        }

                        Button {
                            isEmojiPopoverPresented.toggle()
                        } label: {
                            Image(systemName: isEmojiPopoverPresented ? "face.smiling.inverse" : "face.smiling")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(isEmojiPopoverPresented ? MusicTint.accent : .secondary)
                        }
                        .buttonStyle(
                            PlayerGlassCircleButtonStyle(
                                size: 24,
                                tint: isEmojiPopoverPresented ? MusicTint.accent : nil,
                                isSelected: isEmojiPopoverPresented,
                                overDarkBackdrop: presentation == .nowPlaying
                            )
                        )
                        .help(tr("选择表情"))
                        .popover(isPresented: $isEmojiPopoverPresented, arrowEdge: .top) {
                            QipaoEmojiPickerPopover { emoji in
                                composerText.append(emoji.token)
                                isComposerFocused = true
                            } onClose: {
                                isEmojiPopoverPresented = false
                            }
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(Color.primary.opacity(0.065), in: .capsule)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.6)
                    }

                    Button {
                        Task { await submitComment(trackID: trackID) }
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(
                                (trimmedEmpty || remaining < 0)
                                    ? Color.secondary.opacity(0.42)
                                    : Color.white
                            )
                    }
                    .buttonStyle(
                        PlayerGlassCircleButtonStyle(
                            size: 30,
                            tint: (trimmedEmpty || remaining < 0) ? nil : MusicTint.accent,
                            isSelected: !(trimmedEmpty || remaining < 0),
                            overDarkBackdrop: presentation == .nowPlaying
                        )
                    )
                    .disabled(trimmedEmpty || remaining < 0 || isSending)
                    .help(tr("发送评论"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .dropDestination(for: URL.self) { urls, _ in
            var added = false
            for url in urls where pendingImages.count < 3 {
                if let nsImg = NSImage(contentsOf: url) {
                    appendPendingNSImage(nsImg)
                    added = true
                }
            }
            return added
        }
    }

    // MARK: - 评论交互与网络请求

    private func canDelete(_ item: QipaoComment) -> Bool {
        if item.canDelete { return true }
        if let myID = session.profile?.id, !myID.isEmpty, item.user?.id == myID {
            return true
        }
        return false
    }

    private func setQuote(parent: QipaoComment, reply: QipaoComment?) {
        quoteParentComment = parent
        quoteTargetReply = reply
        isComposerFocused = true
    }

    private func clearQuote() {
        quoteParentComment = nil
        quoteTargetReply = nil
    }

    @ViewBuilder
    private func commentImageGallery(
        _ images: [QipaoCommentImage],
        authorName: String,
        compactThumb: Bool = false
    ) -> some View {
        let validImages = images.filter { $0.previewURL != nil || $0.fullSizeURL != nil }
        if validImages.count == 1, let single = validImages.first {
            let side: CGFloat = compactThumb ? 76 : 128
            CommentImageThumbnailButton(
                image: single,
                side: side,
                badgeCount: nil
            ) {
                DesktopCommentImagePreviewController.shared.present(
                    images: validImages,
                    initialIndex: 0,
                    authorName: authorName
                )
            }
        } else if validImages.count > 1 {
            let tileSide: CGFloat = compactThumb ? 58 : (validImages.count == 2 || validImages.count == 4 ? 86 : 74)
            let columnCount = (validImages.count == 2 || validImages.count == 4) ? 2 : 3
            let cols = Array(repeating: GridItem(.fixed(tileSide), spacing: 6), count: columnCount)
            LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
                ForEach(Array(validImages.prefix(9).enumerated()), id: \.offset) { idx, img in
                    CommentImageThumbnailButton(
                        image: img,
                        side: tileSide,
                        badgeCount: (idx == 8 && validImages.count > 9) ? (validImages.count - 9) : nil
                    ) {
                        DesktopCommentImagePreviewController.shared.present(
                            images: validImages,
                            initialIndex: idx,
                            authorName: authorName
                        )
                    }
                }
            }
        }
    }

    private func closeReplyThread() {
        activeReplyParent = nil
        level2Replies = []
        level2Cursor = ""
        level2HasMore = false
        clearQuote()
    }

    private func navigateToAuthor(of item: QipaoComment) {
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

    struct NavigableMention: Sendable {
        let key: String
        let label: String
        let userID: String?
        let artistID: String?
    }

    private static func extractNavigableMentions(from item: QipaoComment) -> [NavigableMention] {
        if let cached = DesktopParsedCommentCache.shared.cachedMentions(for: item.id) {
            return cached
        }
        var out: [NavigableMention] = []
        var seen = Set<String>()

        if let quotedUser = item.replyTo?.user, !quotedUser.id.isEmpty {
            let name = item.replyTo?.authorName ?? quotedUser.displayName
            let key = "u:\(quotedUser.id)"
            if seen.insert(key).inserted {
                out.append(NavigableMention(key: key, label: name, userID: quotedUser.id, artistID: item.replyTo?.userArtistInfo?.artistBrief?.id))
            }
        }

        let segments = DesktopParsedCommentCache.shared.segments(for: item.content, textExtra: item.textExtra)
        for seg in segments {
            if case let .mention(rawMention, uid, aid) = seg, (uid?.isEmpty == false || aid?.isEmpty == false) {
                let cleanLabel = rawMention.hasPrefix("@") ? String(rawMention.dropFirst()) : rawMention
                let key = "\(aid ?? "")|\(uid ?? "")"
                if seen.insert(key).inserted {
                    out.append(NavigableMention(key: key, label: cleanLabel, userID: uid, artistID: aid))
                }
            }
        }
        DesktopParsedCommentCache.shared.storeMentions(out, for: item.id)
        return out
    }

    private func navigateToMention(_ m: NavigableMention) {
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
            model.ui.isNowPlayingPresented = false
        }
        if let aid = m.artistID, !aid.isEmpty {
            model.ui.navigate(to: .artist(QipaoArtist(id: aid, name: m.label)))
        } else if let uid = m.userID, !uid.isEmpty {
            if uid == session.profile?.id {
                model.ui.openProfile()
            } else {
                model.ui.navigate(to: .user(QipaoUserProfile(id: uid, nickname: m.label)))
            }
        }
    }

    private func pickCommentImageFromDisk() {
        guard pendingImages.count < 3 else { return }
        let panel = NSOpenPanel()
        panel.title = tr("选择评论配图")
        panel.prompt = tr("添加")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        for url in panel.urls.prefix(3 - pendingImages.count) {
            if let nsImg = NSImage(contentsOf: url) {
                appendPendingNSImage(nsImg)
            }
        }
    }

    private func pasteCommentImageFromClipboard() {
        guard pendingImages.count < 3 else { return }
        if let imgs = NSPasteboard.general.readObjects(forClasses: [NSImage.self]) as? [NSImage],
           let first = imgs.first {
            appendPendingNSImage(first)
        } else {
            catalog.showToast("剪贴板中未检测到图片")
        }
    }

    private func appendPendingNSImage(_ image: NSImage) {
        guard pendingImages.count < 3 else { return }
        let maxEdge: CGFloat = 1920
        let targetImage: NSImage = {
            let sz = image.size
            guard max(sz.width, sz.height) > maxEdge, sz.width > 0, sz.height > 0 else { return image }
            let scale = maxEdge / max(sz.width, sz.height)
            let newSize = NSSize(width: (sz.width * scale).rounded(), height: (sz.height * scale).rounded())
            let resized = NSImage(size: newSize)
            resized.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: NSRect(origin: .zero, size: newSize), from: .zero, operation: .copy, fraction: 1.0)
            resized.unlockFocus()
            return resized
        }()

        guard let tiff = targetImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else {
            return
        }
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("QipaoCommentImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let localURL = tempDir.appendingPathComponent("\(UUID().uuidString).jpg")
        try? jpeg.write(to: localURL, options: .atomic)
        // 预热缩略图与大图灯箱缓存以实现零延迟预览
        _ = CoverArtwork.shared.cachedImage(forURL: localURL, side: 64)
        if let diskNSImage = NSImage(data: jpeg) {
            DesktopCommentImagePreviewController.imageCache.setObject(diskNSImage, forKey: localURL as NSURL)
            DesktopCommentImagePreviewController.dataCache.setObject(jpeg as NSData, forKey: localURL as NSURL)
        }
        let w = max(rep.pixelsWide, max(1, Int(targetImage.size.width)))
        let h = max(rep.pixelsHigh, max(1, Int(targetImage.size.height)))
        pendingImages.append(QipaoPendingCommentImage(data: jpeg, width: w, height: h, localPreviewURL: localURL))
    }

    private static func prefetchCommentMedia(_ list: [QipaoComment]) {
        var avatarURLs: [URL] = []
        var photoURLs: [URL] = []
        for item in list {
            if let av = item.authorAvatarURL { avatarURLs.append(av) }
            if let imgs = item.imageList {
                for img in imgs {
                    if let p = img.previewURL ?? img.fullSizeURL { photoURLs.append(p) }
                }
            }
            if let replies = item.replyComments {
                for r in replies.prefix(3) {
                    if let av = r.authorAvatarURL { avatarURLs.append(av) }
                    if let imgs = r.imageList {
                        for img in imgs {
                            if let p = img.previewURL ?? img.fullSizeURL { photoURLs.append(p) }
                        }
                    }
                }
            }
        }
        if !avatarURLs.isEmpty {
            CoverArtwork.shared.prefetchURLs(avatarURLs, side: 28)
        }
        if !photoURLs.isEmpty {
            CoverArtwork.shared.prefetchURLs(photoURLs, side: 128)
        }
    }

    private func reloadForCurrentTrack() async {
        comments = []
        totalCount = 0
        cursor = ""
        hasMore = false
        errorMessage = nil
        expandedCommentIDs = []
        closeReplyThread()
        guard let targetInfo = effectiveTarget, !targetInfo.entityID.hasPrefix("local:") else { return }
        let entityID = targetInfo.entityID
        let groupType = targetInfo.groupType

        isLoading = true
        do {
            let resp = try await catalog.commentService.listComments(
                trackID: entityID,
                groupType: groupType,
                count: 50,
                sortType: sortMode.rawValue
            )
            guard !Task.isCancelled else {
                isLoading = false
                return
            }
            let fetched = resp.comments ?? []
            comments = fetched
            Self.prefetchCommentMedia(fetched)
            totalCount = resp.count ?? comments.count
            onCommentCountChanged?(totalCount)
            catalog.updateCachedCommentCount(for: entityID, count: totalCount)
            if customTarget == nil {
                catalog.storeDanmakuComments(fetched, for: entityID)
            }
            cursor = resp.cursor ?? ""
            hasMore = resp.hasMore ?? false
            if let prompts = resp.prompts, let picked = prompts.randomElement(), !picked.isEmpty {
                promptPlaceholder = picked
            } else {
                promptPlaceholder = "说点什么…"
            }
            isLoading = false

            // 后台预拉取最多 3 页评论以减少滚动等待
            var autoPages = 0
            while hasMore, autoPages < 3, !Task.isCancelled, effectiveTarget?.entityID == entityID {
                autoPages += 1
                await loadMoreComments()
            }
        } catch {
            isLoading = false
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func loadMoreComments() async {
        guard let targetInfo = effectiveTarget, !isLoading, hasMore else { return }
        let groupType = targetInfo.groupType
        isLoading = true
        defer { isLoading = false }
        guard let resp = try? await catalog.commentService.listComments(
            trackID: targetInfo.entityID,
            groupType: groupType,
            cursor: cursor,
            count: 50,
            sortType: sortMode.rawValue
        ) else { return }
        let existing = Set(comments.map(\.id))
        let fresh = (resp.comments ?? []).filter { !existing.contains($0.id) }
        comments.append(contentsOf: fresh)
        Self.prefetchCommentMedia(fresh)
        let nextCur = resp.cursor ?? ""
        hasMore = (resp.hasMore ?? false) && !fresh.isEmpty && nextCur != cursor
        cursor = nextCur
    }

    private func openReplyThread(for parent: QipaoComment) async {
        guard let targetInfo = effectiveTarget else { return }
        let groupType = targetInfo.groupType
        clearQuote()
        activeReplyParent = parent
        level2Replies = parent.replyComments ?? []
        level2Cursor = ""
        level2HasMore = false
        isLoadingLevel2 = true

        do {
            let resp = try await catalog.commentService.listReplies(
                commentID: parent.id,
                trackID: targetInfo.entityID,
                groupType: groupType,
                cursor: "",
                count: 50
            )
            guard activeReplyParent?.id == parent.id else {
                isLoadingLevel2 = false
                return
            }
            if let fetched = resp.replyInfos, !fetched.isEmpty {
                level2Replies = fetched
                Self.prefetchCommentMedia(fetched)
            }
            level2Cursor = resp.cursor ?? ""
            level2HasMore = resp.hasMore ?? false
            isLoadingLevel2 = false

            var autoPages = 0
            while level2HasMore, autoPages < 3, !Task.isCancelled, activeReplyParent?.id == parent.id {
                autoPages += 1
                await loadMoreReplies()
            }
        } catch {
            isLoadingLevel2 = false
        }
    }

    private func loadMoreReplies() async {
        guard let targetInfo = effectiveTarget,
              let parent = activeReplyParent,
              !isLoadingLevel2,
              level2HasMore else { return }
        let groupType = targetInfo.groupType
        isLoadingLevel2 = true
        defer { isLoadingLevel2 = false }
        guard let resp = try? await catalog.commentService.listReplies(
            commentID: parent.id,
            trackID: targetInfo.entityID,
            groupType: groupType,
            cursor: level2Cursor,
            count: 50
        ) else { return }
        let existing = Set(level2Replies.map(\.id))
        let fresh = (resp.replyInfos ?? []).filter { !existing.contains($0.id) }
        level2Replies.append(contentsOf: fresh)
        Self.prefetchCommentMedia(fresh)
        let nextCur = resp.cursor ?? ""
        level2HasMore = (resp.hasMore ?? false) && !fresh.isEmpty && nextCur != level2Cursor
        level2Cursor = nextCur
    }

    private func toggleDigg(
        target: QipaoComment,
        parentCommentID: String,
        replyID: String?
    ) async {
        guard let targetInfo = effectiveTarget else { return }
        let nextDigged = !target.isDigged
        let baselineBefore = nextDigged ? target.countDigged : max(0, target.countDigged - 1)
        mutateComment(id: target.id) { item in
            item.isDigged = nextDigged
            item.countDigged = max(0, item.countDigged + (nextDigged ? 1 : -1))
        }
        do {
            try await catalog.commentService.setCommentDigged(
                trackID: targetInfo.entityID,
                groupType: targetInfo.groupType,
                commentID: parentCommentID,
                replyID: replyID,
                serviceID: target.serviceID,
                currentCount: baselineBefore,
                digged: nextDigged
            )
            let activeSID = QipaoCookieJar.shared.allCookies["sessionid"]
                ?? QipaoCookieJar.shared.allCookies["sessionid_ss"]
                ?? ""
            if nextDigged, !activeSID.isEmpty, !QipaoTicketGuardSigner.shared.hasBoundTicket(forSessionID: activeSID) {
                catalog.showToast("当前登录态缺少新版零信任签名，重新扫码登录一次即可将评论点赞同步至手机端")
            }
        } catch {
            mutateComment(id: target.id) { item in
                item.isDigged = !nextDigged
                item.countDigged = max(0, item.countDigged + (nextDigged ? -1 : 1))
            }
            catalog.showToast("点赞评论失败，请稍后重试")
        }
    }

    private func submitComment(trackID: String) async {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || !pendingImages.isEmpty), !isSending else { return }
        isSending = true
        defer { isSending = false }

        let targetParentID = quoteParentComment?.id ?? activeReplyParent?.id
        let targetReply = quoteTargetReply
        let attachments = pendingImages
        let groupType = effectiveTarget?.groupType ?? QipaoCommentService.groupType(
            forMediaType: player.current?.qipaoMediaType ?? "track"
        )

        let created: QipaoComment
        do {
            guard let postResult = try await catalog.commentService.createComment(
                trackID: trackID,
                groupType: groupType,
                text: trimmed,
                attachedImages: attachments,
                replyToCommentID: targetParentID,
                replyToReply: targetReply,
                author: session.profile
            ) else {
                catalog.showToast("评论发布失败，请稍后重试")
                return
            }
            created = postResult
        } catch {
            catalog.showToast(error.localizedDescription.isEmpty ? "评论发布失败，请稍后重试" : error.localizedDescription)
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
        onCommentCountChanged?(totalCount)
        catalog.updateCachedCommentCount(for: trackID, count: totalCount)
        composerText = ""
        pendingImages = []
        clearQuote()
        catalog.showToast("评论已发布")
    }

    private func deleteComment(
        _ item: QipaoComment,
        parentComment: QipaoComment,
        replyTarget: QipaoComment?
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
            onCommentCountChanged?(totalCount)
            if let entityID = effectiveTarget?.entityID {
                catalog.updateCachedCommentCount(for: entityID, count: totalCount)
            }
            catalog.showToast("评论已删除")
        } catch {
            catalog.showToast("删除失败，请稍后重试")
        }
    }

    private func mutateComment(id: String, _ transform: (inout QipaoComment) -> Void) {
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

    // MARK: - 相对时间与数字缩写格式化

    private static func formatRelativeDate(_ epoch: Int64, ip: String?) -> String {
        let now = Date()
        let date = Date(timeIntervalSince1970: TimeInterval(epoch))
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let minutes = seconds / 60
        let hours = seconds / 3600
        let days = seconds / 86_400

        let rel: String
        if minutes < 1 {
            rel = tr("刚刚")
        } else if minutes < 60 {
            rel = tr("\(minutes) 分钟前")
        } else if hours < 24 {
            rel = tr("\(hours) 小时前")
        } else if days < 7 {
            rel = tr("\(days) 天前")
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
            let localizedIP = QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(ip) : ip
            return "\(rel) · \(localizedIP)"
        }
        return rel
    }

    private static func formatAbbreviatedCount(_ count: Int) -> String {
        switch QipaoL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 {
                return String(format: "%.1fM", Double(count) / 1_000_000.0)
            }
            if count >= 1_000 {
                return String(format: "%.1fK", Double(count) / 1_000.0)
            }
            return "\(count)"
        case .zhHant:
            if count >= 100_000_000 {
                return String(format: "%.1f億", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1f萬", Double(count) / 10_000.0)
            }
            return "\(count)"
        case .zhHans:
            if count >= 100_000_000 {
                return String(format: "%.1f亿", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1fw", Double(count) / 10_000.0)
            }
            return "\(count)"
        }
    }
}

// MARK: - 评论内联表情与提及富文本缓存及渲染器

/// 线程安全的评论分词、富文本拼接与提及解析缓存，确保滚动百条评论时零正则开销。
private final class DesktopParsedCommentCache: @unchecked Sendable {
    private struct SegmentKey: Hashable, Sendable {
        let content: String
        let textExtra: [QipaoCommentTextExtra]?
    }

    private struct ComposedTextKey: Hashable, Sendable {
        let prefix: String
        let content: String
        let textExtra: [QipaoCommentTextExtra]?
        let emojiHalfPt: Int
    }

    static let shared = DesktopParsedCommentCache()

    private let lock = NSLock()
    private var segmentMap: [SegmentKey: [QipaoCommentSegment]] = [:]
    private var segmentOrder: [SegmentKey] = []
    private var textMap: [ComposedTextKey: Text] = [:]
    private var textOrder: [ComposedTextKey] = []
    private var mentionMap: [String: [DesktopCommentsPane.NavigableMention]] = [:]
    private var mentionOrder: [String] = []
    private let capacity = 1024

    func segments(for content: String, textExtra: [QipaoCommentTextExtra]?) -> [QipaoCommentSegment] {
        let key = SegmentKey(content: content, textExtra: textExtra)
        lock.lock()
        if let hit = segmentMap[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let parsed = QipaoEmojiCatalog.shared.tokenize(content, textExtra: textExtra)
        lock.lock()
        if segmentMap[key] == nil {
            segmentOrder.append(key)
            if segmentOrder.count > capacity, let oldest = segmentOrder.first {
                segmentOrder.removeFirst()
                segmentMap.removeValue(forKey: oldest)
            }
        }
        segmentMap[key] = parsed
        lock.unlock()
        return parsed
    }

    @MainActor
    func composedText(
        prefix: String,
        content: String,
        textExtra: [QipaoCommentTextExtra]?,
        emojiHeight: CGFloat
    ) -> Text {
        let key = ComposedTextKey(
            prefix: prefix,
            content: content,
            textExtra: textExtra,
            emojiHalfPt: Int((emojiHeight * 2).rounded())
        )
        lock.lock()
        if let hit = textMap[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        var acc = prefix.isEmpty
            ? Text(verbatim: "")
            : Text(verbatim: prefix).foregroundColor(.secondary)

        let parsed = segments(for: content, textExtra: textExtra)
        for seg in parsed {
            switch seg {
            case .text(let str):
                acc = acc + Text(verbatim: str)
            case .mention(let mention, _, _):
                acc = acc + Text(verbatim: mention).foregroundColor(MusicTint.accent)
            case .emoji(let name, _, _):
                if let nsImg = QipaoEmojiCatalog.shared.inlineImage(forName: name, height: emojiHeight) {
                    acc = acc + Text("\(Image(nsImage: nsImg))").baselineOffset(-3.5)
                } else {
                    acc = acc + Text(verbatim: "[\(name)]")
                }
            }
        }

        lock.lock()
        if textMap[key] == nil {
            textOrder.append(key)
            if textOrder.count > capacity, let oldest = textOrder.first {
                textOrder.removeFirst()
                textMap.removeValue(forKey: oldest)
            }
        }
        textMap[key] = acc
        lock.unlock()
        return acc
    }

    func cachedMentions(for commentID: String) -> [DesktopCommentsPane.NavigableMention]? {
        guard !commentID.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return mentionMap[commentID]
    }

    func storeMentions(_ mentions: [DesktopCommentsPane.NavigableMention], for commentID: String) {
        guard !commentID.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        if mentionMap[commentID] == nil {
            mentionOrder.append(commentID)
            if mentionOrder.count > capacity, let oldest = mentionOrder.first {
                mentionOrder.removeFirst()
                mentionMap.removeValue(forKey: oldest)
            }
        }
        mentionMap[commentID] = mentions
    }
}

/// 值等判重的内联表情与提及富文本评论视图。
struct QipaoRichCommentText: View, Equatable {
    nonisolated let prefix: String
    nonisolated let content: String
    nonisolated let textExtra: [QipaoCommentTextExtra]?
    nonisolated var fontSize: CGFloat = 13
    nonisolated var emojiHeight: CGFloat = 20
    var textColor: Color = .primary

    nonisolated static func == (lhs: QipaoRichCommentText, rhs: QipaoRichCommentText) -> Bool {
        lhs.prefix == rhs.prefix
            && lhs.content == rhs.content
            && lhs.textExtra == rhs.textExtra
            && lhs.fontSize == rhs.fontSize
            && lhs.emojiHeight == rhs.emojiHeight
            && lhs.textColor == rhs.textColor
    }

    var body: some View {
        DesktopParsedCommentCache.shared.composedText(
            prefix: prefix,
            content: content,
            textExtra: textExtra,
            emojiHeight: emojiHeight
        )
        .font(.system(size: fontSize))
        .foregroundStyle(textColor.opacity(textColor == .primary ? 0.90 : 1.0))
    }
}

// MARK: - 原生全量表情选择气泡窗

private struct QipaoEmojiPickerPopover: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all = "全部"
        case keyboard = "常用"

        var id: String { rawValue }
        var displayTitle: String { tr(rawValue) }
    }

    let onSelect: (QipaoEmojiItem) -> Void
    let onClose: () -> Void

    @State private var hoveredItem: QipaoEmojiItem?
    @State private var searchQuery = ""
    @State private var scope: Scope = .all
    @State private var cachedEmojis: [QipaoEmojiItem] = []
    @State private var cachedRows: [[QipaoEmojiItem]] = []

    private static let rowColumnCount = 7

    private func reloadEmojiRows() {
        let list = QipaoEmojiCatalog.shared.search(searchQuery, includeHidden: scope == .all)
        cachedEmojis = list
        cachedRows = Self.chunkedRows(list)
    }

    private static func chunkedRows(_ items: [QipaoEmojiItem]) -> [[QipaoEmojiItem]] {
        guard !items.isEmpty else { return [] }
        var rows: [[QipaoEmojiItem]] = []
        rows.reserveCapacity((items.count + rowColumnCount - 1) / rowColumnCount)
        var idx = 0
        while idx < items.count {
            let end = min(idx + rowColumnCount, items.count)
            rows.append(Array(items[idx..<end]))
            idx = end
        }
        return rows
    }

    var body: some View {
        let lang = AppLocalization.shared.language

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(hoveredItem.map {
                    "[\(lang == .zhHant ? QipaoL10n.toTraditionalChinese($0.name) : $0.name)]"
                } ?? tr("抖音与汽水全量表情（\(cachedEmojis.count)）"))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(hoveredItem != nil ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)

                Spacer(minLength: 6)

                Picker("", selection: $scope) {
                    ForEach(Scope.allCases) { s in
                        Text(s.displayTitle).lineLimit(1).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .fixedSize(horizontal: true, vertical: false)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(PlayerGlassCircleButtonStyle(size: 22))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                TextField(tr("搜索表情（如：尴尬流汗、无语流汗、星星眼）"), text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(PlayerSpringInteractiveButtonStyle())
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 7, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            Divider()

            if cachedEmojis.isEmpty {
                ContentUnavailableView.search(text: searchQuery)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(cachedRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 8) {
                                ForEach(row) { item in
                                    Button {
                                        onSelect(item)
                                    } label: {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(hoveredItem?.id == item.id ? Color.primary.opacity(0.09) : Color.clear)

                                            if let img = QipaoEmojiCatalog.shared.image(forResourceName: item.resourceName) {
                                                Image(nsImage: img)
                                                    .resizable()
                                                    .interpolation(.high)
                                                    .scaledToFit()
                                                    .frame(width: 28, height: 28)
                                            }
                                        }
                                        .frame(width: 40, height: 40)
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(PlayerSpringInteractiveButtonStyle())
                                    .onHover { hovering in
                                        hoveredItem = hovering ? item : (hoveredItem?.id == item.id ? nil : hoveredItem)
                                    }
                                    .help("[\(item.name)]")
                                }
                                if row.count < Self.rowColumnCount {
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(width: 384, height: 344)
        .onAppear {
            reloadEmojiRows()
        }
        .onChange(of: searchQuery) { _, _ in
            reloadEmojiRows()
        }
        .onChange(of: scope) { _, _ in
            reloadEmojiRows()
        }
    }
}

// MARK: - 评论配图缩略图与大图预览灯箱

private struct CommentImageThumbnailButton: View {
    let image: QipaoCommentImage
    let side: CGFloat
    let badgeCount: Int?
    let onOpen: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            ZStack(alignment: .bottomTrailing) {
                DesktopArtworkView(url: image.previewURL ?? image.fullSizeURL, side: side, cornerRadius: 8)
                    .frame(width: side, height: side)
                    .scaleEffect(isHovered ? 1.025 : 1.0)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white.opacity(isHovered ? 0.24 : 0.08), lineWidth: 0.75)
                    }

                if isHovered {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.55), in: .circle)
                        .padding(6)
                        .transition(.opacity)
                }

                if let badgeCount, badgeCount > 0 {
                    Text("+\(badgeCount)")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.48))
                        .clipShape(.rect(cornerRadius: 8, style: .continuous))
                }
            }
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .contentShape(.rect)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle())
        .onHover { isHovered = $0 }
        .help(tr("点击查看大图"))
        .contextMenu {
            Button(tr("查看大图"), systemImage: "magnifyingglass") {
                onOpen()
            }
            if let url = image.fullSizeURL ?? image.previewURL {
                Button(tr("复制图片"), systemImage: "doc.on.doc") {
                    Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: url) }
                }
                Button(tr("保存图片…"), systemImage: "arrow.down.to.line") {
                    Task { await DesktopCommentImagePreviewController.saveRemoteImage(from: url) }
                }
            }
        }
    }
}

@MainActor
final class DesktopCommentImagePreviewController {
    static let shared = DesktopCommentImagePreviewController()

    fileprivate static let imageCache = NSCache<NSURL, NSImage>()
    fileprivate static let dataCache = NSCache<NSURL, NSData>()

    private var panel: LightboxPanel?

    func presentCover(url: URL, title: String) {
        let wrapped = QipaoCommentImage(localFileURL: url)
        present(images: [wrapped], initialIndex: 0, authorName: title, customHeaderTitle: tr("《\(title)》高清封面"))
    }

    func present(
        images: [QipaoCommentImage],
        initialIndex: Int,
        authorName: String,
        customHeaderTitle: String? = nil
    ) {
        guard !images.isEmpty else { return }
        dismissImmediate()

        let anchorRect = NSApp.mainWindow?.frame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 120, y: 80, width: 1120, height: 740)

        let created = LightboxPanel(
            contentRect: anchorRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.level = .floating
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        created.isMovable = false

        let safeIndex = min(max(initialIndex, 0), images.count - 1)
        let rootView = DesktopCommentImageLightboxView(
            images: images,
            initialIndex: safeIndex,
            authorName: authorName,
            customHeaderTitle: customHeaderTitle,
            onDismiss: { [weak self] in
                self?.dismissAnimated()
            }
        )
        created.contentView = NSHostingView(rootView: rootView)
        created.alphaValue = 0

        if let parent = NSApp.mainWindow {
            parent.addChildWindow(created, ordered: .above)
        }
        created.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            created.animator().alphaValue = 1
        }
        self.panel = created
    }

    func dismissAnimated() {
        guard let closing = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            closing.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                closing.parent?.removeChildWindow(closing)
                closing.orderOut(nil)
            }
        }
    }

    private func dismissImmediate() {
        guard let existing = panel else { return }
        panel = nil
        existing.parent?.removeChildWindow(existing)
        existing.orderOut(nil)
    }

    static func fetchImageAndData(for url: URL) async -> (NSImage, Data)? {
        if let cachedImg = imageCache.object(forKey: url as NSURL),
           let cachedData = dataCache.object(forKey: url as NSURL) {
            return (cachedImg, cachedData as Data)
        }
        if url.isFileURL {
            guard let data = try? Data(contentsOf: url),
                  let img = NSImage(data: data) else {
                return nil
            }
            imageCache.setObject(img, forKey: url as NSURL)
            dataCache.setObject(data as NSData, forKey: url as NSURL)
            return (img, data)
        }
        var req = URLRequest(url: url)
        req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
        req.timeoutInterval = 12
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let img = NSImage(data: data) else {
            return nil
        }
        imageCache.setObject(img, forKey: url as NSURL)
        dataCache.setObject(data as NSData, forKey: url as NSURL)
        return (img, data)
    }

    @discardableResult
    static func copyRemoteImage(from url: URL) async -> Bool {
        guard let (img, _) = await fetchImageAndData(for: url) else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.writeObjects([img])
    }

    static func saveRemoteImage(from url: URL, suggestedName: String? = nil) async {
        guard let (img, rawData) = await fetchImageAndData(for: url) else { return }
        let savePanel = NSSavePanel()
        savePanel.title = tr("保存图片")
        savePanel.prompt = tr("保存")
        let baseName = suggestedName?.replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        savePanel.nameFieldStringValue = (baseName?.isEmpty == false)
            ? "\(baseName!).jpg"
            : "\(tr("汽水音乐图片"))-\(Int(Date().timeIntervalSince1970)).jpg"
        savePanel.canCreateDirectories = true
        guard savePanel.runModal() == .OK, let dest = savePanel.url else { return }

        if let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.95]) {
            try? jpeg.write(to: dest, options: .atomic)
        } else {
            try? rawData.write(to: dest, options: .atomic)
        }
    }
}

private final class LightboxPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        DesktopCommentImagePreviewController.shared.dismissAnimated()
    }
}

private struct DesktopCommentImageLightboxView: View {
    let images: [QipaoCommentImage]
    let authorName: String
    let customHeaderTitle: String?
    let onDismiss: () -> Void

    @State private var currentIndex: Int
    @State private var loadedImage: NSImage?
    @State private var loadedData: Data?
    @State private var isLoadingFullRes = false
    @State private var scale: CGFloat = 1.0
    @State private var gestureMagnification: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var rotationDegrees: Double = 0
    @State private var copiedBadge = false
    @FocusState private var isFocused: Bool

    init(
        images: [QipaoCommentImage],
        initialIndex: Int,
        authorName: String,
        customHeaderTitle: String? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.images = images
        self.authorName = authorName
        self.customHeaderTitle = customHeaderTitle
        self.onDismiss = onDismiss
        _currentIndex = State(initialValue: initialIndex)
    }

    private var activeItem: QipaoCommentImage {
        images[min(max(currentIndex, 0), images.count - 1)]
    }

    private var effectiveScale: CGFloat {
        min(max(scale * gestureMagnification, 0.5), 5.0)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        GeometryReader { geo in
            ZStack {
                // 半透明磨砂暗色遮罩，点击空白区域关闭预览
                Rectangle()
                    .fill(.black.opacity(0.76))
                    .background(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture {
                        onDismiss()
                    }

                // 可缩放拖拽的主图预览舞台
                imageStage(in: geo.size)

                // 多图评论左右翻页箭头
                if images.count > 1 {
                    HStack {
                        navArrow(systemName: "chevron.left", enabled: currentIndex > 0) {
                            stepImage(by: -1)
                        }
                        Spacer()
                        navArrow(systemName: "chevron.right", enabled: currentIndex + 1 < images.count) {
                            stepImage(by: 1)
                        }
                    }
                    .padding(.horizontal, 22)
                }

                // 顶部作者信息、序号徽标与关闭按钮栏
                VStack {
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Text(customHeaderTitle ?? tr("来自 @\(authorName) 的评论配图"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)

                            if images.count > 1 {
                                Text("\(currentIndex + 1) / \(images.count)")
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.65))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(.white.opacity(0.14), in: .capsule)
                            }

                            if isLoadingFullRes {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.white)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.45), in: .capsule)

                        Spacer()

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(PlayerGlassCircleButtonStyle(size: 34, overDarkBackdrop: true))
                        .help(tr("关闭预览（Esc）"))
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 18)

                    Spacer()

                    bottomToolbar
                        .padding(.bottom, 22)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
        }
        .onKeyPress(.escape) {
            onDismiss()
            return .handled
        }
        .onKeyPress(.space) {
            onDismiss()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            guard images.count > 1, currentIndex > 0 else { return .ignored }
            stepImage(by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard images.count > 1, currentIndex + 1 < images.count else { return .ignored }
            stepImage(by: 1)
            return .handled
        }
        .task(id: currentIndex) {
            await loadActiveImage()
        }
    }

    @ViewBuilder
    private func imageStage(in viewport: CGSize) -> some View {
        let maxW = max(viewport.width - 140, 240)
        let maxH = max(viewport.height - 150, 220)

        if let loadedImage {
            Image(nsImage: loadedImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(maxWidth: maxW, maxHeight: maxH)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.55), radius: 28, y: 12)
                .rotationEffect(.degrees(rotationDegrees))
                .scaleEffect(effectiveScale)
                .offset(offset)
                .onTapGesture(count: 2) {
                    withAnimation(.spring(duration: 0.26, bounce: 0.06)) {
                        if scale > 1.05 {
                            scale = 1.0
                            offset = .zero
                        } else {
                            scale = 2.2
                        }
                    }
                }
                .gesture(
                    MagnifyGesture()
                        .onChanged { val in
                            gestureMagnification = val.magnification
                        }
                        .onEnded { val in
                            let settled = min(max(scale * val.magnification, 1.0), 4.5)
                            withAnimation(.spring(duration: 0.22)) {
                                scale = settled
                                gestureMagnification = 1.0
                                if settled <= 1.02 { offset = .zero }
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { val in
                            guard effectiveScale > 1.02 else { return }
                            offset = CGSize(
                                width: dragStartOffset.width + val.translation.width,
                                height: dragStartOffset.height + val.translation.height
                            )
                        }
                        .onEnded { _ in
                            dragStartOffset = offset
                            if effectiveScale <= 1.02 {
                                withAnimation(.spring(duration: 0.22)) {
                                    offset = .zero
                                    dragStartOffset = .zero
                                }
                            }
                        }
                )
                .contextMenu {
                    Button(tr("复制图片"), systemImage: "doc.on.doc") {
                        copyCurrentImage()
                    }
                    Button(tr("保存图片…"), systemImage: "arrow.down.to.line") {
                        Task { await saveCurrentImage() }
                    }
                    Divider()
                    Button(tr("关闭预览"), systemImage: "xmark") {
                        onDismiss()
                    }
                }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(.white)
                Text(tr("正在加载原图…"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private func navArrow(systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.32))
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 42, overDarkBackdrop: true))
        .disabled(!enabled)
    }

    private var bottomToolbar: some View {
        PlayerLiquidGlassGroup(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(duration: 0.22)) {
                        scale = max(1.0, scale - 0.35)
                        if scale <= 1.02 {
                            offset = .zero
                            dragStartOffset = .zero
                        }
                    }
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 30, overDarkBackdrop: true))
                .disabled(scale <= 1.01)
                .help(tr("缩小"))

                Button {
                    withAnimation(.spring(duration: 0.24)) {
                        scale = 1.0
                        offset = .zero
                        dragStartOffset = .zero
                        rotationDegrees = 0
                    }
                } label: {
                    Text("\(Int((effectiveScale * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .frame(minWidth: 44)
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        overDarkBackdrop: true,
                        horizontalPadding: 8,
                        verticalPadding: 4
                    )
                )
                .help(tr("重置缩放与旋转"))

                Button {
                    withAnimation(.spring(duration: 0.22)) {
                        scale = min(4.5, scale + 0.45)
                    }
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 30, overDarkBackdrop: true))
                .disabled(scale >= 4.4)
                .help(tr("放大"))

                Divider().frame(height: 14).overlay(.white.opacity(0.22))

                Button {
                    withAnimation(.spring(duration: 0.26, bounce: 0.08)) {
                        rotationDegrees += 90
                    }
                } label: {
                    Image(systemName: "rotate.right")
                }
                .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 30, overDarkBackdrop: true))
                .help(tr("顺时针旋转 90°"))

                Button {
                    copyCurrentImage()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedBadge ? "checkmark" : "doc.on.doc")
                        Text(tr(copiedBadge ? "已复制" : "复制"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(copiedBadge ? QipaoBrandTokens.sodaMint : .white)
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        tint: copiedBadge ? QipaoBrandTokens.sodaMint : nil,
                        overDarkBackdrop: true,
                        horizontalPadding: 10,
                        verticalPadding: 4.5
                    )
                )
                .disabled(loadedImage == nil)
                .help(tr("复制图片到剪贴板"))

                Button {
                    Task { await saveCurrentImage() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.to.line")
                        Text(tr("保存"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(
                    PlayerGlassCapsuleButtonStyle(
                        overDarkBackdrop: true,
                        horizontalPadding: 10,
                        verticalPadding: 4.5
                    )
                )
                .disabled(loadedImage == nil)
                .help(tr("保存原图到本地"))
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white.opacity(0.94))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .modifier(DesktopNowPlayingGlassCapsule())
        }
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }

    private func stepImage(by delta: Int) {
        let next = min(max(currentIndex + delta, 0), images.count - 1)
        guard next != currentIndex else { return }
        scale = 1.0
        offset = .zero
        dragStartOffset = .zero
        rotationDegrees = 0
        currentIndex = next
    }

    private func loadActiveImage() async {
        let item = activeItem
        loadedImage = nil
        loadedData = nil

        // 优先展示已缓存缩略图，随后无缝升级为原图高清图源
        if let thumbURL = item.previewURL, thumbURL != item.fullSizeURL {
            if let cachedThumb = DesktopCommentImagePreviewController.imageCache.object(forKey: thumbURL as NSURL) {
                loadedImage = cachedThumb
            } else if let (thumbImg, thumbData) = await DesktopCommentImagePreviewController.fetchImageAndData(for: thumbURL) {
                if loadedImage == nil {
                    loadedImage = thumbImg
                    loadedData = thumbData
                }
            }
        }

        guard let fullURL = item.fullSizeURL ?? item.previewURL else { return }
        isLoadingFullRes = true
        defer { isLoadingFullRes = false }
        if let (fullImg, fullData) = await DesktopCommentImagePreviewController.fetchImageAndData(for: fullURL) {
            guard !Task.isCancelled else { return }
            loadedImage = fullImg
            loadedData = fullData
        }
    }

    private func copyCurrentImage() {
        guard let loadedImage else { return }
        NSPasteboard.general.clearContents()
        _ = NSPasteboard.general.writeObjects([loadedImage])
        withAnimation(.easeOut(duration: 0.15)) {
            copiedBadge = true
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    copiedBadge = false
                }
            }
        }
    }

    private func saveCurrentImage() async {
        guard let url = activeItem.fullSizeURL ?? activeItem.previewURL else { return }
        await DesktopCommentImagePreviewController.saveRemoteImage(from: url, suggestedName: customHeaderTitle != nil ? authorName : nil)
    }
}

// MARK: - 举报评论弹窗面板

private struct DesktopReportCommentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let comment: QipaoComment
    let onSubmit: (Int, String) -> Void

    private static let reasons: [(code: Int, title: String)] = [
        (1, "垃圾广告或刷屏营销"),
        (2, "人身攻击或不友善言论"),
        (3, "低俗色情或违法违规内容"),
        (4, "与本首歌曲无关的灌水内容")
    ]

    @State private var selectedCode = 1
    @State private var extraNote = ""

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("举报评论"))
                .font(.system(size: 16, weight: .semibold))

            Text(tr("举报 @\(comment.authorName) 的评论：「\(comment.content.prefix(40))」"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            PlayerLiquidGlassGroup(spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Self.reasons, id: \.code) { reason in
                        let isSelected = (selectedCode == reason.code)
                        Button {
                            selectedCode = reason.code
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(isSelected ? MusicTint.accent : .secondary)
                                Text(tr(reason.title))
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                        }
                        .buttonStyle(PlayerGlassRoundedTileButtonStyle(cornerRadius: 8, isSelected: isSelected))
                    }
                }
            }

            TextField(tr("选填：补充举报说明…"), text: $extraNote)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))

            PlayerLiquidGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Spacer()
                    Button(tr("取消")) { dismiss() }
                        .font(.system(size: 12.5, weight: .medium))
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                horizontalPadding: 14,
                                verticalPadding: 6
                            )
                        )
                    Button(tr("提交举报")) {
                        onSubmit(selectedCode, extraNote.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            tint: MusicTint.accent,
                            isProminent: true,
                            horizontalPadding: 15,
                            verticalPadding: 6
                        )
                    )
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 360)
    }
}

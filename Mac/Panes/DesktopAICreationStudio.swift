import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - #2 Official Qishui Cloud AI Song Creation Studio (`汽水 AI 创作工坊`)

struct DesktopAICreationStudioSheet: View {
    private enum ComposeMode: String, CaseIterable, Identifiable {
        case inspiration
        case customLyrics

        var id: String { rawValue }
        var label: String {
            switch self {
            case .inspiration: tr("灵感创作")
            case .customLyrics: tr("自定义写词")
            }
        }
    }

    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    @State private var mode: ComposeMode = .inspiration
    @State private var songTitle = ""
    @State private var promptText = ""
    @State private var lyricText = ""
    @State private var selectedTags: [String: String] = [:]
    @State private var isEnrichingLyrics = false
    @State private var isGeneratingSong = false
    @State private var statusBanner: String?
    @State private var renameTarget: QipaoAICreationItem?
    @State private var renameInput = ""
    @State private var inspectingLyricItem: QipaoAICreationItem?

    private var authorName: String {
        session.profile?.displayName ?? "汽水 AI 创作"
    }

    private var hasGeneratingItems: Bool {
        catalog.aiCreations.contains(where: \.isGenerating)
    }

    private var playableCreations: [QipaoTrack] {
        catalog.aiCreations
            .filter(\.isPlayableReady)
            .map { $0.asPlayableTrack(fallbackAuthor: authorName) }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(spacing: 0) {
            studioHeader
            Divider().opacity(0.65)

            HStack(spacing: 0) {
                composerColumn
                    .frame(width: 396)

                Divider().opacity(0.65)

                creationsLibraryColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 840, height: 590)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            if catalog.aiCreations.isEmpty {
                await catalog.refreshAICreations(authorName: authorName)
            }
        }
        .task(id: hasGeneratingItems) {
            guard hasGeneratingItems else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled else { break }
                let pendingIDs = catalog.aiCreations.filter(\.isGenerating).map(\.creationID)
                guard !pendingIDs.isEmpty else { break }
                await catalog.pollGeneratingAICreations(authorName: authorName)
            }
        }
        .sheet(item: $renameTarget) { target in
            DesktopNameSheet(
                title: "重命名 AI 作品",
                placeholder: "输入歌曲名称",
                name: $renameInput
            ) {
                let updated = renameInput
                let cid = target.creationID
                renameTarget = nil
                Task {
                    await catalog.renameAICreation(
                        creationID: cid,
                        newTitle: updated,
                        authorName: authorName
                    )
                }
            }
        }
        .sheet(item: $inspectingLyricItem) { item in
            DesktopAICreationLyricDetailSheet(item: item) { loadedPrompt, loadedLyric, loadedTitle in
                if let loadedTitle, !loadedTitle.isEmpty { songTitle = loadedTitle }
                if let loadedPrompt, !loadedPrompt.isEmpty { promptText = loadedPrompt }
                if let loadedLyric, !loadedLyric.isEmpty {
                    lyricText = loadedLyric
                    mode = .customLyrics
                }
                inspectingLyricItem = nil
            }
            .environmentObject(catalog)
        }
    }

    private var studioHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("汽水 AI 创作工坊"))
                    .font(.system(size: 16, weight: .semibold))

                Text(tr("云端人声编曲与写词 · 与汽水音乐 App 实时双向同步"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let statusBanner, !statusBanner.isEmpty {
                Text(statusBanner)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Button {
                Task { await catalog.refreshAICreations(authorName: authorName) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(catalog.isLoadingAICreations)
            .help(tr("同步云端 AI 作品"))

            Button(tr("完成")) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private var composerColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("", selection: $mode) {
                    ForEach(ComposeMode.allCases) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("歌曲标题（选填）"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    TextField(tr("留空则由汽水 AI 自动拟题"), text: $songTitle)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("创作灵感与曲风描述"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(promptText.count)/\(catalog.aiCreationConfig.promptMaxLen)")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }

                    TextEditor(text: $promptText)
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(minHeight: mode == .inspiration ? 108 : 74, maxHeight: mode == .inspiration ? 128 : 88)
                        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.6)
                        }
                        .overlay(alignment: .topLeading) {
                            if promptText.isEmpty {
                                Text(tr(catalog.aiCreationConfig.promptPlaceholder))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .allowsHitTesting(false)
                            }
                        }
                }

                ForEach(catalog.aiCreationConfig.tags) { group in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(group.localizedTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        FlowTagWrap(items: group.tagItems, spacing: 6) { tag in
                            let chosen = selectedTags[group.id] == tag.id
                            Button {
                                if chosen {
                                    selectedTags.removeValue(forKey: group.id)
                                } else {
                                    selectedTags[group.id] = tag.id
                                }
                            } label: {
                                Text(tag.localizedText)
                                    .font(.system(size: 11.5, weight: chosen ? .semibold : .regular))
                                    .foregroundStyle(chosen ? Color.white : Color.primary.opacity(0.84))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        chosen ? MusicTint.accent : Color.primary.opacity(0.05),
                                        in: .capsule
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                chosen ? Color.clear : Color.primary.opacity(0.10),
                                                lineWidth: 0.5
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if mode == .customLyrics {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(tr("歌词内容"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Button {
                                Task { await runLyricEnrich() }
                            } label: {
                                HStack(spacing: 4) {
                                    if isEnrichingLyrics {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "wand.and.stars")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    Text(tr(lyricText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "AI 自动写词" : "AI 润色歌词"))
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isEnrichingLyrics || (promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && lyricText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                        }

                        TextEditor(text: $lyricText)
                            .font(.system(size: 12.5))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(minHeight: 116, maxHeight: 150)
                            .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.6)
                            }
                            .overlay(alignment: .topLeading) {
                                if lyricText.isEmpty {
                                    Text(tr(catalog.aiCreationConfig.lyricPlaceholder))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 11)
                                        .allowsHitTesting(false)
                                }
                            }
                    }
                }

                Button {
                    Task { await triggerSongGeneration() }
                } label: {
                    HStack(spacing: 6) {
                        if isGeneratingSong {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(tr(isGeneratingSong ? "正在提交云端编曲…" : "开始创作歌曲"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .controlSize(.large)
                .disabled(isGeneratingSong || (promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && lyricText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
            .padding(20)
        }
    }

    private var creationsLibraryColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("我的 AI 作品"))
                    .font(.system(size: 14, weight: .semibold))

                Text("\(catalog.aiCreations.count)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                if !playableCreations.isEmpty {
                    Button {
                        if let first = playableCreations.first {
                            library.upsertQipaoTracks(playableCreations)
                            player.play(first, in: playableCreations)
                        }
                    } label: {
                        Label(tr("全部播放"), systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider().opacity(0.5)

            if catalog.isLoadingAICreations && catalog.aiCreations.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if catalog.aiCreations.isEmpty {
                ContentUnavailableView(
                    tr("暂无 AI 创作歌曲"),
                    systemImage: "music.quarternote.3",
                    description: Text(tr("在左侧输入一句灵感或歌词，即可生成带完整人声演唱的原创单曲。"))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(catalog.aiCreations) { item in
                            aiCreationRow(item)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private func aiCreationRow(_ item: QipaoAICreationItem) -> some View {
        let track = item.asPlayableTrack(fallbackAuthor: authorName)
        let isCurrent = player.current?.uniqueId == track.uniqueId
        let durSecs = (item.resolvedDurationMs ?? 0) / 1000

        return HStack(spacing: 12) {
            ZStack {
                DesktopArtworkView(url: item.resolvedCoverURL, side: 46, cornerRadius: 7)
                    .frame(width: 46, height: 46)

                if item.isGenerating {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.black.opacity(0.48))
                        .frame(width: 46, height: 46)
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.resolvedTitle)
                        .font(.system(size: 13.5, weight: isCurrent ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? MusicTint.accent : .primary)
                        .lineLimit(1)

                    statusBadge(for: item)
                }

                Text(
                    (item.isGenerating ? (item.rollingTexts.first ?? item.statusDesc) : item.resolvedPrompt)
                        ?? item.statusDesc
                        ?? tr("汽水 AI 原创音乐")
                )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if durSecs > 0 {
                Text(String(format: "%d:%02d", durSecs / 60, durSecs % 60))
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if item.isPlayableReady {
                Button {
                    playCreation(item)
                } label: {
                    Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(.circle)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(tr("播放此 AI 作品"))
            }

            Menu {
                if item.isPlayableReady {
                    Button(tr("立即播放"), systemImage: "play.fill") {
                        playCreation(item)
                    }
                }
                Button(tr("查看歌词与创作配方…"), systemImage: "doc.text") {
                    inspectingLyricItem = item
                }
                if !item.isGenerating {
                    Button(tr("重命名作品…"), systemImage: "pencil") {
                        renameInput = item.resolvedTitle
                        renameTarget = item
                    }
                }
                if item.status == 3 {
                    Button(tr("重试生成"), systemImage: "arrow.clockwise") {
                        Task {
                            await retryCreation(item)
                        }
                    }
                }
                if item.status == 2 {
                    Button(tr("发布到汽水个人主页"), systemImage: "paperplane") {
                        Task {
                            await catalog.publishAICreation(creationID: item.creationID, authorName: authorName)
                        }
                    }
                }
                if !item.isGenerating {
                    Divider()
                    Button(tr("删除作品"), systemImage: "trash", role: .destructive) {
                        Task {
                            await catalog.deleteAICreation(creationID: item.creationID)
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 26, height: 26)
                    .contentShape(.circle)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            isCurrent ? MusicTint.accent.opacity(0.08) : Color.primary.opacity(0.03),
            in: .rect(cornerRadius: 9, style: .continuous)
        )
        .contentShape(.rect)
        .onTapGesture(count: 2) {
            if item.isPlayableReady {
                playCreation(item)
            }
        }
    }

    @ViewBuilder
    private func statusBadge(for item: QipaoAICreationItem) -> some View {
        let labelAndTone: (String, Color)? = {
            if item.isGenerating {
                return (tr("编曲生成中"), .orange)
            }
            switch item.status {
            case 3:
                return (tr("生成失败"), .red)
            case 4:
                return (tr("审核发布中"), .secondary)
            case 5:
                return (tr("已发布"), .secondary)
            default:
                return nil
            }
        }()

        if let (label, tone) = labelAndTone {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(tone)
                .padding(.horizontal, 5.5)
                .padding(.vertical, 1.5)
                .overlay {
                    Capsule().strokeBorder(tone.opacity(0.32), lineWidth: 0.6)
                }
        }
    }

    private func playCreation(_ item: QipaoAICreationItem) {
        catalog.aiCreationService.registerStreams(for: catalog.aiCreations, authorName: authorName)
        let target = item.asPlayableTrack(fallbackAuthor: authorName)
        let queueList = playableCreations.isEmpty ? [target] : playableCreations
        library.upsertQipaoTracks(queueList)
        player.play(target, in: queueList)
    }

    private func runLyricEnrich() async {
        isEnrichingLyrics = true
        statusBanner = tr("正在通过汽水 AI 写词…")
        defer {
            isEnrichingLyrics = false
            statusBanner = nil
        }
        let seedPrompt = promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? songTitle
            : promptText
        do {
            let enriched = try await catalog.aiCreationService.enrichLyrics(
                prompt: seedPrompt,
                existingLyric: lyricText,
                optimizeExisting: !lyricText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            lyricText = enriched
            catalog.showToast("AI 歌词已生成")
        } catch {
            catalog.showToast("AI 写词暂时繁忙，请稍后重试")
        }
    }

    private func triggerSongGeneration() async {
        isGeneratingSong = true
        statusBanner = tr("正在提交汽水云端合成…")
        defer {
            isGeneratingSong = false
            statusBanner = nil
        }
        let effectivePrompt: String = {
            let base = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !base.isEmpty { return base }
            return songTitle.isEmpty ? "流行抒情" : songTitle
        }()
        do {
            let created = try await catalog.aiCreationService.generateSong(
                prompt: effectivePrompt,
                lyric: mode == .customLyrics ? lyricText : "",
                title: songTitle,
                selectedTags: selectedTags,
                tagCatalog: catalog.aiCreationConfig.tags,
                action: .create,
                authorName: authorName
            )
            catalog.prependOrUpdateAICreation(created)
            catalog.showToast("已开始云端生成 AI 歌曲，预计 30–60 秒完成")
            await catalog.refreshAICreations(authorName: authorName)
        } catch {
            catalog.showToast("提交生成失败：\(error.localizedDescription)")
        }
    }

    private func retryCreation(_ item: QipaoAICreationItem) async {
        isGeneratingSong = true
        statusBanner = tr("正在提交汽水云端合成…")
        defer {
            isGeneratingSong = false
            statusBanner = nil
        }
        do {
            let created = try await catalog.aiCreationService.generateSong(
                prompt: item.resolvedPrompt ?? "流行抒情",
                title: item.displayTitle ?? "",
                action: .retry,
                sourceCreationID: item.creationID,
                authorName: authorName
            )
            catalog.prependOrUpdateAICreation(created)
            catalog.showToast("已开始云端生成 AI 歌曲，预计 30–60 秒完成")
        } catch {
            catalog.showToast("提交生成失败：\(error.localizedDescription)")
        }
    }
}

private struct DesktopAICreationLyricDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var catalog: QipaoCatalogController

    let item: QipaoAICreationItem
    let onLoadIntoComposer: (_ prompt: String?, _ lyric: String?, _ title: String?) -> Void

    @State private var spec: QipaoAICreationSpecDetail?
    @State private var isLoading = false

    var body: some View {
        let resolvedPrompt = spec?.prompt ?? item.resolvedPrompt
        let resolvedLyric = spec?.lyric ?? item.resolvedLyricText

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(item.resolvedTitle)
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                if isLoading {
                    ProgressView().controlSize(.small)
                }
            }

            if let resolvedPrompt, !resolvedPrompt.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("创作灵感与风格"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(resolvedPrompt)
                        .font(.system(size: 12.5))
                        .textSelection(.enabled)
                }
            }

            Divider()

            ScrollView {
                Text(resolvedLyric ?? tr("暂无歌词内容"))
                    .font(.system(size: 13))
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 280)

            HStack {
                Button(tr("带入左侧编辑器复用")) {
                    onLoadIntoComposer(resolvedPrompt, resolvedLyric, spec?.title ?? item.resolvedTitle)
                }
                .buttonStyle(.bordered)

                Spacer()

                Button(tr("关闭")) {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440, height: 420)
        .task {
            isLoading = true
            defer { isLoading = false }
            spec = try? await catalog.aiCreationService.getCreationSpec(creationID: item.creationID)
        }
    }
}

private struct FlowTagWrap<Item: Identifiable, ItemView: View>: View {
    let items: [Item]
    var spacing: CGFloat = 6
    @ViewBuilder let content: (Item) -> ItemView

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: spacing) {
                ForEach(items) { item in
                    content(item)
                }
            }
        }
    }
}

// MARK: - #3 Hashtag Topic Community & Radio (`#话题广场`)

struct DesktopHashtagDetailPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    let hashtagID: String?
    let title: String

    @State private var resolvedInfo: QipaoHashtagInfo?
    @State private var posts: [QipaoHashtagPost] = []
    @State private var fallbackTracks: [QipaoTrack] = []
    @State private var nextCursor = "0"
    @State private var hasMore = false
    @State private var isLoading = true
    @State private var isLoadingMore = false

    private var allPlayableTracks: [QipaoTrack] {
        var seen = Set<String>()
        var out: [QipaoTrack] = []
        for p in posts {
            if let t = p.track, !t.id.isEmpty, seen.insert(t.id).inserted {
                out.append(t)
            }
        }
        for t in fallbackTracks where !t.id.isEmpty && seen.insert(t.id).inserted {
            out.append(t)
        }
        return out
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let cleanTitle = (resolvedInfo?.text.isEmpty == false ? resolvedInfo!.text : title)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
        let tracks = allPlayableTracks

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("音乐话题"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("#\(cleanTitle)")
                            .font(.system(size: 30, weight: .bold))

                        if let views = resolvedInfo?.viewCount, views > 0 {
                            Text(tr("\(Self.compactCount(views)) 次浏览"))
                                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        if let acts = resolvedInfo?.actCount, acts > 0 {
                            Text(tr("\(Self.compactCount(acts)) 人参与"))
                                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if !tracks.isEmpty {
                            Button {
                                let first = tracks[0]
                                if first.isVideoMedia {
                                    player.prefersVideoDisplay = true
                                }
                                player.play(first, in: tracks)
                            } label: {
                                Label(tr("播放话题电台"), systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MusicTint.accent)
                        }
                    }

                    if let desc = resolvedInfo?.description ?? resolvedInfo?.prompt,
                       !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(desc)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
                .padding(.top, 22)

                Divider()

                if isLoading && posts.isEmpty && fallbackTracks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 52)
                } else if !posts.isEmpty {
                    LazyVStack(spacing: 10) {
                        ForEach(posts) { post in
                            hashtagPostCard(post, in: tracks)
                        }
                    }

                    if hasMore && !nextCursor.isEmpty {
                        HStack {
                            Spacer()
                            Button {
                                Task { await loadMorePosts() }
                            } label: {
                                Text(tr(isLoadingMore ? "正在加载…" : "加载更多动态"))
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .disabled(isLoadingMore)
                            Spacer()
                        }
                        .padding(.top, 8)
                    }
                } else if !tracks.isEmpty {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                            DesktopTrackRow(
                                track: track,
                                index: idx,
                                tracks: tracks,
                                showsArtwork: true
                            )
                        }
                    }
                } else {
                    ContentUnavailableView(
                        tr("暂无相关话题内容"),
                        systemImage: "number"
                    )
                    .padding(.vertical, 48)
                }
            }
            .padding(.horizontal, 42)
            .padding(.bottom, 34)
        }
        .navigationTitle(Text("#\(cleanTitle)"))
        .task(id: "\(hashtagID ?? "")|\(title)") {
            await loadInitialTopic()
        }
    }

    @ViewBuilder
    private func hashtagPostCard(_ post: QipaoHashtagPost, in allTracks: [QipaoTrack]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let comment = post.comment {
                HStack(spacing: 8) {
                    if let avatarURL = comment.authorAvatarURL {
                        DesktopArtworkView(url: avatarURL, side: 24, cornerRadius: 12)
                            .frame(width: 24, height: 24)
                            .clipShape(.circle)
                    }
                    Text(comment.authorName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    if comment.countDigged > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "heart")
                                .font(.system(size: 10.5))
                            Text("\(comment.countDigged)")
                                .font(.system(size: 11).monospacedDigit())
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }

            if let bodyText = post.content?.trimmingCharacters(in: .whitespacesAndNewlines), !bodyText.isEmpty {
                Text(bodyText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary.opacity(0.90))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let track = post.track {
                DesktopTrackRow(
                    track: track,
                    index: allTracks.firstIndex(where: { $0.id == track.id }) ?? 0,
                    tracks: allTracks,
                    showsArtwork: true
                )
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.03), in: .rect(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        }
    }

    private func loadInitialTopic() async {
        isLoading = true
        defer { isLoading = false }

        var effectiveID = hashtagID
        if effectiveID == nil || effectiveID?.isEmpty == true {
            let clean = title.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
            if catalog.recommendedHashtags.isEmpty,
               let recs = try? await catalog.feedService.fetchRecommendedHashtags() {
                effectiveID = recs.first(where: {
                    $0.text.localizedCaseInsensitiveContains(clean) || clean.localizedCaseInsensitiveContains($0.text)
                })?.id
            } else {
                effectiveID = catalog.recommendedHashtags.first(where: {
                    $0.text.localizedCaseInsensitiveContains(clean) || clean.localizedCaseInsensitiveContains($0.text)
                })?.id
            }
        }

        if let hid = effectiveID, !hid.isEmpty,
           let detail = try? await catalog.feedService.fetchHashtagDetail(hashtagID: hid, cursor: "0", count: 24),
           !detail.posts.isEmpty {
            resolvedInfo = detail.hashtagInfo
            posts = detail.posts
            nextCursor = detail.nextCursor
            hasMore = detail.hasMore && !detail.nextCursor.isEmpty
            library.upsertQipaoTracks(detail.tracks)
            return
        }

        // Fallback for arbitrary Douyin/Qishui `#hashtags`: query combined video + track hashtag search
        let cleanQuery = QipaoSearchService.cleanHashtagToken(title)
        let videoPool = catalog.listenDouyinTracks + catalog.videoFeedTracks
        if let bundle = try? await catalog.searchService.searchHashtags(
            query: cleanQuery,
            recommended: catalog.recommendedHashtags,
            extraVideoPool: videoPool
        ), !bundle.tracks.isEmpty {
            fallbackTracks = bundle.tracks
            library.upsertQipaoTracks(bundle.tracks)
        } else if let searched = try? await catalog.searchService.search(query: cleanQuery, type: .track) {
            fallbackTracks = searched.tracks
            library.upsertQipaoTracks(searched.tracks)
        }
    }

    private func loadMorePosts() async {
        guard let hid = resolvedInfo?.id ?? hashtagID,
              !hid.isEmpty,
              hasMore,
              !nextCursor.isEmpty,
              !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        guard let detail = try? await catalog.feedService.fetchHashtagDetail(
            hashtagID: hid,
            cursor: nextCursor,
            count: 24
        ) else { return }
        let existingIDs = Set(posts.map(\.id))
        let fresh = detail.posts.filter { !existingIDs.contains($0.id) }
        posts.append(contentsOf: fresh)
        nextCursor = detail.nextCursor
        hasMore = detail.hasMore && !detail.nextCursor.isEmpty
        library.upsertQipaoTracks(detail.tracks)
    }

    private static func compactCount(_ value: Int) -> String {
        if value >= 100_000_000 { return String(format: "%.1f亿", Double(value) / 100_000_000.0) }
        if value >= 10_000 { return String(format: "%.1fw", Double(value) / 10_000.0) }
        return "\(value)"
    }
}

// MARK: - #3 Upgraded `我喜欢的音乐` with `全部 · 单曲 · 视频收藏` (`DesktopLikedMediaPane`)

struct DesktopLikedMediaPane: View {
    private enum MediaFilter: String, CaseIterable, Identifiable {
        case all
        case songs
        case videos

        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: tr("全部")
            case .songs: tr("单曲")
            case .videos: tr("视频收藏")
            }
        }
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var filter: MediaFilter = .all
    @State private var searchQuery = ""

    private var allFavorites: [any Playable] {
        DesktopPanes.favorites(model)
    }

    private var songFavorites: [any Playable] {
        allFavorites.filter { !$0.isVideoMedia }
    }

    private var savedVideos: [QipaoTrack] {
        catalog.savedVideoTracks(library: library)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let activeTracks: [any Playable] = (filter == .songs) ? songFavorites : allFavorites
        let trimmedQ = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredList: [any Playable] = trimmedQ.isEmpty ? activeTracks : activeTracks.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(trimmedQ)
                || $0.displayPerformer.localizedCaseInsensitiveContains(trimmedQ)
        }
        let filteredVideos: [QipaoTrack] = trimmedQ.isEmpty ? savedVideos : savedVideos.filter {
            $0.name.localizedCaseInsensitiveContains(trimmedQ)
                || $0.artistDisplayName.localizedCaseInsensitiveContains(trimmedQ)
        }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(tr("我喜欢的音乐"))
                            .font(.system(size: 32, weight: .bold))

                        Spacer()

                        if filter == .videos {
                            if !filteredVideos.isEmpty {
                                Button {
                                    let first = filteredVideos[0]
                                    player.prefersVideoDisplay = true
                                    player.play(first, in: filteredVideos)
                                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                } label: {
                                    Label(tr("连播收藏视频"), systemImage: "play.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MusicTint.accent)
                            }
                        } else if !filteredList.isEmpty {
                            Button {
                                if let first = filteredList.first {
                                    player.setShuffled(true)
                                    player.play(first, in: filteredList)
                                }
                            } label: {
                                Label(tr("随机播放"), systemImage: "shuffle")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                if let first = filteredList.first {
                                    player.play(first, in: filteredList)
                                }
                            } label: {
                                Label(tr("播放全部"), systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MusicTint.accent)
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach(MediaFilter.allCases) { item in
                            let selected = (filter == item)
                            let countLabel: String = {
                                switch item {
                                case .all: return "\(allFavorites.count)"
                                case .songs: return "\(songFavorites.count)"
                                case .videos: return "\(savedVideos.count)"
                                }
                            }()
                            Button {
                                filter = item
                            } label: {
                                HStack(spacing: 5) {
                                    Text(item.label)
                                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                    Text(countLabel)
                                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                                        .opacity(0.72)
                                }
                                .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.82))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(
                                    selected ? MusicTint.accent : Color.primary.opacity(0.055),
                                    in: .capsule
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        if allFavorites.count >= 6 || savedVideos.count >= 4 {
                            TextField(tr("搜索收藏…"), text: $searchQuery)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 190)
                        }
                    }
                }

                if filter == .videos {
                    if filteredVideos.isEmpty {
                        ContentUnavailableView(
                            tr("暂无收藏的音乐视频"),
                            systemImage: "play.rectangle.on.rectangle",
                            description: Text(tr("在发现页或正在播放视频时点击红心，即可将 MV 与长视频同步收藏至此。"))
                        )
                        .padding(.vertical, 52)
                    } else {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 225, maximum: 310), spacing: 20)],
                            alignment: .leading,
                            spacing: 18
                        ) {
                            ForEach(filteredVideos) { video in
                                DesktopVideoCard(track: video) {
                                    player.prefersVideoDisplay = true
                                    player.play(video, in: filteredVideos)
                                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                        }
                    }
                } else {
                    if filteredList.isEmpty {
                        if trimmedQ.isEmpty {
                            ContentUnavailableView(
                                tr("暂无喜欢的音乐"),
                                systemImage: "heart"
                            )
                            .padding(.vertical, 52)
                        } else {
                            ContentUnavailableView.search(text: searchQuery)
                                .padding(.vertical, 44)
                        }
                    } else {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(filteredList.enumerated()), id: \.element.uniqueId) { idx, track in
                                DesktopTrackRow(
                                    track: track,
                                    index: idx,
                                    tracks: filteredList,
                                    showsArtwork: true
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle(Text(tr("我喜欢的音乐")))
    }
}

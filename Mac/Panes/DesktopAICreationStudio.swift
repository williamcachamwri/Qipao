import AppKit
import Combine
import QipaoCore
import Support
import SwiftUI
import QipaoDesignSystem

// MARK: - 云端 AI 歌曲创作工坊弹窗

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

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
    @State private var refreshSpinCount = 0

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
            Divider().opacity(0.55)

            HStack(spacing: 0) {
                composerColumn
                    .frame(width: 404)

                Divider().opacity(0.55)

                creationsLibraryColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 856, height: 604)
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
                    .font(.system(size: 17, weight: .bold))

                Text(tr("云端人声编曲与写词 · 与汽水音乐 App 实时双向同步"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let statusBanner, !statusBanner.isEmpty {
                HStack(spacing: 6) {
                    AIWaveformShimmerBars(isActive: true, reduceMotion: reduceMotion)
                    Text(statusBanner)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .surfaceLiquidGlass(in: Capsule(), shadowRadius: 3, shadowY: 1)
            }

            SurfaceGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        refreshSpinCount += 1
                        Task { await catalog.refreshAICreations(authorName: authorName) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .symbolEffect(.rotate, options: .speed(1.3), value: refreshSpinCount)
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 30))
                    .disabled(catalog.isLoadingAICreations)
                    .help(tr("同步云端 AI 作品"))

                    Button {
                        dismiss()
                    } label: {
                        Text(tr("完成"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 5.5, minHeight: 30))
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    TextField(tr("留空则由汽水 AI 自动拟题"), text: $songTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .surfaceLiquidGlass(
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous),
                            shadowRadius: 3,
                            shadowY: 1
                        )
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("创作灵感与曲风描述"))
                            .font(.system(size: 12, weight: .semibold))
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
                        .surfaceLiquidGlass(
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous),
                            shadowRadius: 3,
                            shadowY: 1
                        )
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        SurfaceGlassContainer(spacing: 6) {
                            FlowTagWrap(items: group.tagItems, spacing: 6) { tag in
                                let chosen = selectedTags[group.id] == tag.id
                                Button {
                                    withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.06)) {
                                        if chosen {
                                            selectedTags.removeValue(forKey: group.id)
                                        } else {
                                            selectedTags[group.id] = tag.id
                                        }
                                    }
                                } label: {
                                    Text(tag.localizedText)
                                        .font(.system(size: 11.5, weight: chosen ? .semibold : .medium))
                                }
                                .buttonStyle(
                                    SurfaceGlassChipButtonStyle(
                                        isSelected: chosen,
                                        tint: MusicTint.accent,
                                        horizontalPadding: 11,
                                        verticalPadding: 4.5
                                    )
                                )
                            }
                        }
                    }
                }

                if mode == .customLyrics {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(tr("歌词内容"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Button {
                                Task { await runLyricEnrich() }
                            } label: {
                                HStack(spacing: 4.5) {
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
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 11, verticalPadding: 4.5, minHeight: 26))
                            .disabled(isEnrichingLyrics || (promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && lyricText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                        }

                        TextEditor(text: $lyricText)
                            .font(.system(size: 12.5))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(minHeight: 116, maxHeight: 150)
                            .surfaceLiquidGlass(
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous),
                                shadowRadius: 3,
                                shadowY: 1
                            )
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

                // 主胶囊开始创作按钮
                Button {
                    Task { await triggerSongGeneration() }
                } label: {
                    HStack(spacing: 7) {
                        if isGeneratingSong {
                            AIWaveformShimmerBars(isActive: true, reduceMotion: reduceMotion, barColor: .white)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text(tr(isGeneratingSong ? "正在提交云端编曲…" : "开始创作歌曲"))
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 240, height: 42, usesAccentFill: true))
                .disabled(isGeneratingSong || (promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && lyricText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
            .padding(20)
        }
    }

    private var creationsLibraryColumn: some View {
        let readyPlayables = playableCreations
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(tr("我的 AI 作品"))
                    .font(.system(size: 14.5, weight: .bold))

                Text("\(catalog.aiCreations.count)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                if !readyPlayables.isEmpty {
                    Button {
                        if let first = readyPlayables.first {
                            library.upsertQipaoTracks(readyPlayables)
                            model.player.play(first, in: readyPlayables)
                        }
                    } label: {
                        Label(tr("全部播放"), systemImage: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 108, height: 30))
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
                    LazyVStack(spacing: 6) {
                        ForEach(catalog.aiCreations) { item in
                            AICreationLibraryRow(
                                item: item,
                                authorName: authorName,
                                player: model.player,
                                reduceMotion: reduceMotion,
                                onPlay: { playCreation(item) },
                                onInspectLyric: { inspectingLyricItem = item },
                                onRename: {
                                    renameInput = item.resolvedTitle
                                    renameTarget = item
                                },
                                onRetry: { Task { await retryCreation(item) } },
                                onPublish: {
                                    Task {
                                        await catalog.publishAICreation(creationID: item.creationID, authorName: authorName)
                                    }
                                },
                                onDelete: {
                                    Task {
                                        await catalog.deleteAICreation(creationID: item.creationID)
                                    }
                                }
                            )
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private func playCreation(_ item: QipaoAICreationItem) {
        catalog.aiCreationService.registerStreams(for: catalog.aiCreations, authorName: authorName)
        let target = item.asPlayableTrack(fallbackAuthor: authorName)
        let queueList = playableCreations.isEmpty ? [target] : playableCreations
        library.upsertQipaoTracks(queueList)
        model.player.play(target, in: queueList)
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

private struct AICreationLibraryRow: View {
    let item: QipaoAICreationItem
    let authorName: String
    let player: Player
    let reduceMotion: Bool
    let onPlay: () -> Void
    let onInspectLyric: () -> Void
    let onRename: () -> Void
    let onRetry: () -> Void
    let onPublish: () -> Void
    let onDelete: () -> Void

    @State private var isCurrent = false
    @State private var isPlaying = false

    private var trackUniqueID: String {
        item.asPlayableTrack(fallbackAuthor: authorName).uniqueId
    }

    private var subtitleText: String {
        if item.isGenerating {
            if let rolling = item.rollingTexts.first, !rolling.isEmpty {
                return tr(rolling)
            }
            if let desc = item.statusDesc, !desc.isEmpty {
                return tr(desc)
            }
        }
        if let prompt = item.resolvedPrompt, !prompt.isEmpty {
            return tr(prompt)
        }
        if let desc = item.statusDesc, !desc.isEmpty {
            return tr(desc)
        }
        return tr("汽水 AI 原创音乐")
    }

    var body: some View {
        let durSecs = (item.resolvedDurationMs ?? 0) / 1000
        let targetID = trackUniqueID

        HStack(spacing: 12) {
            ZStack {
                DesktopArtworkView(url: item.resolvedCoverURL, side: 46, cornerRadius: 8)
                    .frame(width: 46, height: 46)

                if item.isGenerating {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.black.opacity(0.52))
                        .frame(width: 46, height: 46)
                    AIWaveformShimmerBars(isActive: true, reduceMotion: reduceMotion, barColor: .white)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.resolvedTitle)
                        .font(.system(size: 13.5, weight: isCurrent ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? MusicTint.accent : .primary)
                        .lineLimit(1)

                    statusBadge
                }

                Text(subtitleText)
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

            SurfaceGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if item.isPlayableReady {
                        Button(action: onPlay) {
                            Image(systemName: isCurrent && isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 11.5, weight: .bold))
                                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp.byLayer))
                        }
                        .buttonStyle(SurfaceGlassCircleButtonStyle(size: 30, prominent: isCurrent && isPlaying))
                        .help(tr("播放此 AI 作品"))
                    }

                    Menu {
                        if item.isPlayableReady {
                            Button(tr("立即播放"), systemImage: "play.fill", action: onPlay)
                        }
                        Button(tr("查看歌词与创作配方…"), systemImage: "doc.text", action: onInspectLyric)
                        if !item.isGenerating {
                            Button(tr("重命名作品…"), systemImage: "pencil", action: onRename)
                        }
                        if item.status == 3 {
                            Button(tr("重试生成"), systemImage: "arrow.clockwise", action: onRetry)
                        }
                        if item.status == 2 {
                            Button(tr("发布到汽水个人主页"), systemImage: "paperplane", action: onPublish)
                        }
                        if !item.isGenerating {
                            Divider()
                            Button(tr("删除作品"), systemImage: "trash", role: .destructive, action: onDelete)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12.5, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .contentShape(.rect)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 28, height: 28)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            isCurrent ? MusicTint.accent.opacity(0.10) : Color.primary.opacity(0.03),
            in: .rect(cornerRadius: 11, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isCurrent ? MusicTint.accent.opacity(0.28) : Color.primary.opacity(0.06),
                    lineWidth: 0.6
                )
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) {
            if item.isPlayableReady {
                onPlay()
            }
        }
        .onAppear {
            isCurrent = (player.current?.uniqueId == targetID)
            isPlaying = player.isPlaying
        }
        .onReceive(player.$current) { nextCurrent in
            let match = (nextCurrent?.uniqueId == targetID)
            if isCurrent != match {
                isCurrent = match
            }
        }
        .onReceive(player.$isPlaying.removeDuplicates()) { nextPlaying in
            if isPlaying != nextPlaying {
                isPlaying = nextPlaying
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        let label: String? = {
            if item.isGenerating {
                return tr("编曲生成中")
            }
            switch item.status {
            case 3:
                return tr("生成失败")
            case 4:
                return tr("审核发布中")
            case 5:
                return tr("已发布")
            default:
                return nil
            }
        }()

        if let label {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 5.5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 4, style: .continuous))
        }
    }
}

struct AIWaveformShimmerBars: View {
    let isActive: Bool
    let reduceMotion: Bool
    var barColor: Color = MusicTint.accent

    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let shouldAnimate = isActive && appearsActive && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !shouldAnimate)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { idx in
                    let phase = t * 5.2 + Double(idx) * 1.1
                    let frac: CGFloat = shouldAnimate
                        ? CGFloat(0.32 + 0.68 * abs(sin(phase)))
                        : 0.55
                    Capsule()
                        .fill(barColor)
                        .frame(width: 2.2, height: max(3, 12 * frac))
                }
            }
            .frame(height: 12)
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
                    .font(.system(size: 16.5, weight: .bold))
                Spacer()
                if isLoading {
                    ProgressView().controlSize(.small)
                }
            }

            if let resolvedPrompt, !resolvedPrompt.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("创作灵感与风格"))
                        .font(.system(size: 11.5, weight: .semibold))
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

            SurfaceGlassContainer(spacing: 10) {
                HStack {
                    Button {
                        onLoadIntoComposer(resolvedPrompt, resolvedLyric, spec?.title ?? item.resolvedTitle)
                    } label: {
                        Label(tr("带入左侧编辑器复用"), systemImage: "arrow.uturn.backward")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 13, verticalPadding: 6, minHeight: 31))

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        Text(tr("关闭"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .buttonStyle(
                        SurfaceGlassPillButtonStyle(
                            prominent: true,
                            tint: MusicTint.accent,
                            horizontalPadding: 16,
                            verticalPadding: 6,
                            minHeight: 31
                        )
                    )
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 450, height: 430)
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
            .padding(.vertical, 2)
        }
    }
}

// MARK: - 话题广场与话题电台详情页

struct DesktopHashtagDetailPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    let hashtagID: String?
    let title: String

    @State private var resolvedInfo: QipaoHashtagInfo?
    @State private var posts: [QipaoHashtagPost] = []
    @State private var fallbackTracks: [QipaoTrack] = []
    @State private var cachedPlayableTracks: [QipaoTrack] = []
    @State private var cachedTrackIndices: [String: Int] = [:]
    @State private var nextCursor = "0"
    @State private var hasMore = false
    @State private var isLoading = true
    @State private var isLoadingMore = false

    private func rebuildPlayableTracksCache() {
        var seen = Set<String>()
        var out: [QipaoTrack] = []
        var indices: [String: Int] = [:]
        for p in posts {
            if let t = p.track, !t.id.isEmpty, seen.insert(t.id).inserted {
                indices[t.id] = out.count
                out.append(t)
            }
        }
        for t in fallbackTracks where !t.id.isEmpty && seen.insert(t.id).inserted {
            indices[t.id] = out.count
            out.append(t)
        }
        cachedPlayableTracks = out
        cachedTrackIndices = indices
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let cleanTitle: String = {
            let candidate: String
            if let text = resolvedInfo?.text, !text.isEmpty {
                candidate = text
            } else {
                candidate = title
            }
            return candidate.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespacesAndNewlines))
        }()
        let tracks = cachedPlayableTracks

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("音乐话题"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)

                    HStack(alignment: .center, spacing: 14) {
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
                                    model.player.prefersVideoDisplay = true
                                }
                                model.player.play(first, in: tracks)
                            } label: {
                                Label(tr("播放话题电台"), systemImage: "play.fill")
                            }
                            .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 136, height: 38))
                        }
                    }

                    let topicDesc: String? = {
                        if let d = resolvedInfo?.description, !d.isEmpty { return d }
                        return resolvedInfo?.prompt
                    }()
                    if let desc = topicDesc,
                       !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(desc)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
                .padding(.top, 22)

                Divider().opacity(0.55)

                if isLoading && posts.isEmpty && fallbackTracks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 52)
                } else if !posts.isEmpty {
                    LazyVStack(spacing: 12) {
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
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 18, verticalPadding: 7, minHeight: 33))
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
                        HStack(spacing: 3.5) {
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
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let track = post.track {
                DesktopTrackRow(
                    track: track,
                    index: cachedTrackIndices[track.id] ?? 0,
                    tracks: allTracks,
                    showsArtwork: true
                )
            }
        }
        .padding(14)
        .surfaceLiquidGlass(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            shadowRadius: 6,
            shadowY: 3
        )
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
            fallbackTracks = []
            rebuildPlayableTracksCache()
            nextCursor = detail.nextCursor
            hasMore = detail.hasMore && !detail.nextCursor.isEmpty
            library.upsertQipaoTracks(detail.tracks)
            return
        }

        let cleanQuery = QipaoSearchService.cleanHashtagToken(title)
        let videoPool = catalog.listenDouyinTracks + catalog.videoFeedTracks
        if let bundle = try? await catalog.searchService.searchHashtags(
            query: cleanQuery,
            recommended: catalog.recommendedHashtags,
            extraVideoPool: videoPool
        ), !bundle.tracks.isEmpty {
            posts = []
            fallbackTracks = bundle.tracks
            rebuildPlayableTracksCache()
            library.upsertQipaoTracks(bundle.tracks)
        } else if let searched = try? await catalog.searchService.search(query: cleanQuery, type: .track) {
            posts = []
            fallbackTracks = searched.tracks
            rebuildPlayableTracksCache()
            library.upsertQipaoTracks(searched.tracks)
        }
    }

    private func loadMorePosts() async {
        let resolvedID = resolvedInfo?.id ?? hashtagID
        guard let hid = resolvedID,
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
        rebuildPlayableTracksCache()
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

// MARK: - 我喜欢的音乐面板（缓存曲目与视频筛选结果）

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var filter: MediaFilter = .all
    @State private var searchQuery = ""
    @State private var cachedAllFavorites: [any Playable] = []
    @State private var cachedSongFavorites: [any Playable] = []
    @State private var cachedSavedVideos: [QipaoTrack] = []
    @State private var cachedFilteredTracks: [any Playable] = []
    @State private var cachedIndexedTracks: [IndexedPlayableItem] = []
    @State private var cachedFilteredVideos: [QipaoTrack] = []

    private var sourceFingerprint: String {
        "\(library.favoritesVersion)|\(catalog.likedTracksVersion)|\(catalog.listenDouyinTracks.count)|\(catalog.videoFeedTracks.count)"
    }

    private func rebuildSourceMedia() {
        let all = DesktopPanes.favorites(model)
        let songs = all.filter { !$0.isVideoMedia }
        let videos = catalog.savedVideoTracks(library: library)
        cachedAllFavorites = all
        cachedSongFavorites = songs
        cachedSavedVideos = videos
        applySearchAndFilter(all: all, songs: songs, videos: videos)
    }

    private func applySearchAndFilter(
        all: [any Playable]? = nil,
        songs: [any Playable]? = nil,
        videos: [QipaoTrack]? = nil
    ) {
        let allPool = all ?? cachedAllFavorites
        let songPool = songs ?? cachedSongFavorites
        let videoPool = videos ?? cachedSavedVideos
        let activeTracks: [any Playable] = (filter == .songs) ? songPool : allPool
        let trimmedQ = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedQ.isEmpty {
            cachedFilteredTracks = activeTracks
            cachedFilteredVideos = videoPool
        } else {
            cachedFilteredTracks = activeTracks.filter {
                $0.displayTitle.localizedCaseInsensitiveContains(trimmedQ)
                    || $0.displayPerformer.localizedCaseInsensitiveContains(trimmedQ)
            }
            cachedFilteredVideos = videoPool.filter {
                $0.name.localizedCaseInsensitiveContains(trimmedQ)
                    || $0.artistDisplayName.localizedCaseInsensitiveContains(trimmedQ)
            }
        }
        cachedIndexedTracks = cachedFilteredTracks.enumerated().map {
            IndexedPlayableItem(offset: $0.offset, track: $0.element)
        }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let trimmedQ = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredList = cachedFilteredTracks
        let filteredVideos = cachedFilteredVideos

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                // 顶部歌单内胶囊搜索栏
                if cachedAllFavorites.count >= 4 || cachedSavedVideos.count >= 3 || !trimmedQ.isEmpty {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)

                        TextField(tr("在喜欢的音乐中搜索"), text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5))

                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(SurfaceGlassCircleButtonStyle(size: 20))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38)
                    .surfaceLiquidGlass(in: Capsule(), shadowRadius: 6, shadowY: 2)
                }

                // 标题与快捷播放操作行
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("我喜欢的音乐"))
                                .font(.system(size: 30, weight: .bold))
                                .kerning(-0.5)

                            Text(tr("\(cachedAllFavorites.count) 首红心收藏 · 实时双向同步"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        SurfaceGlassContainer(spacing: 10) {
                            HStack(spacing: 10) {
                                if filter == .videos {
                                    if !filteredVideos.isEmpty {
                                        Button {
                                            let first = filteredVideos[0]
                                            model.player.prefersVideoDisplay = true
                                            model.player.play(first, in: filteredVideos)
                                            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                                model.ui.isNowPlayingPresented = true
                                            }
                                        } label: {
                                            Label(tr("连播视频"), systemImage: "play.fill")
                                        }
                                        .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 124, height: 38))
                                    }
                                } else if !filteredList.isEmpty {
                                    Button {
                                        if let first = filteredList.first {
                                            model.player.setShuffled(true)
                                            model.player.play(first, in: filteredList)
                                        }
                                    } label: {
                                        Image(systemName: "shuffle")
                                            .font(.system(size: 13.5, weight: .semibold))
                                    }
                                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 38))
                                    .help(tr("随机播放"))

                                    Button {
                                        if let first = filteredList.first {
                                            model.player.play(first, in: filteredList)
                                        }
                                    } label: {
                                        Label(tr("播放"), systemImage: "play.fill")
                                    }
                                    .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 124, height: 38))
                                }
                            }
                        }
                    }

                    // 媒体类型胶囊筛选栏
                    SurfaceGlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(MediaFilter.allCases) { item in
                                let selected = (filter == item)
                                let countLabel: String = {
                                    switch item {
                                    case .all: return "\(cachedAllFavorites.count)"
                                    case .songs: return "\(cachedSongFavorites.count)"
                                    case .videos: return "\(cachedSavedVideos.count)"
                                    }
                                }()
                                Button {
                                    withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
                                        filter = item
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(item.label)
                                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                        Text(countLabel)
                                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                            .opacity(0.76)
                                    }
                                }
                                .buttonStyle(
                                    SurfaceGlassChipButtonStyle(
                                        isSelected: selected,
                                        tint: MusicTint.accent,
                                        horizontalPadding: 13,
                                        verticalPadding: 6
                                    )
                                )
                            }

                            Spacer()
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
                                    model.player.prefersVideoDisplay = true
                                    model.player.play(video, in: filteredVideos)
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
                            ForEach(cachedIndexedTracks, id: \.id) { entry in
                                DesktopTrackRow(
                                    track: entry.track,
                                    index: entry.offset,
                                    tracks: filteredList,
                                    showsArtwork: true
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("我喜欢的音乐")))
        .onAppear {
            rebuildSourceMedia()
        }
        .onChange(of: sourceFingerprint) { _, _ in
            rebuildSourceMedia()
        }
        .onChange(of: filter) { _, _ in
            applySearchAndFilter()
        }
        .task(id: searchQuery) {
            if !searchQuery.isEmpty && cachedAllFavorites.count > 250 {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
            }
            applySearchAndFilter()
        }
    }
}

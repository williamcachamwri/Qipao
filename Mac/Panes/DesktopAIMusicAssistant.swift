import AppKit
import Combine
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// 气泡音 AI 场景语义找歌助手弹窗视图。
struct DesktopAIMusicAssistantSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    @State private var promptText = ""
    @State private var isGenerating = false
    @State private var curatedTracks: [QipaoTrack] = []
    @State private var assistantHeadline = ""
    @State private var activePromptLabel = ""
    @State private var isSavingPlaylist = false
    @State private var didSavePlaylist = false
    @FocusState private var isInputFocused: Bool

    private static let presetPrompts: [String] = [
        "深夜独自写代码的安静 Lo-Fi 与独立电子",
        "雨夜微醺粤语经典慢歌",
        "高燃夜跑 160 BPM 节奏电音与说唱",
        "周末清晨阳光咖啡馆慵懒爵士与 R&B",
        "千禧年代华语青春怀旧金曲",
        "适合长途自驾的公路摇滚与欧美独立流行"
    ]

    private static let semanticKeywordMappings: [(keywords: [String], expansions: [String])] = [
        (["mưa", "rain", "rainy", "雨", "雨夜"], ["雨夜 治愈", "下雨天 慢歌"]),
        (["buồn", "sad", "emo", "khóc", "heartbreak", "伤感", "失恋", "难过"], ["深夜 伤感", "治愈 抒情"]),
        (["code", "coding", "học", "study", "focus", "work", "写代码", "学习", "专注", "看书"], ["Lo-Fi 纯音乐", "专注 轻音乐", "Chillhop"]),
        (["chạy", "gym", "workout", "run", "fitness", "bpm", "健身", "跑步", "夜跑", "运动"], ["健身 高燃 节奏", "跑步 电音 Phonk"]),
        (["ngủ", "sleep", "insomnia", "thư giãn", "助眠", "睡眠", "睡前"], ["睡前 助眠 轻柔", "环境纯音乐 钢琴"]),
        (["chill", "cafe", "coffee", "sáng", "morning", "咖啡", "清晨", "慵懒", "周末"], ["慵懒 咖啡馆 爵士", "Indie Pop R&B"]),
        (["lái xe", "drive", "driving", "road", "自驾", "开车", "兜风", "公路"], ["兜风 公路 摇滚", "Synthwave City Pop"]),
        (["粤语", "cantopop", "hong kong", "港乐", "港风"], ["粤语经典 港乐", "粤语慢歌"]),
        (["rap", "hiphop", "hip-hop", "trap", "说唱"], ["中文说唱 Melodic Rap", "Hip-Hop R&B"]),
        (["rock", "indie", "band", "摇滚", "独立", "乐队"], ["独立摇滚 乐队", "Post-Punk Shoegaze"]),
        (["usuk", "english", "pop", "欧美"], ["欧美流行 热单", "Indie Pop R&B"]),
        (["vpop", "việt", "nhạc trẻ", "nhạc việt"], ["Nhạc Việt Chill", "V-Pop Indie"]),
        (["千禧", "怀旧", "老歌", "2000", "90", "80", "retro"], ["千禧华语金曲", "经典怀旧老歌"])
    ]

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 0) {
            // 顶部标题与关闭按钮
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                        Text(tr("气泡音 AI 找歌助手"))
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.primary)
                    }

                    Text(tr("描述此刻的心情、场景、流派或年代，即时为你编排专属歌单"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 28))
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 16)

            // 胶囊提示词输入栏与主生成按钮
            HStack(spacing: 10) {
                Image(systemName: "waveform.and.magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isInputFocused ? MusicTint.accent : .secondary)
                    .padding(.leading, 4)

                TextField(
                    tr("例如：适合雨夜读书的柔和钢琴与独立民谣 / Chill late-night R&B…"),
                    text: $promptText
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($isInputFocused)
                .onSubmit {
                    submitPrompt(promptText)
                }

                if !promptText.isEmpty {
                    Button {
                        promptText = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 20))
                }

                Button {
                    submitPrompt(promptText)
                } label: {
                    HStack(spacing: 5) {
                        if isGenerating {
                            AIWaveformShimmerBars(isActive: true, reduceMotion: reduceMotion, barColor: .white)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        Text(tr(isGenerating ? "编排中…" : "生成歌单"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                }
                .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 108, height: 32, usesAccentFill: true))
                .disabled(isGenerating || promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .surfaceLiquidGlass(in: Capsule(), shadowRadius: 8, shadowY: 3)
            .overlay {
                if isInputFocused {
                    Capsule()
                        .strokeBorder(MusicTint.accent.opacity(0.50), lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 24)

            // 预设灵感词胶囊列表
            SurfaceGlassContainer(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presetPrompts, id: \.self) { preset in
                            let localizedPreset = tr(preset)
                            let isChosen = activePromptLabel == localizedPreset && !curatedTracks.isEmpty
                            Button {
                                promptText = localizedPreset
                                submitPrompt(promptText)
                            } label: {
                                Text(localizedPreset)
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .buttonStyle(
                                SurfaceGlassChipButtonStyle(
                                    isSelected: isChosen,
                                    tint: MusicTint.accent,
                                    horizontalPadding: 11.5,
                                    verticalPadding: 5.5
                                )
                            )
                            .disabled(isGenerating)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
            }

            Divider().opacity(0.5)

            // 歌单编排结果与加载声波区
            if isGenerating {
                generationShimmerStage
            } else if curatedTracks.isEmpty {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(MusicTint.accent.opacity(0.10))
                            .frame(width: 56, height: 56)
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(MusicTint.accent)
                    }
                    Text(tr("输入任意场景或点选上方灵感词，立即生成可播放的专属歌单"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(assistantHeadline)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text(tr("共 \(curatedTracks.count) 首精选单曲 · 点击任意歌曲立即连播"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        SurfaceGlassContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                Button {
                                    saveCuratedPlaylist()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: didSavePlaylist ? "checkmark" : "plus.rectangle.on.folder")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                        Text(tr(didSavePlaylist ? "已存至歌单" : (isSavingPlaylist ? "保存中…" : "存为云端歌单")))
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                }
                                .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 13, verticalPadding: 6, minHeight: 32))
                                .disabled(isSavingPlaylist || didSavePlaylist)

                                Button {
                                    if let first = curatedTracks.first {
                                        model.player.play(first, in: curatedTracks)
                                    }
                                } label: {
                                    Label(tr("播放全部"), systemImage: "play.fill")
                                }
                                .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 112, height: 32))
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)

                    Divider().opacity(0.45)

                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(curatedTracks.enumerated()), id: \.element.id) { idx, track in
                                AssistantCuratedTrackRow(
                                    index: idx + 1,
                                    track: track,
                                    player: model.player,
                                    reduceMotion: reduceMotion
                                ) {
                                    model.player.play(track, in: curatedTracks)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .frame(width: 644, height: 540)
        .onAppear {
            DispatchQueue.main.async {
                isInputFocused = true
            }
        }
    }

    private var generationShimmerStage: some View {
        let shouldAnimate = appearsActive && !reduceMotion
        return VStack(spacing: 18) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate)) { context in
                let t = shouldAnimate ? context.date.timeIntervalSinceReferenceDate : 0.5
                HStack(alignment: .center, spacing: 4) {
                    ForEach(0..<12, id: \.self) { idx in
                        let phase = t * 4.4 + Double(idx) * 0.45
                        let heightFrac = shouldAnimate ? CGFloat(0.25 + 0.75 * abs(sin(phase))) : 0.5
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [MusicTint.accent, MusicTint.accent.opacity(0.45)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 3.5, height: max(6, 30 * heightFrac))
                    }
                }
                .frame(height: 32)
            }

            Text(tr("正在理解听歌意图并从汽水曲库甄选单曲…"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submitPrompt(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else { return }
        isGenerating = true
        didSavePlaylist = false
        activePromptLabel = trimmed

        Task {
            let result = await curateTracks(for: trimmed)
            withAnimation(reduceMotion ? nil : .spring(duration: 0.30, bounce: 0.04)) {
                curatedTracks = result.tracks
                assistantHeadline = result.headline
                isGenerating = false
            }
            if !result.tracks.isEmpty {
                library.upsertQipaoTracks(result.tracks)
            }
        }
    }

    private func saveCuratedPlaylist() {
        guard !curatedTracks.isEmpty, !isSavingPlaylist else { return }
        isSavingPlaylist = true
        let shortPrompt = activePromptLabel.count > 16
            ? String(activePromptLabel.prefix(16))
            : activePromptLabel
        let title = "AI · \(shortPrompt)"
        let ids = curatedTracks.map(\.id)

        Task {
            if let created = try? await catalog.playlistService.createPlaylist(name: title, initialTrackIDs: ids) {
                if (created.countTracks ?? 0) == 0 {
                    try? await catalog.playlistService.appendTracks(playlistID: created.id, trackIDs: ids)
                }
                _ = try? await catalog.playlistService.getMyPlaylists(count: 60)
                catalog.syncAll(into: library)
                didSavePlaylist = true
                catalog.showToast("已保存为云端歌单「\(title)」")
            } else {
                catalog.showToast("保存歌单失败，请稍后重试")
            }
            isSavingPlaylist = false
        }
    }

    // MARK: - 多语言场景语义检索与歌单编排管线

    private func curateTracks(for prompt: String) async -> (tracks: [QipaoTrack], headline: String) {
        struct AIChatProbeResponse: Decodable {
            var reply: String?
            var message: String?
            var tracks: [QipaoTrack]?
            var mediaList: [QipaoTrack]?
            enum CodingKeys: String, CodingKey {
                case reply
                case message
                case tracks
                case mediaList = "media_list"
            }
        }

        var collected: [QipaoTrack] = []
        var seen = Set<String>()
        func appendUnique(_ items: [QipaoTrack]) {
            for item in items where !item.id.isEmpty && !item.isVideoMedia {
                if seen.insert(item.id).inserted {
                    collected.append(item)
                }
            }
        }

        var serverReply: String?
        if let aiResp: AIChatProbeResponse = try? await QipaoHTTPClient.shared.postDictionary(
            "/luna/assistant/ai_chat",
            body: [
                "query": prompt,
                "content": prompt,
                "scene": "music_assistant"
            ]
        ) {
            appendUnique(aiResp.tracks ?? [])
            appendUnique(aiResp.mediaList ?? [])
            serverReply = aiResp.reply ?? aiResp.message
        }

        let queries = Self.semanticSearchQueries(for: prompt)
        let searchService = catalog.searchService
        await withTaskGroup(of: [QipaoTrack].self) { group in
            for q in queries.prefix(4) {
                group.addTask {
                    let resp = try? await searchService.search(query: q, type: .track)
                    return Array((resp?.tracks ?? []).prefix(8))
                }
            }
            for await batch in group {
                appendUnique(batch)
            }
        }

        if let matchedMode = Self.matchingSceneMode(for: prompt, in: catalog.sceneModes) {
            if let modeTracks = try? await catalog.feedService.fetchFeedSongTab(
                count: 10,
                isFirstRequest: true,
                sceneMode: matchedMode
            ) {
                appendUnique(modeTracks)
            }
        }

        if collected.count < 20, let topSeed = collected.first {
            if let related = try? await catalog.feedService.fetchRelatedTracks(seedTrackID: topSeed.id) {
                appendUnique(related)
            }
        }

        let finalTracks = Array(collected.prefix(22))
        let cleanHeadline: String = {
            if let serverReply, !serverReply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return serverReply
            }
            let clipped = prompt.count > 22 ? String(prompt.prefix(22)) + "…" : prompt
            return tr("已为你编排「\(clipped)」主题歌单")
        }()
        return (finalTracks, cleanHeadline)
    }

    private static func semanticSearchQueries(for raw: String) -> [String] {
        let lower = raw.lowercased()
        var queries: [String] = [raw]

        for entry in semanticKeywordMappings {
            if entry.keywords.contains(where: { lower.contains($0) }) {
                queries.append(contentsOf: entry.expansions)
            }
        }
        if queries.count == 1 {
            queries.append("\(raw) 精选")
        }
        var unique: [String] = []
        var seen = Set<String>()
        for q in queries where seen.insert(q).inserted {
            unique.append(q)
        }
        return unique
    }

    private static func matchingSceneMode(for prompt: String, in modes: [QipaoSceneModeItem]) -> QipaoSceneModeItem? {
        let lower = prompt.lowercased()
        for mode in modes {
            let label = mode.localizedTitle.lowercased()
            if !label.isEmpty, lower.contains(label) {
                return mode
            }
        }
        let matchesAny: (QipaoSceneModeItem, [String]) -> Bool = { item, tokens in
            let hay = item.localizedTitle.lowercased()
            return tokens.contains { hay.contains($0.lowercased()) }
        }
        if lower.contains("emo") || lower.contains("buồn") || lower.contains("sad") || lower.contains("伤感") {
            return modes.first(where: { matchesAny($0, ["emo", "伤感", "sad", "治愈"]) })
        }
        if lower.contains("gym") || lower.contains("workout") || lower.contains("chạy") || lower.contains("健身") || lower.contains("跑") {
            return modes.first(where: { matchesAny($0, ["健身", "运动", "workout", "running"]) })
        }
        if lower.contains("sleep") || lower.contains("ngủ") || lower.contains("助眠") || lower.contains("睡") {
            return modes.first(where: { matchesAny($0, ["助眠", "睡", "sleep"]) })
        }
        if lower.contains("focus") || lower.contains("code") || lower.contains("study") || lower.contains("học") || lower.contains("专注") || lower.contains("学习") {
            return modes.first(where: { matchesAny($0, ["专注", "学习", "focus", "study"]) })
        }
        return nil
    }
}

// MARK: - 独立推荐结果曲目行叶子视图

private struct AssistantCuratedTrackRow: View {
    let index: Int
    let track: QipaoTrack
    let player: Player
    let reduceMotion: Bool
    let onPlay: () -> Void

    @State private var isCurrent = false
    @State private var isPlaying = false

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                Text(String(format: "%02d", index))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(isCurrent ? MusicTint.accent : Color.secondary.opacity(0.65))
                    .frame(width: 22, alignment: .trailing)

                DesktopArtworkView(track: track, side: 40, cornerRadius: 7)
                    .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(track.name)
                            .font(.system(size: 13.5, weight: isCurrent ? .semibold : .medium))
                            .foregroundStyle(isCurrent ? MusicTint.accent : .primary)
                            .lineLimit(1)

                        if track.isVIPTrack {
                            QipaoTrackVIPBadge()
                        }
                    }

                    Text(track.artistDisplayName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if isCurrent && isPlaying {
                    AIWaveformShimmerBars(isActive: true, reduceMotion: reduceMotion)
                } else if let secs = track.durationSeconds, secs > 0 {
                    Text(String(format: "%d:%02d", secs / 60, secs % 60))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                isCurrent ? MusicTint.accent.opacity(0.09) : Color.clear,
                in: .rect(cornerRadius: 9, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 9))
        .onAppear {
            isCurrent = (player.current?.uniqueId == track.id)
            isPlaying = player.isPlaying
        }
        .onReceive(player.$current) { nextCurrent in
            let match = (nextCurrent?.uniqueId == track.id)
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
}

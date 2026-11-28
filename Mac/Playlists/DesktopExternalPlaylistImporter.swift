import AppKit
import Foundation
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// 1-Click External Playlist Importer (`外部歌单导入` — Spotify / NetEase Cloud Music / QQ Music / Apple Music / Raw Tracklist).
struct DesktopExternalPlaylistImporterSheet: View {
    struct MatchedImportItem: Identifiable {
        let id = UUID()
        let sourceTitle: String
        let sourceArtist: String
        let matchedTrack: QishuiTrack?
        var isSelected: Bool
    }

    var onImported: ((QishuiPlaylist) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    @State private var rawInput = ""
    @State private var playlistTitle = ""
    @State private var items: [MatchedImportItem] = []
    @State private var isParsingAndMatching = false
    @State private var progressCompleted = 0
    @State private var progressTotal = 0
    @State private var errorBanner: String?
    @State private var isCreatingPlaylist = false

    private var selectedTracks: [QishuiTrack] {
        items.compactMap { $0.isSelected ? $0.matchedTrack : nil }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("导入外部歌单"))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(tr("支持网易云音乐、QQ 音乐、Apple Music、Spotify 歌单链接，或直接粘贴「歌名 - 歌手」文本列表"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.06), in: .circle)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 16)

            if items.isEmpty && !isParsingAndMatching {
                inputStageView
            } else if isParsingAndMatching {
                matchingProgressView
            } else {
                reviewMatchesView
            }
        }
        .frame(width: 640, height: 540)
    }

    // MARK: - Stage 1: Link / Tracklist Input

    private var inputStageView: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $rawInput)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(10)

                if rawInput.isEmpty {
                    Text(tr("粘贴歌单分享链接（如 https://music.163.com/playlist?id=...）\n或每行一首粘贴曲目列表：\n晴天 - 周杰伦\n富士山下 - 陈奕迅\nMidnight City - M83"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .lineSpacing(3)
                        .padding(15)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
            }

            if let errorBanner {
                Text(tr(errorBanner))
                    .font(.system(size: 12))
                    .foregroundStyle(MusicTint.accent)
            }

            HStack {
                Button {
                    if let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
                        rawInput = clip
                    }
                } label: {
                    Label(tr("粘贴剪贴板"), systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button(tr("取消")) {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button {
                    startImportMatching()
                } label: {
                    Text(tr("解析并匹配曲库"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .controlSize(.regular)
                .disabled(rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 22)
    }

    // MARK: - Stage 2: Live Matching Progress

    private var matchingProgressView: some View {
        VStack(spacing: 14) {
            ProgressView(
                value: Double(progressCompleted),
                total: Double(max(progressTotal, 1))
            )
            .frame(width: 280)
            .tint(MusicTint.accent)

            Text(
                progressTotal > 0
                    ? tr("正在匹配汽水音乐曲库（\(progressCompleted) / \(progressTotal)）…")
                    : tr("正在解析外部歌单曲目…")
            )
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Stage 3: Review & 1-Click Cloud Import

    private var reviewMatchesView: some View {
        let matchedCount = items.filter { $0.matchedTrack != nil }.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(tr("歌单名称"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(tr("输入导入后的歌单名称"), text: $playlistTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                    }

                Text(tr("成功匹配 \(matchedCount) / \(items.count) 首"))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach($items) { $item in
                        HStack(spacing: 12) {
                            Toggle("", isOn: $item.isSelected)
                                .labelsHidden()
                                .disabled(item.matchedTrack == nil)

                            if let track = item.matchedTrack {
                                DesktopArtworkView(track: track, side: 34, cornerRadius: 5)
                                    .frame(width: 34, height: 34)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(track.artistDisplayName)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            } else {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        Image(systemName: "minus")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.sourceTitle)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text(item.sourceArtist.isEmpty ? tr("未找到曲库匹配") : "\(item.sourceArtist) · \(tr("未找到曲库匹配"))")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)

            HStack {
                Button(tr("重新输入")) {
                    items = []
                    playlistTitle = ""
                    errorBanner = nil
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    commitCreateImportedPlaylist()
                } label: {
                    Text(tr(isCreatingPlaylist ? "正在创建歌单…" : "导入 \(selectedTracks.count) 首至云端歌单"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .disabled(selectedTracks.isEmpty || isCreatingPlaylist)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Parsing & Concurrent Catalog Matching

    private func startImportMatching() {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        errorBanner = nil
        isParsingAndMatching = true
        progressCompleted = 0
        progressTotal = 0

        Task {
            let extracted = await QishuiExternalPlaylistParser.extract(from: input)
            guard !extracted.seeds.isEmpty else {
                isParsingAndMatching = false
                errorBanner = "未能识别到有效曲目，请粘贴公开歌单链接或按每行「歌名 - 歌手」格式输入。"
                return
            }
            playlistTitle = extracted.suggestedTitle ?? tr("外部导入歌单")

            let cappedSeeds = Array(extracted.seeds.prefix(150))
            progressTotal = cappedSeeds.count
            let searchService = catalog.searchService

            var matchedByIndex = Array<QishuiTrack?>(repeating: nil, count: cappedSeeds.count)
            let batchSize = 6
            var start = 0
            while start < cappedSeeds.count {
                let end = min(start + batchSize, cappedSeeds.count)
                let slice = start..<end
                await withTaskGroup(of: (Int, QishuiTrack?).self) { group in
                    for idx in slice {
                        let seed = cappedSeeds[idx]
                        group.addTask {
                            let primaryQuery = seed.artist.isEmpty ? seed.title : "\(seed.title) \(seed.artist)"
                            var candidates = (try? await searchService.search(query: primaryQuery, type: .track))?.tracks ?? []
                            if candidates.isEmpty, !seed.artist.isEmpty {
                                candidates = (try? await searchService.search(query: seed.title, type: .track))?.tracks ?? []
                            }
                            let best = Self.pickBestMatch(seed: seed, candidates: candidates)
                            return (idx, best)
                        }
                    }
                    for await (idx, best) in group {
                        matchedByIndex[idx] = best
                        progressCompleted += 1
                    }
                }
                start = end
            }

            items = cappedSeeds.enumerated().map { idx, seed in
                let found = matchedByIndex[idx]
                return MatchedImportItem(
                    sourceTitle: seed.title,
                    sourceArtist: seed.artist,
                    matchedTrack: found,
                    isSelected: found != nil
                )
            }
            isParsingAndMatching = false
        }
    }

    private func commitCreateImportedPlaylist() {
        let chosen = selectedTracks
        guard !chosen.isEmpty, !isCreatingPlaylist else { return }
        isCreatingPlaylist = true
        let targetName = playlistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? tr("外部导入歌单")
            : playlistTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            library.upsertQishuiTracks(chosen)
            let ids = chosen.map(\.id)
            if let created = try? await catalog.playlistService.createPlaylist(name: targetName, initialTrackIDs: ids) {
                if (created.countTracks ?? 0) < ids.count {
                    try? await catalog.playlistService.appendTracks(playlistID: created.id, trackIDs: ids)
                }
                catalog.syncAll(into: library)
                catalog.showToast("已成功导入 \(ids.count) 首歌曲至「\(targetName)」")
                isCreatingPlaylist = false
                if let onImported {
                    onImported(created)
                } else {
                    dismiss()
                    try? await Task.sleep(for: .milliseconds(240))
                    model.ui.navigate(to: .cloudPlaylist(created))
                }
            } else {
                catalog.showToast("创建云端歌单失败，请稍后重试")
                isCreatingPlaylist = false
            }
        }
    }

    nonisolated private static func pickBestMatch(seed: QishuiParsedSeedTrack, candidates: [QishuiTrack]) -> QishuiTrack? {
        guard !candidates.isEmpty else { return nil }
        let normTitle = normalize(seed.title)
        let normArtist = normalize(seed.artist)

        var bestScore = -1
        var bestTrack: QishuiTrack?
        for cand in candidates.prefix(8) where !cand.isVideoMedia {
            let cTitle = normalize(cand.name)
            let cArtist = normalize(cand.artistDisplayName)
            var score = 0
            if cTitle == normTitle {
                score += 60
            } else if !normTitle.isEmpty, (cTitle.contains(normTitle) || normTitle.contains(cTitle)) {
                score += 35
            }
            if !normArtist.isEmpty {
                if cArtist.contains(normArtist) || normArtist.contains(cArtist) {
                    score += 40
                }
            } else {
                score += 10
            }
            if score > bestScore {
                bestScore = score
                bestTrack = cand
            }
        }
        return bestScore >= 25 ? bestTrack : candidates.first(where: { !$0.isVideoMedia })
    }

    nonisolated private static func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: #"[\(\[（【].*?[\)\]）】]"#, with: "", options: .regularExpression)
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }
}

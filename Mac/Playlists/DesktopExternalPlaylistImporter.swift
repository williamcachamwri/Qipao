import AppKit
import Foundation
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// 1-Click External Playlist Importer (`外部歌单导入` — NetEase Cloud Music / QQ Music / Apple Music / Spotify / Raw Tracklist).
struct DesktopExternalPlaylistImporterSheet: View {
    struct ParsedSeedTrack: Identifiable, Hashable, Sendable {
        let id = UUID()
        let title: String
        let artist: String
    }

    struct MatchedImportItem: Identifiable {
        let id = UUID()
        let sourceTitle: String
        let sourceArtist: String
        let matchedTrack: QishuiTrack?
        var isSelected: Bool
    }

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
            // Header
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
            let extracted = await Self.extractExternalPlaylist(from: input)
            guard !extracted.seeds.isEmpty else {
                isParsingAndMatching = false
                errorBanner = "未能识别到有效曲目，请粘贴公开歌单链接或按每行「歌名 - 歌手」格式输入。"
                return
            }
            if playlistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                playlistTitle = extracted.suggestedTitle ?? tr("外部导入歌单")
            }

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
                            let query = seed.artist.isEmpty ? seed.title : "\(seed.title) \(seed.artist)"
                            let resp = try? await searchService.search(query: query, type: .track)
                            let best = Self.pickBestMatch(seed: seed, candidates: resp?.tracks ?? [])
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
                dismiss()
                model.ui.navigate(to: .cloudPlaylist(created))
            } else {
                catalog.showToast("创建云端歌单失败，请稍后重试")
                isCreatingPlaylist = false
            }
        }
    }

    // MARK: - Link & Text Parsers

    nonisolated private static func pickBestMatch(seed: ParsedSeedTrack, candidates: [QishuiTrack]) -> QishuiTrack? {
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
            } else if cTitle.contains(normTitle) || normTitle.contains(cTitle) {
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

    nonisolated static func extractExternalPlaylist(from raw: String) async -> (suggestedTitle: String?, seeds: [ParsedSeedTrack]) {
        // 1. Check if input contains an HTTP(S) URL
        if let urlRange = raw.range(of: #"https?://[^\s"<>，。！）)]+"#, options: .regularExpression),
           let initialURL = URL(string: String(raw[urlRange])) {
            var resolvedURL = initialURL
            var req = URLRequest(url: initialURL)
            req.setValue(
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                forHTTPHeaderField: "User-Agent"
            )
            req.timeoutInterval = 8

            var fetchedHTML = ""
            if let (data, resp) = try? await URLSession.shared.data(for: req) {
                if let finalURL = resp.url { resolvedURL = finalURL }
                fetchedHTML = String(data: data, encoding: .utf8) ?? ""
            }

            let host = resolvedURL.host?.lowercased() ?? ""

            // A. NetEase Cloud Music (`music.163.com`)
            if host.contains("163.com") {
                if let playlistID = extractNeteaseID(from: resolvedURL) {
                    let netease = await fetchNeteasePlaylist(id: playlistID)
                    if !netease.seeds.isEmpty {
                        return netease
                    }
                }
            }

            // B. Generic Web HTML metadata & JSON-LD extraction (Spotify / Apple Music / QQ Music)
            let htmlResult = parseHTMLPlaylist(html: fetchedHTML)
            if !htmlResult.seeds.isEmpty {
                return htmlResult
            }
        }

        // 2. Fallback: Line-by-line tracklist text parser
        return (nil, parsePlainTextTracklist(raw))
    }

    nonisolated private static func extractNeteaseID(from url: URL) -> String? {
        let abs = url.absoluteString
        if let m = abs.range(of: #"(?:playlist\?id=|playlist/|id=)(\d{5,})"#, options: .regularExpression) {
            let digits = abs[m].filter(\.isNumber)
            if !digits.isEmpty { return String(digits) }
        }
        return nil
    }

    nonisolated private static func fetchNeteasePlaylist(id: String) async -> (suggestedTitle: String?, seeds: [ParsedSeedTrack]) {
        guard let apiURL = URL(string: "https://music.163.com/api/v6/playlist/detail?id=\(id)&n=200") else {
            return (nil, [])
        }
        var req = URLRequest(url: apiURL)
        req.httpMethod = "POST"
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        req.httpBody = Data("id=\(id)&n=200".utf8)
        req.timeoutInterval = 8

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pl = (json["playlist"] as? [String: Any]) ?? (json["result"] as? [String: Any]) else {
            return (nil, [])
        }

        let name = pl["name"] as? String
        let rawTracks = (pl["tracks"] as? [[String: Any]]) ?? []
        var seeds: [ParsedSeedTrack] = []
        for t in rawTracks {
            guard let songName = t["name"] as? String, !songName.isEmpty else { continue }
            let arList = (t["ar"] as? [[String: Any]]) ?? (t["artists"] as? [[String: Any]]) ?? []
            let artistName = arList.compactMap { $0["name"] as? String }.joined(separator: " / ")
            seeds.append(ParsedSeedTrack(title: songName, artist: artistName))
        }
        return (name, seeds)
    }

    nonisolated private static func parseHTMLPlaylist(html: String) -> (suggestedTitle: String?, seeds: [ParsedSeedTrack]) {
        guard !html.isEmpty else { return (nil, []) }
        var title: String?
        if let ogRange = html.range(of: #"<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']"#, options: .regularExpression) {
            let sub = String(html[ogRange])
            if let cRange = sub.range(of: #"content=["']([^"']+)["']"#, options: .regularExpression) {
                let rawT = String(sub[cRange])
                    .replacingOccurrences(of: #"^content=["']|["']$"#, with: "", options: .regularExpression)
                title = decodeHTMLEntities(rawT)
            }
        }

        var seeds: [ParsedSeedTrack] = []
        var seen = Set<String>()

        // Match JSON `"name":"Song"` / `"songname":"Song"` patterns inside embedded Next/SSR payloads
        let pattern = #""(?:songname|trackName|name)"\s*:\s*"([^"\\]{1,80})""#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = html as NSString
            let matches = regex.matches(in: html, range: NSRange(location: 0, length: min(ns.length, 400_000)))
            for m in matches where m.numberOfRanges > 1 {
                let candidate = decodeHTMLEntities(ns.substring(with: m.range(at: 1)))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count >= 2,
                   candidate != title,
                   !candidate.lowercased().contains("spotify"),
                   !candidate.lowercased().contains("apple music"),
                   !candidate.lowercased().contains("playlist"),
                   seen.insert(candidate.lowercased()).inserted {
                    seeds.append(ParsedSeedTrack(title: candidate, artist: ""))
                    if seeds.count >= 120 { break }
                }
            }
        }
        return (title, seeds)
    }

    nonisolated private static func decodeHTMLEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    nonisolated static func parsePlainTextTracklist(_ text: String) -> [ParsedSeedTrack] {
        var seeds: [ParsedSeedTrack] = []
        var seen = Set<String>()

        for rawLine in text.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("http://"), !line.hasPrefix("https://") else { continue }
            // Strip leading numbering (`1. `, `01 - `, `#3 `)
            line = line.replacingOccurrences(of: #"^\s*#?\d+[\.\)、\-\s]+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Strip trailing duration (`03:45`)
            line = line.replacingOccurrences(of: #"\s+\d{1,2}:\d{2}\s*$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            var song = line
            var artist = ""
            let separators = [" - ", " – ", " — ", "\t", " / "]
            for sep in separators {
                if let range = line.range(of: sep) {
                    let left = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let right = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !left.isEmpty, !right.isEmpty {
                        song = left
                        artist = right
                        break
                    }
                }
            }
            song = song.replacingOccurrences(of: "^[《「\"']|[》」\"']$", with: "", options: .regularExpression)
            let key = "\(song.lowercased())|\(artist.lowercased())"
            if !song.isEmpty, seen.insert(key).inserted {
                seeds.append(ParsedSeedTrack(title: song, artist: artist))
            }
        }
        return seeds
    }
}

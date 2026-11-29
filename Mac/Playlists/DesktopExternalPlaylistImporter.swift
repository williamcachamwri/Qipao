import AppKit
import Foundation
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Editorial, Real-Time Streaming External Playlist Importer (`外部歌单导入` — Spotify / NetEase / QQ Music / Apple Music / Tracklist).
/// Built with zero AI-slop: typographic hierarchy, live source auto-detection, 1-click clipboard detection,
/// real-time row-by-row catalog matching (no dead loading void), inline audio audition, and `< 280ms` springs.
struct DesktopExternalPlaylistImporterSheet: View {
    enum RowMatchState: Equatable {
        case pending
        case matched(QipaoTrack)
        case unmatched
    }

    struct MatchedImportItem: Identifiable {
        let id = UUID()
        let indexNumber: Int
        let sourceTitle: String
        let sourceArtist: String
        var state: RowMatchState
        var isSelected: Bool

        var matchedTrack: QipaoTrack? {
            if case let .matched(track) = state { return track }
            return nil
        }
    }

    enum ReviewFilter: String, CaseIterable, Identifiable {
        case all
        case matched
        case unmatched

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: tr("全部")
            case .matched: tr("已匹配")
            case .unmatched: tr("未匹配")
            }
        }
    }

    var onImported: ((QipaoPlaylist) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    @FocusState private var isInputFocused: Bool
    @FocusState private var isTitleFocused: Bool

    @State private var rawInput = ""
    @State private var detectedClipboardLink: String?
    @State private var playlistTitle = ""
    @State private var items: [MatchedImportItem] = []
    @State private var reviewFilter: ReviewFilter = .all
    @State private var isExtractingSource = false
    @State private var isMatchingCatalog = false
    @State private var progressCompleted = 0
    @State private var progressTotal = 0
    @State private var errorBanner: String?
    @State private var isCreatingPlaylist = false
    @State private var activeTask: Task<Void, Never>?
    @State private var isHoveringClose = false

    private var isInReviewStage: Bool {
        !items.isEmpty
    }

    private var matchedItemsCount: Int {
        items.reduce(0) { $0 + ($1.matchedTrack != nil ? 1 : 0) }
    }

    private var unmatchedItemsCount: Int {
        items.reduce(0) { $0 + ($1.state == .unmatched ? 1 : 0) }
    }

    private var selectedTracks: [QipaoTrack] {
        items.compactMap { $0.isSelected ? $0.matchedTrack : nil }
    }

    private var filteredIndices: [Int] {
        items.indices.filter { idx in
            switch reviewFilter {
            case .all:
                return true
            case .matched:
                return items[idx].matchedTrack != nil
            case .unmatched:
                return items[idx].state == .unmatched
            }
        }
    }

    private var detectedSourceLabel: (name: String, icon: String)? {
        Self.detectSourceLabel(for: rawInput)
    }

    var body: some View {
        let _ = AppLocalization.shared.language

        VStack(alignment: .leading, spacing: 0) {
            sheetHeader
                .padding(.horizontal, 26)
                .padding(.top, 22)
                .padding(.bottom, 16)

            Rectangle()
                .fill(Color.primary.opacity(0.075))
                .frame(height: 0.5)

            ZStack {
                if isInReviewStage {
                    reviewStageView
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 8)),
                                    removal: .opacity
                                )
                        )
                } else {
                    inputStageView
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.0), value: isInReviewStage)
        }
        .frame(width: 668, height: 556)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            inspectClipboardForPlaylistURL()
        }
        .onDisappear {
            activeTask?.cancel()
            activeTask = nil
        }
    }

    // MARK: - Minimalist Editorial Header

    private var sheetHeader: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 9) {
                    Text(tr("导入外部歌单"))
                        .font(.system(size: 18.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    if let badge = detectedSourceLabel {
                        HStack(spacing: 4.5) {
                            Image(systemName: badge.icon)
                                .font(.system(size: 10, weight: .semibold))
                            Text(badge.name)
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.055), in: .capsule)
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.0), value: detectedSourceLabel?.name)

                Text(tr("支持网易云音乐、QQ 音乐、Apple Music、Spotify 歌单链接，或直接粘贴「歌名 - 歌手」文本列表"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Button {
                activeTask?.cancel()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isHoveringClose ? Color.primary : Color.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        Color.primary.opacity(isHoveringClose ? 0.10 : 0.05),
                        in: .circle
                    )
                    .contentShape(.circle)
            }
            .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
            .onHover { isHoveringClose = $0 }
            .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: - Stage 1: Clean Input Canvas + 1-Click Clipboard Detection

    private var inputStageView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let clipLink = detectedClipboardLink, rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                clipboardSuggestionBanner(link: clipLink)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .offset(y: -4))
                    )
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $rawInput)
                    .focused($isInputFocused)
                    .font(.system(size: 13))
                    .lineSpacing(3.5)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .disabled(isExtractingSource)

                if rawInput.isEmpty {
                    Text(tr("粘贴歌单分享链接（如 https://music.163.com/playlist?id=...）\n或每行一首粘贴曲目列表：\n晴天 - 周杰伦\n富士山下 - 陈奕迅\nMidnight City - M83"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .lineSpacing(4.5)
                        .padding(.horizontal, 17)
                        .padding(.vertical, 15)
                        .allowsHitTesting(false)
                }

                if !rawInput.isEmpty && !isExtractingSource {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            rawInput = ""
                            errorBanner = nil
                        }
                    } label: {
                        Text(tr("清空"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(.regularMaterial, in: .capsule)
                            .overlay {
                                Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                            }
                    }
                    .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.primary.opacity(isInputFocused ? 0.048 : 0.032),
                in: .rect(cornerRadius: 11, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isInputFocused ? Color.primary.opacity(0.22) : Color.primary.opacity(0.085),
                        lineWidth: isInputFocused ? 0.9 : 0.6
                    )
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isInputFocused)

            if let errorBanner {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 12, weight: .medium))
                    Text(tr(errorBanner))
                        .font(.system(size: 12))
                        .lineLimit(2)
                }
                .foregroundStyle(MusicTint.accent)
                .transition(.opacity.combined(with: .offset(y: -3)))
            }

            HStack(spacing: 10) {
                Button {
                    if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !clip.isEmpty {
                        rawInput = clip
                        errorBanner = nil
                    }
                } label: {
                    HStack(spacing: 5.5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(tr("粘贴剪贴板"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.primary.opacity(0.86))
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }
                }
                .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
                .disabled(isExtractingSource)

                Spacer(minLength: 12)

                Button {
                    activeTask?.cancel()
                    dismiss()
                } label: {
                    Text(tr("取消"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))

                Button {
                    startImportMatching()
                } label: {
                    HStack(spacing: 6) {
                        if isExtractingSource {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(tr(isExtractingSource ? "正在解析外部歌单曲目…" : "解析并匹配曲库"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 32)
                    .background(
                        MusicTint.accent.opacity(
                            rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isExtractingSource ? 0.42 : 1.0
                        ),
                        in: .rect(cornerRadius: 8, style: .continuous)
                    )
                }
                .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isExtractingSource)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 16)
        .padding(.bottom, 22)
    }

    private func clipboardSuggestionBanner(link: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "link")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(0.06), in: .circle)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(tr("剪贴板检测到歌单链接"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                Text(link)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Button {
                rawInput = link
                detectedClipboardLink = nil
                startImportMatching()
            } label: {
                Text(tr("一键填入并解析"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Color.primary.opacity(0.08), in: .capsule)
                    .overlay {
                        Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    }
            }
            .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.085), lineWidth: 0.5)
        }
    }

    // MARK: - Stage 2: Real-Time Streaming Match & Review Table

    private var reviewStageView: some View {
        let allMatchedSelected = matchedItemsCount > 0 && selectedTracks.count == matchedItemsCount

        return VStack(alignment: .leading, spacing: 0) {
            // 1. Editable Playlist Name + Filter Pills + Select All
            VStack(spacing: 11) {
                HStack(spacing: 10) {
                    Text(tr("歌单名称"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    TextField(tr("输入导入后的歌单名称"), text: $playlistTitle)
                        .focused($isTitleFocused)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(
                            Color.primary.opacity(isTitleFocused ? 0.06 : 0.04),
                            in: .rect(cornerRadius: 7.5, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .strokeBorder(
                                    Color.primary.opacity(isTitleFocused ? 0.22 : 0.09),
                                    lineWidth: isTitleFocused ? 0.8 : 0.5
                                )
                        }

                    // Live Match Ratio Summary
                    HStack(spacing: 5) {
                        if isMatchingCatalog {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.75)
                        }
                        Text(
                            isMatchingCatalog
                                ? QipaoL10n.tr(
                                    "匹配 \(progressCompleted) / \(progressTotal)",
                                    "比對 \(progressCompleted) / \(progressTotal)",
                                    "Matching \(progressCompleted) / \(progressTotal)"
                                )
                                : QipaoL10n.tr(
                                    "已匹配 \(matchedItemsCount) / \(items.count) 首",
                                    "已比對 \(matchedItemsCount) / \(items.count) 首",
                                    "Matched \(matchedItemsCount) / \(items.count)"
                                )
                        )
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.0), value: progressCompleted)
                    }
                    .fixedSize()
                }

                HStack(spacing: 6) {
                    ForEach(ReviewFilter.allCases) { filter in
                        let isSelected = reviewFilter == filter
                        let count: Int = {
                            switch filter {
                            case .all: return items.count
                            case .matched: return matchedItemsCount
                            case .unmatched: return unmatchedItemsCount
                            }
                        }()

                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.0)) {
                                reviewFilter = filter
                            }
                        } label: {
                            HStack(spacing: 4.5) {
                                Text(filter.title)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                                Text("\(count)")
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Color.primary.opacity(isSelected ? 0.82 : 0.38))
                            }
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(
                                Color.primary.opacity(isSelected ? 0.095 : 0.0),
                                in: .capsule
                            )
                            .overlay {
                                if isSelected {
                                    Capsule().strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.5)
                                }
                            }
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 8)

                    if matchedItemsCount > 0 {
                        Button {
                            let target = !allMatchedSelected
                            for idx in items.indices where items[idx].matchedTrack != nil {
                                items[idx].isSelected = target
                            }
                        } label: {
                            Text(tr(allMatchedSelected ? "取消全选" : "全选"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 12)

            // 2. Hairline Divider + Live Streaming Progress Hairline
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.primary.opacity(0.075))
                    .frame(height: 0.5)

                if isMatchingCatalog, progressTotal > 0 {
                    GeometryReader { geo in
                        let frac = CGFloat(progressCompleted) / CGFloat(max(progressTotal, 1))
                        Rectangle()
                            .fill(MusicTint.accent)
                            .frame(width: geo.size.width * min(max(frac, 0.02), 1.0), height: 1.5)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: progressCompleted)
                    }
                    .frame(height: 1.5)
                }
            }

            // 3. Track List
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filteredIndices, id: \.self) { idx in
                        DesktopImportedTrackRow(
                            item: $items[idx],
                            isAuditioning: items[idx].matchedTrack.map { player.current?.uniqueId == $0.uniqueId && player.isPlaying } == true,
                            reduceMotion: reduceMotion,
                            onAudition: { track in
                                if player.current?.uniqueId == track.uniqueId {
                                    player.toggle()
                                } else {
                                    let playablePool = items.compactMap(\.matchedTrack)
                                    player.play(track, in: playablePool.isEmpty ? [track] : playablePool)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(Color.primary.opacity(0.075))
                .frame(height: 0.5)

            // 4. Footer Bar
            HStack(spacing: 10) {
                Button {
                    activeTask?.cancel()
                    activeTask = nil
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                        isMatchingCatalog = false
                        items = []
                        reviewFilter = .all
                        errorBanner = nil
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(tr("重新输入"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.primary.opacity(0.86))
                    .padding(.horizontal, 13)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }
                }
                .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
                .disabled(isCreatingPlaylist)

                Spacer(minLength: 12)

                Button {
                    commitCreateImportedPlaylist()
                } label: {
                    HStack(spacing: 6) {
                        if isCreatingPlaylist {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "icloud.and.arrow.up.fill")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(
                            isCreatingPlaylist
                                ? tr("正在创建歌单…")
                                : QipaoL10n.tr(
                                    "导入 \(selectedTracks.count) 首至云端歌单",
                                    "匯入 \(selectedTracks.count) 首至雲端歌單",
                                    "Import \(selectedTracks.count) Songs to Cloud"
                                )
                        )
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .contentTransition(reduceMotion ? .identity : .numericText())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(
                        MusicTint.accent.opacity(selectedTracks.isEmpty || isCreatingPlaylist ? 0.40 : 1.0),
                        in: .rect(cornerRadius: 8, style: .continuous)
                    )
                }
                .buttonStyle(ImporterPressScaleStyle(reduceMotion: reduceMotion))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(selectedTracks.isEmpty || isCreatingPlaylist)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 15)
        }
    }

    // MARK: - Clipboard & Source Auto-Detection

    private func inspectClipboardForPlaylistURL() {
        guard let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.count < 480 else {
            return
        }
        let lower = raw.lowercased()
        let playlistHosts = [
            "music.163.com", "163cn.tv", "y.qq.com", "c.y.qq.com",
            "music.apple.com", "open.spotify.com/playlist", "spotify.link"
        ]
        if playlistHosts.contains(where: { lower.contains($0) }) {
            detectedClipboardLink = raw
        }
    }

    private static func detectSourceLabel(for raw: String) -> (name: String, icon: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.contains("music.163.com") || lower.contains("163cn.tv") {
            return (QipaoL10n.tr("网易云音乐", "網易雲音樂", "NetEase"), "link")
        }
        if lower.contains("y.qq.com") {
            return (QipaoL10n.tr("QQ 音乐", "QQ 音樂", "QQ Music"), "link")
        }
        if lower.contains("music.apple.com") {
            return ("Apple Music", "link")
        }
        if lower.contains("spotify.com") || lower.contains("spotify.link") {
            return ("Spotify", "link")
        }
        let nonEmptyLines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !nonEmptyLines.isEmpty {
            let label = QipaoL10n.tr(
                "\(nonEmptyLines.count) 行曲目",
                "\(nonEmptyLines.count) 行曲目",
                "\(nonEmptyLines.count) lines"
            )
            return (label, "list.bullet")
        }
        return nil
    }

    // MARK: - Concurrent Streaming Catalog Matching

    private func startImportMatching() {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }

        activeTask?.cancel()
        errorBanner = nil
        isExtractingSource = true
        progressCompleted = 0
        progressTotal = 0
        reviewFilter = .all

        activeTask = Task {
            let extracted = await QipaoExternalPlaylistParser.extract(from: input)
            guard !Task.isCancelled else { return }

            guard !extracted.seeds.isEmpty else {
                isExtractingSource = false
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    errorBanner = "未能识别到有效曲目，请粘贴公开歌单链接或按每行「歌名 - 歌手」格式输入。"
                }
                return
            }

            let cappedSeeds = Array(extracted.seeds.prefix(150))
            playlistTitle = extracted.suggestedTitle ?? tr("外部导入歌单")
            progressTotal = cappedSeeds.count
            progressCompleted = 0

            // Immediately transition to the Review Table with `.pending` rows so user sees every song right away!
            items = cappedSeeds.enumerated().map { idx, seed in
                MatchedImportItem(
                    indexNumber: idx + 1,
                    sourceTitle: seed.title,
                    sourceArtist: seed.artist,
                    state: .pending,
                    isSelected: false
                )
            }
            isExtractingSource = false
            isMatchingCatalog = true

            let searchService = catalog.searchService
            let batchSize = 6
            var start = 0

            while start < cappedSeeds.count, !Task.isCancelled {
                let end = min(start + batchSize, cappedSeeds.count)
                let slice = start..<end
                await withTaskGroup(of: (Int, QipaoTrack?).self) { group in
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
                        guard !Task.isCancelled, idx < items.count else { continue }
                        if let best {
                            items[idx].state = .matched(best)
                            items[idx].isSelected = true
                        } else {
                            items[idx].state = .unmatched
                            items[idx].isSelected = false
                        }
                        progressCompleted += 1
                    }
                }
                start = end
            }

            if !Task.isCancelled {
                isMatchingCatalog = false
            }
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
            library.upsertQipaoTracks(chosen)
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
                    try? await Task.sleep(for: .milliseconds(220))
                    model.ui.navigate(to: .cloudPlaylist(created))
                }
            } else {
                catalog.showToast("创建云端歌单失败，请稍后重试")
                isCreatingPlaylist = false
            }
        }
    }

    nonisolated private static func pickBestMatch(seed: QipaoParsedSeedTrack, candidates: [QipaoTrack]) -> QipaoTrack? {
        guard !candidates.isEmpty else { return nil }
        let normTitle = normalize(seed.title)
        let normArtist = normalize(seed.artist)

        var bestScore = -1
        var bestTrack: QipaoTrack?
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

// MARK: - Editorial Streaming Track Row with Inline Cover Audition

private struct DesktopImportedTrackRow: View {
    @Binding var item: DesktopExternalPlaylistImporterSheet.MatchedImportItem
    let isAuditioning: Bool
    let reduceMotion: Bool
    let onAudition: (QipaoTrack) -> Void

    @State private var isHovered = false
    @State private var isHoveringArtwork = false

    var body: some View {
        HStack(spacing: 11) {
            // 1. Tabular Track Number
            Text(String(format: "%02d", item.indexNumber))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 22, alignment: .trailing)

            // 2. Custom Circular Checkmark Toggle
            Button {
                guard item.matchedTrack != nil else { return }
                item.isSelected.toggle()
            } label: {
                Group {
                    switch item.state {
                    case .pending:
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.72)
                    case .matched:
                        Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(item.isSelected ? MusicTint.accent : Color.secondary.opacity(0.45))
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    case .unmatched:
                        Image(systemName: "minus.circle")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(.quaternary)
                    }
                }
                .frame(width: 18, height: 18)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(item.matchedTrack == nil)

            // 3. Artwork (with 1-click inline play/pause audition) + Track Metadata
            switch item.state {
            case let .matched(track):
                Button {
                    onAudition(track)
                } label: {
                    ZStack {
                        DesktopArtworkView(track: track, side: 36, cornerRadius: 6)
                            .frame(width: 36, height: 36)

                        if isHoveringArtwork || isAuditioning {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.44))
                                .frame(width: 36, height: 36)

                            Image(systemName: isAuditioning ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp.byLayer))
                        }
                    }
                }
                .buttonStyle(.plain)
                .onHover { isHoveringArtwork = $0 }
                .help(tr(isAuditioning ? "暂停" : "立即播放"))

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(item.isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)

                    Text(track.artistDisplayName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                // Show subtle original source hint if the matched title/artist normalized slightly differently
                if item.sourceTitle.lowercased() != track.name.lowercased() {
                    Text(item.sourceArtist.isEmpty ? item.sourceTitle : "\(item.sourceTitle) · \(item.sourceArtist)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .frame(maxWidth: 150, alignment: .trailing)
                }

            case .pending:
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
                    .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.sourceTitle)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(item.sourceArtist.isEmpty ? tr("匹配中…") : "\(item.sourceArtist) · \(tr("匹配中…"))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

            case .unmatched:
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
                    .frame(width: 36, height: 36)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.quaternary)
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

                Spacer(minLength: 8)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(
            Color.primary.opacity(isHovered ? 0.045 : 0.0),
            in: .rect(cornerRadius: 8, style: .continuous)
        )
        .contentShape(.rect)
        .onTapGesture {
            if item.matchedTrack != nil {
                item.isSelected.toggle()
            }
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0), value: item.state)
    }
}

private struct ImporterPressScaleStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(reduceMotion ? nil : .spring(duration: 0.13, bounce: 0.10), value: configuration.isPressed)
    }
}

import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

struct DesktopTrackPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    let title: String
    var subtitle: String?
    let tracks: [any Playable]
    var emptyPrompt: String?
    var openDoor: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?
    var removeMenuLabel: String = "从歌单移除"
    var extraToolbarTitle: String?
    var extraToolbarIcon: String?
    var extraToolbarAction: (() -> Void)?
    var destructiveToolbarTitle: String?
    var destructiveConfirmPrompt: String?
    var destructiveToolbarAction: (() -> Void)?
    var acceptsAudioFileDrop = false

    @State private var filterQuery = ""
    @State private var confirmsDestructive = false
    @State private var isDropTargeted = false
    @State private var isPicking = false
    @State private var selectedIDs = Set<String>()

    private static let coverWarm = 40
    private static let rowArtworkSide: CGFloat = 42

    private var filteredTracks: [any Playable] {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(q)
                || $0.displayPerformer.localizedCaseInsensitiveContains(q)
                || ($0.albumSubtitle?.localizedCaseInsensitiveContains(q) == true)
        }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let shown = filteredTracks
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(tr(title))
                            .font(.system(size: 32, weight: .bold))
                        Spacer()
                        headerActions(shown: shown)
                    }

                    HStack(spacing: 12) {
                        if let subtitle, !subtitle.isEmpty {
                            Text(tr(subtitle))
                                .font(.system(size: 13.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)

                        if tracks.count >= 8 {
                            DesktopInlineTrackFilterField(query: $filterQuery)
                        }
                    }

                    if isPicking && !tracks.isEmpty {
                        DesktopBatchPickbar(
                            allTracks: shown.isEmpty ? tracks : shown,
                            selectedIDs: $selectedIDs,
                            removeTitle: onRemove != nil ? removeMenuLabel : nil,
                            onBatchRemove: onRemove.map { removeFn in
                                { items in
                                    for item in items { removeFn(item) }
                                }
                            },
                            onExit: {
                                isPicking = false
                                selectedIDs.removeAll()
                            }
                        )
                        .padding(.top, 6)
                    }
                }

                if tracks.isEmpty {
                    emptyState
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: filterQuery)
                        .padding(.top, 44)
                } else {
                    rows(shown: shown)
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle(Text(tr(title)))
        .overlay {
            if acceptsAudioFileDrop && isDropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(MusicTint.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .padding(14)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard acceptsAudioFileDrop else { return false }
            let audioExts: Set<String> = ["mp3", "flac", "m4a", "wav", "aac", "ogg", "alac", "aiff"]
            let valid = urls.filter { audioExts.contains($0.pathExtension.lowercased()) }
            guard !valid.isEmpty else { return false }
            Task {
                await library.importAudioFiles(urls: valid)
                model.catalog.showToast("已导入 \(valid.count) 首本地音乐")
            }
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .confirmationDialog(
            tr(destructiveConfirmPrompt ?? "确定要执行此操作吗？"),
            isPresented: $confirmsDestructive,
            titleVisibility: .visible
        ) {
            if let destructiveToolbarTitle, let destructiveToolbarAction {
                Button(tr(destructiveToolbarTitle), role: .destructive, action: destructiveToolbarAction)
            }
            Button(tr("取消"), role: .cancel) {}
        }
        .task(id: Array(tracks.prefix(Self.coverWarm).map(\.uniqueId))) {
            CoverArtwork.shared.prefetch(Array(tracks.prefix(Self.coverWarm)), side: Self.rowArtworkSide)
        }
    }

    private func rows(shown: [any Playable]) -> some View {
        LazyVStack(spacing: 2) {
            ForEach(Array(shown.enumerated()), id: \.element.uniqueId) { offset, track in
                DesktopTrackRow(
                    track: track,
                    index: offset,
                    tracks: shown,
                    showsArtwork: true,
                    isPicking: isPicking,
                    isSelected: selectedIDs.contains(track.uniqueId),
                    onToggleSelect: {
                        if selectedIDs.contains(track.uniqueId) {
                            selectedIDs.remove(track.uniqueId)
                        } else {
                            selectedIDs.insert(track.uniqueId)
                        }
                    },
                    onRemove: onRemove,
                    removeLabel: removeMenuLabel
                )
            }
        }
    }

    private func headerActions(shown: [any Playable]) -> some View {
        HStack(spacing: 10) {
            if let extraToolbarTitle, let extraToolbarAction {
                Button(action: extraToolbarAction) {
                    if let extraToolbarIcon {
                        Label(tr(extraToolbarTitle), systemImage: extraToolbarIcon)
                    } else {
                        Text(tr(extraToolbarTitle))
                    }
                }
                .buttonStyle(.bordered)
            }

            if !tracks.isEmpty {
                Button {
                    let list = shown.isEmpty ? tracks : shown
                    guard let first = list.first else { return }
                    player.play(first, in: list)
                } label: {
                    Label(tr("播放全部"), systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)

                Button {
                    let list = shown.isEmpty ? tracks : shown
                    guard let first = list.first else { return }
                    player.setShuffled(true)
                    player.play(first, in: list)
                } label: {
                    Label(tr("随机播放"), systemImage: "shuffle")
                }
                .buttonStyle(.bordered)

                Button {
                    isPicking.toggle()
                    if !isPicking { selectedIDs.removeAll() }
                } label: {
                    Label(tr(isPicking ? "退出批量" : "批量操作"), systemImage: "checkmark.circle")
                }
                .buttonStyle(.bordered)

                if let destructiveToolbarTitle, destructiveToolbarAction != nil {
                    Button(role: .destructive) {
                        confirmsDestructive = true
                    } label: {
                        Label(tr(destructiveToolbarTitle), systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .controlSize(.regular)
    }

    @ViewBuilder private var emptyState: some View {
        ContentUnavailableView {
            Label(tr(emptyPrompt ?? title), systemImage: "music.note.list")
        } description: {
            Text(tr(acceptsAudioFileDrop ? "可将本地 FLAC / MP3 / M4A 音频文件直接拖入此处，或点击右上角导入。" : "当前列表暂无歌曲。"))
        } actions: {
            if let extraToolbarTitle, let extraToolbarAction {
                Button(action: extraToolbarAction) { Text(tr(extraToolbarTitle)) }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
            } else if let openDoor {
                Button(action: openDoor) { Text(tr("去发现音乐")) }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }
}

struct DesktopInlineTrackFilterField: View {
    @Binding var query: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            TextField(tr("筛选歌曲或歌手"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .frame(width: 156)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }
}

@MainActor
enum DesktopPanes {
    static func all(_ model: DesktopAppModel) -> [any Playable] {
        var seen = Set<String>()
        var out: [any Playable] = []
        for item in model.catalog.feedTracks where seen.insert(item.id).inserted {
            out.append(item)
        }
        for item in model.catalog.likedTracks where seen.insert(item.id).inserted {
            out.append(item)
        }
        for row in model.library.storedTracks where seen.insert(row.uniqueId).inserted {
            out.append(row)
        }
        return out
    }

    static func favorites(_ model: DesktopAppModel) -> [any Playable] {
        var seen = Set<String>()
        var out: [any Playable] = []
        if !model.catalog.likedTracks.isEmpty {
            for cloud in model.catalog.likedTracks where seen.insert(cloud.id).inserted {
                out.append(cloud)
            }
            for fav in model.library.favorites where fav.track.uniqueId.hasPrefix("local:") && seen.insert(fav.track.uniqueId).inserted {
                out.append(fav.track)
            }
        } else {
            for fav in model.library.favorites where seen.insert(fav.track.uniqueId).inserted {
                out.append(fav.track)
            }
        }
        return out
    }

    static func recent(_ model: DesktopAppModel) -> [any Playable] {
        var seen = Set<String>()
        var out: [any Playable] = []
        for local in model.library.recentlyPlayed where seen.insert(local.uniqueId).inserted {
            out.append(local)
        }
        for cloud in model.catalog.cloudRecentTracks where seen.insert(cloud.id).inserted {
            out.append(cloud)
        }
        return out
    }

    static func downloaded(_ model: DesktopAppModel) -> [any Playable] {
        model.library.storedTracks.filter(\.isDownloaded)
    }

    static func localPlaylist(_ model: DesktopAppModel, id: Int64) -> [any Playable] {
        model.library.tracks(in: id)
    }
}

// MARK: - Shared Multi-Select Action Bar (`MusicPickbar` — `批量操作`)

struct DesktopBatchPickbar: View {
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    let allTracks: [any Playable]
    @Binding var selectedIDs: Set<String>
    var removeTitle: String? = nil
    var onBatchRemove: (([any Playable]) -> Void)? = nil
    let onExit: () -> Void

    private var selectedTracks: [any Playable] {
        allTracks.filter { selectedIDs.contains($0.uniqueId) }
    }

    private var isAllSelected: Bool {
        !allTracks.isEmpty && allTracks.allSatisfy { selectedIDs.contains($0.uniqueId) }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let picked = selectedTracks
        let editableCloud = catalog.editableCloudPlaylists(myUserID: session.profile?.id)

        HStack(spacing: 10) {
            Button {
                if isAllSelected {
                    selectedIDs.removeAll()
                } else {
                    for t in allTracks { selectedIDs.insert(t.uniqueId) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isAllSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isAllSelected ? MusicTint.accent : Color.secondary)
                    Text(tr(isAllSelected ? "取消全选" : "全选"))
                }
                .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.plain)

            Text(tr("已选 \(picked.count) 首"))
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            Divider().frame(height: 14)

            Button {
                guard let first = picked.first else { return }
                player.play(first, in: picked)
            } label: {
                Label(tr("播放选中"), systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(MusicTint.accent)
            .disabled(picked.isEmpty)

            Menu {
                if !editableCloud.isEmpty {
                    Section(tr("汽水云端歌单")) {
                        ForEach(editableCloud) { pl in
                            Button(pl.localizedTitle) {
                                let items = picked
                                Task { await catalog.appendTracksBatch(items, toCloudPlaylist: pl.id) }
                                onExit()
                            }
                        }
                    }
                }
                if !library.playlists.isEmpty {
                    Section(tr("本机歌单")) {
                        ForEach(library.playlists) { local in
                            Button(local.name) {
                                for item in picked {
                                    library.add(item, to: local.id)
                                }
                                catalog.showToast("已将 \(picked.count) 首歌曲添加到「\(local.name)」")
                                onExit()
                            }
                        }
                    }
                }
            } label: {
                Label(tr("添加到歌单"), systemImage: "text.badge.plus")
            }
            .menuStyle(.borderedButton)
            .disabled(picked.isEmpty || (editableCloud.isEmpty && library.playlists.isEmpty))

            Button {
                let downloadable = picked.filter { !$0.isDownloaded && !$0.uniqueId.hasPrefix("local:") }
                guard !downloadable.isEmpty else {
                    catalog.showToast("所选歌曲均已下载")
                    return
                }
                catalog.showToast("已开始后台下载 \(downloadable.count) 首歌曲")
                let sound = player
                Task {
                    for item in downloadable {
                        await sound.download(item)
                    }
                    catalog.showToast("已完成 \(downloadable.count) 首歌曲下载")
                }
                onExit()
            } label: {
                Label(tr("批量下载"), systemImage: "arrow.down.circle")
            }
            .buttonStyle(.bordered)
            .disabled(picked.isEmpty)

            if let removeTitle, let onBatchRemove {
                Button(role: .destructive) {
                    let items = picked
                    onBatchRemove(items)
                    selectedIDs.removeAll()
                } label: {
                    Label(tr(removeTitle), systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(picked.isEmpty)
            }

            Spacer()

            Button(tr("完成"), action: onExit)
                .buttonStyle(.bordered)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }
}

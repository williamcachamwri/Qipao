import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

struct DesktopTrackPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var artwork: CoverArtwork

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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(title)
                            .font(.system(size: 32, weight: .bold))
                        Spacer()
                        headerActions
                    }

                    HStack(spacing: 12) {
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 13.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)

                        if tracks.count >= 8 {
                            DesktopInlineTrackFilterField(query: $filterQuery)
                        }
                    }
                }

                if tracks.isEmpty {
                    emptyState
                } else if filteredTracks.isEmpty {
                    ContentUnavailableView.search(text: filterQuery)
                        .padding(.top, 44)
                } else {
                    rows
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle(Text(title))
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
            destructiveConfirmPrompt ?? "确定要执行此操作吗？",
            isPresented: $confirmsDestructive,
            titleVisibility: .visible
        ) {
            if let destructiveToolbarTitle, let destructiveToolbarAction {
                Button(destructiveToolbarTitle, role: .destructive, action: destructiveToolbarAction)
            }
            Button("取消", role: .cancel) {}
        }
        .task(id: Array(tracks.prefix(Self.coverWarm).map(\.uniqueId))) {
            artwork.prefetch(Array(tracks.prefix(Self.coverWarm)), side: Self.rowArtworkSide)
        }
    }

    private var rows: some View {
        let shown = filteredTracks
        return LazyVStack(spacing: 2) {
            ForEach(Array(shown.enumerated()), id: \.element.uniqueId) { offset, track in
                DesktopTrackRow(
                    track: track,
                    index: offset,
                    tracks: shown,
                    showsArtwork: true,
                    onRemove: onRemove,
                    removeLabel: removeMenuLabel
                )
            }
        }
    }

    private var headerActions: some View {
        HStack(spacing: 10) {
            if let extraToolbarTitle, let extraToolbarAction {
                Button(action: extraToolbarAction) {
                    if let extraToolbarIcon {
                        Label(extraToolbarTitle, systemImage: extraToolbarIcon)
                    } else {
                        Text(extraToolbarTitle)
                    }
                }
                .buttonStyle(.bordered)
            }

            if !tracks.isEmpty {
                Button {
                    guard let first = filteredTracks.first ?? tracks.first else { return }
                    player.play(first, in: filteredTracks.isEmpty ? tracks : filteredTracks)
                } label: {
                    Label("播放全部", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)

                Button {
                    let list = filteredTracks.isEmpty ? tracks : filteredTracks
                    guard let first = list.first else { return }
                    player.setShuffled(true)
                    player.play(first, in: list)
                } label: {
                    Label("随机播放", systemImage: "shuffle")
                }
                .buttonStyle(.bordered)

                if let destructiveToolbarTitle, destructiveToolbarAction != nil {
                    Button(role: .destructive) {
                        confirmsDestructive = true
                    } label: {
                        Label(destructiveToolbarTitle, systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .controlSize(.regular)
    }

    @ViewBuilder private var emptyState: some View {
        ContentUnavailableView {
            Label(emptyPrompt ?? title, systemImage: "music.note.list")
        } description: {
            Text(acceptsAudioFileDrop ? "可将本地 FLAC / MP3 / M4A 音频文件直接拖入此处，或点击右上角导入。" : "当前列表暂无歌曲。")
        } actions: {
            if let extraToolbarTitle, let extraToolbarAction {
                Button(action: extraToolbarAction) { Text(extraToolbarTitle) }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
            } else if let openDoor {
                Button(action: openDoor) { Text("去发现音乐") }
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

            TextField("筛选歌曲或歌手", text: $query)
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
        for fav in model.library.favorites where seen.insert(fav.track.uniqueId).inserted {
            out.append(fav.track)
        }
        for cloud in model.catalog.likedTracks where seen.insert(cloud.id).inserted {
            out.append(cloud)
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

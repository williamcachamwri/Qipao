import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopTrackPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var artwork: CoverArtwork

    let title: String
    var subtitle: String?
    let tracks: [any Playable]
    var emptyPrompt: String?
    var openDoor: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?
    var onUpload: (() -> Void)?

    private static let coverWarm = 40
    private static let rowArtworkSide: CGFloat = 42

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title)
                            .font(.system(size: 32, weight: .bold))
                        Spacer()
                        if !tracks.isEmpty { headerActions }
                        else if let onUpload {
                            Button(action: onUpload) {
                                Label("Thêm nhạc từ máy", systemImage: "plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(MusicTint.accent)
                            .controlSize(.large)
                        }
                    }

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    }
                }

                if tracks.isEmpty {
                    emptyState
                } else {
                    rows
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle(Text(title))
        .task(id: Array(tracks.prefix(Self.coverWarm).map(\.uniqueId))) {
            artwork.prefetch(Array(tracks.prefix(Self.coverWarm)), side: Self.rowArtworkSide)
        }
    }

    private var rows: some View {
        LazyVStack(spacing: 2) {
            ForEach(Array(tracks.enumerated()), id: \.element.uniqueId) { offset, track in
                DesktopTrackRow(
                    track: track,
                    index: offset,
                    tracks: tracks,
                    showsArtwork: true,
                    onRemove: onRemove
                )
            }
        }
    }

    private var headerActions: some View {
        HStack(spacing: 10) {
            Button {
                guard let first = tracks.first else { return }
                player.play(first, in: tracks)
            } label: {
                Label("Phát tất cả", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(MusicTint.accent)

            Button {
                guard let first = tracks.first else { return }
                player.setShuffled(true)
                player.play(first, in: tracks)
            } label: {
                Label("Phát ngẫu nhiên", systemImage: "shuffle")
            }
            .buttonStyle(.bordered)

            if let onUpload {
                Button(action: onUpload) {
                    Label("Thêm nhạc", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder private var emptyState: some View {
        ContentUnavailableView {
            Label(emptyPrompt ?? title, systemImage: "music.note.list")
        } description: {
            Text(localized("Chưa có bài hát nào trong mục này."))
        } actions: {
            if let openDoor {
                Button(action: openDoor) { Text("Khám phá nhạc") }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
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

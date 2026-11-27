import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopShelf<Content: View>: View {
    let title: String
    var showsSeeAll = false
    var seeAll: () -> Void = {}
    @ViewBuilder var content: () -> Content

    private static var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if showsSeeAll {
                    Button("查看全部", action: seeAll)
                        .buttonStyle(.link)
                        .controlSize(.small)
                }
            }
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 20) {
                content()
            }
        }
    }
}

// MARK: - Home Pane

struct DesktopHomePane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @State private var isRefreshingRadio = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) {
                    Text("推荐")
                        .font(.system(size: 32, weight: .bold))
                    Spacer()

                    Button {
                        isRefreshingRadio = true
                        Task {
                            await catalog.refreshDailyRadio(into: library)
                            isRefreshingRadio = false
                        }
                    } label: {
                        Label(
                            isRefreshingRadio ? "刷新中…" : "换一批推荐",
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isRefreshingRadio)

                    if !catalog.feedTracks.isEmpty {
                        Button {
                            player.play(catalog.feedTracks[0], in: catalog.feedTracks)
                        } label: {
                            Label("播放个性电台", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MusicTint.accent)
                        .controlSize(.large)
                    }
                }

                DesktopHomeHeroes()

                if !catalog.feedTracks.isEmpty {
                    DesktopShelf(title: "今日为你推荐") {
                        ForEach(catalog.feedTracks.prefix(12)) { track in
                            DesktopMediaCard(
                                title: track.name,
                                subtitle: track.artistDisplayName,
                                artwork: .track(track)
                            ) {
                                player.play(track, in: catalog.feedTracks)
                            } playAction: {
                                player.play(track, in: catalog.feedTracks)
                            }
                        }
                    }
                }

                if !catalog.discoverPlaylists.isEmpty {
                    DesktopShelf(
                        title: "推荐歌单",
                        showsSeeAll: catalog.discoverPlaylists.count > 6,
                        seeAll: { model.ui.selection = .discover }
                    ) {
                        ForEach(catalog.discoverPlaylists.prefix(6)) { pl in
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.countTracks.map { "\($0) 首" } ?? pl.desc,
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            } playAction: {
                                Task { await playCloudPlaylist(pl) }
                            }
                        }
                    }
                }

                if !recent.isEmpty {
                    DesktopShelf(
                        title: "历史播放",
                        showsSeeAll: recent.count > 6,
                        seeAll: { model.ui.selection = .recent }
                    ) {
                        ForEach(Array(recent.prefix(6)), id: \.uniqueId) { track in
                            DesktopMediaCard(
                                title: track.displayTitle,
                                subtitle: track.displayPerformer,
                                artwork: .track(track)
                            ) {
                                player.play(track, in: recent)
                            } playAction: {
                                player.play(track, in: recent)
                            }
                        }
                    }
                }

                if !catalog.cloudPlaylists.isEmpty {
                    DesktopShelf(
                        title: "创建的歌单",
                        showsSeeAll: catalog.cloudPlaylists.count > 6,
                        seeAll: { model.ui.selection = .playlists }
                    ) {
                        ForEach(catalog.cloudPlaylists.prefix(6)) { pl in
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.countTracks.map { "\($0) 首" },
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            } playAction: {
                                Task { await playCloudPlaylist(pl) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle("推荐")
    }

    private var recent: [any Playable] { DesktopPanes.recent(model) }

    private func playCloudPlaylist(_ pl: QishuiPlaylist) async {
        guard let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
              let first = detail.tracks.first else { return }
        library.upsertQishuiTracks(detail.tracks)
        player.play(first, in: detail.tracks)
    }
}

// MARK: - Discover & Charts Pane

struct DesktopDiscoverPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .firstTextBaseline) {
                    Text("发现")
                        .font(.system(size: 32, weight: .bold))
                    Spacer()
                }

                if !catalog.chartSections.isEmpty {
                    DesktopShelf(title: "官方排行榜") {
                        ForEach(catalog.chartSections) { chart in
                            DesktopMediaCard(
                                title: chart.title,
                                subtitle: chart.subtitle ?? "\(chart.tracks.count) 首",
                                artwork: .url(chart.tracks.first?.coverURL(sidePixels: 512))
                            ) {
                                model.ui.navigate(
                                    to: .chart(
                                        id: chart.id,
                                        title: chart.title,
                                        subtitle: chart.subtitle,
                                        tracks: chart.tracks
                                    )
                                )
                            } playAction: {
                                if let first = chart.tracks.first {
                                    library.upsertQishuiTracks(chart.tracks)
                                    player.play(first, in: chart.tracks)
                                }
                            }
                        }
                    }
                }

                if !catalog.discoverPlaylists.isEmpty {
                    DesktopShelf(title: "精选心情歌单") {
                        ForEach(catalog.discoverPlaylists) { pl in
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.desc ?? pl.countTracks.map { "\($0) 首" },
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            } playAction: {
                                Task {
                                    if let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                       let first = detail.tracks.first {
                                        library.upsertQishuiTracks(detail.tracks)
                                        player.play(first, in: detail.tracks)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle("发现")
    }
}

// MARK: - Playlists Pane (Cloud + Local)

struct DesktopPlaylistsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @State private var showsCreation = false
    @State private var name = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) {
                    Text("歌单")
                        .font(.system(size: 32, weight: .bold))
                    Spacer()
                    Button {
                        name = ""
                        showsCreation = true
                    } label: {
                        Label("新建歌单", systemImage: "plus")
                    }
                    .controlSize(.large)
                }

                if catalog.cloudPlaylists.isEmpty && library.playlists.isEmpty {
                    ContentUnavailableView(
                        "暂无歌单",
                        systemImage: "music.note.list",
                        description: Text("创建新歌单，或从汽水音乐收藏你喜爱的歌单。")
                    )
                    .padding(.top, 60)
                } else {
                    if !catalog.cloudPlaylists.isEmpty {
                        DesktopShelf(title: "创建的歌单") {
                            ForEach(catalog.cloudPlaylists) { pl in
                                DesktopMediaCard(
                                    title: pl.title,
                                    subtitle: pl.countTracks.map { "\($0) 首" },
                                    artwork: .url(pl.coverURL)
                                ) {
                                    model.ui.navigate(to: .cloudPlaylist(pl))
                                } playAction: {
                                    Task {
                                        if let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                           let first = detail.tracks.first {
                                            library.upsertQishuiTracks(detail.tracks)
                                            player.play(first, in: detail.tracks)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !library.playlists.isEmpty {
                        DesktopShelf(title: "本机歌单") {
                            ForEach(library.playlists) { list in
                                let firstTrack = library.firstTrack(in: list.id)
                                DesktopMediaCard(
                                    title: list.name,
                                    subtitle: "\(list.trackCount) 首",
                                    artwork: firstTrack.map { .track($0) } ?? .glyph("music.note.list")
                                ) {
                                    model.ui.navigate(to: .localPlaylist(list.id))
                                } playAction: {
                                    let tracks = library.tracks(in: list.id)
                                    if let first = tracks.first {
                                        player.play(first, in: tracks)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle("歌单")
        .sheet(isPresented: $showsCreation) {
            DesktopNameSheet(title: "新建歌单", placeholder: "输入歌单名称", name: $name) {
                let targetName = name
                showsCreation = false
                Task {
                    await catalog.createCloudPlaylist(named: targetName, library: library)
                }
            }
        }
    }
}

// MARK: - Cloud Playlist, Local Playlist, Album, and Artist Detail Pages

struct DesktopCloudPlaylistDetail: View {
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    let playlist: QishuiPlaylist

    @State private var tracks: [QishuiTrack] = []
    @State private var fullPlaylist: QishuiPlaylist?
    @State private var isLoading = true

    var body: some View {
        let info = fullPlaylist ?? playlist
        DesktopCollectionHeroPage(
            eyebrow: "歌单",
            title: info.title,
            authorLine: info.owner?.displayName ?? "汽水音乐",
            descriptionLine: info.desc,
            artworkURL: info.coverURL,
            tracks: tracks,
            isLoading: isLoading
        )
        .task(id: playlist.id) {
            isLoading = true
            defer { isLoading = false }
            if let resp = try? await catalog.playlistService.getPlaylistDetail(playlistID: playlist.id, count: 150) {
                fullPlaylist = resp.playlist ?? playlist
                tracks = resp.tracks
                library.upsertQishuiTracks(resp.tracks)
            }
        }
    }
}

struct DesktopAlbumDetail: View {
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library

    let album: QishuiAlbum

    @State private var tracks: [QishuiTrack] = []
    @State private var fullAlbum: QishuiAlbum?
    @State private var isLoading = true

    var body: some View {
        let info = fullAlbum ?? album
        DesktopCollectionHeroPage(
            eyebrow: "专辑",
            title: info.name,
            authorLine: info.artistDisplayName,
            descriptionLine: info.desc,
            artworkURL: info.coverURL,
            tracks: tracks,
            isLoading: isLoading
        )
        .task(id: album.id) {
            isLoading = true
            defer { isLoading = false }
            if let resp = try? await catalog.catalogService.getAlbumDetail(albumID: album.id) {
                fullAlbum = resp.album ?? album
                tracks = resp.allPlayableTracks
                library.upsertQishuiTracks(tracks)
            }
        }
    }
}

struct DesktopArtistDetail: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library

    let artist: QishuiArtist

    @State private var tracks: [QishuiTrack] = []
    @State private var albums: [QishuiAlbum] = []
    @State private var fullArtist: QishuiArtist?
    @State private var isLoading = true

    var body: some View {
        let info = fullArtist ?? artist
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                DesktopCollectionHeaderView(
                    eyebrow: "歌手",
                    title: info.name,
                    authorLine: info.countTracks.map { "\($0) 首歌曲" } ?? "汽水音乐人",
                    descriptionLine: info.briefIntro,
                    artworkURL: info.avatarURL,
                    tracks: tracks
                )

                Divider()

                if isLoading && tracks.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if !tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("热门单曲")
                            .font(.system(size: 19, weight: .bold))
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
                    }
                }

                if !albums.isEmpty {
                    DesktopShelf(title: "专辑与单曲") {
                        ForEach(albums) { alb in
                            DesktopMediaCard(
                                title: alb.name,
                                subtitle: alb.artistDisplayName,
                                artwork: .url(alb.coverURL)
                            ) {
                                model.ui.navigate(to: .album(alb))
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 42)
            .padding(.vertical, 34)
        }
        .navigationTitle(Text(info.name))
        .task(id: artist.id) {
            isLoading = true
            defer { isLoading = false }
            async let detailTask = try? catalog.catalogService.getArtistDetail(artistID: artist.id)
            async let tracksTask = try? catalog.catalogService.listArtistTracks(artistID: artist.id, count: 50)
            async let albumsTask = try? catalog.catalogService.listArtistAlbums(artistID: artist.id, count: 24)
            let (det, trk, alb) = await (detailTask, tracksTask, albumsTask)
            fullArtist = det?.artist ?? artist
            let songList = trk?.tracks ?? det?.hotTracks ?? []
            let mvList = (det?.hotMVs ?? []).compactMap { $0.asPlayableTrack() }
            var merged: [QishuiTrack] = []
            var seen = Set<String>()
            for item in songList + mvList where seen.insert(item.id).inserted {
                merged.append(item)
            }
            tracks = merged
            albums = alb?.albums ?? det?.albums ?? []
            library.upsertQishuiTracks(tracks)
        }
    }
}

struct DesktopPlaylistDetail: View {
    @EnvironmentObject private var library: Library
    let id: Int64

    var body: some View {
        let playlist = library.playlists.first { $0.id == id }
        let tracks = library.tracks(in: id)
        DesktopCollectionHeroPage(
            eyebrow: "本机歌单",
            title: playlist?.name ?? "歌单",
            authorLine: "汽水音乐 Mac",
            descriptionLine: nil,
            artworkURL: tracks.first?.coverUniqueId.flatMap(URL.init(string:)),
            tracks: tracks,
            isLoading: false,
            onRemove: { removed in
                library.remove(removed, from: id)
            }
        )
    }
}

// MARK: - Shared Doni Collection Hero Page (`278pt` cover + metadata baseline)

private struct DesktopCollectionHeroPage: View {
    let eyebrow: String
    let title: String
    let authorLine: String
    let descriptionLine: String?
    let artworkURL: URL?
    let tracks: [any Playable]
    let isLoading: Bool
    var onRemove: ((any Playable) -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                DesktopCollectionHeaderView(
                    eyebrow: eyebrow,
                    title: title,
                    authorLine: authorLine,
                    descriptionLine: descriptionLine,
                    artworkURL: artworkURL,
                    tracks: tracks
                )

                Divider()

                if isLoading && tracks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                } else if tracks.isEmpty {
                    ContentUnavailableView(
                        "暂无歌曲",
                        systemImage: "music.note.list"
                    )
                } else {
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
            }
            .padding(.horizontal, 42)
            .padding(.vertical, 34)
        }
        .navigationTitle(Text(title))
    }
}

private struct DesktopCollectionHeaderView: View {
    @EnvironmentObject private var player: Player
    let eyebrow: String
    let title: String
    let authorLine: String
    let descriptionLine: String?
    let artworkURL: URL?
    let tracks: [any Playable]

    @State private var isCoverHovered = false

    private static let coverSide: CGFloat = 256
    private static let coverRadius: CGFloat = 11

    var body: some View {
        HStack(alignment: .bottom, spacing: 34) {
            DesktopArtworkView(url: artworkURL, side: Self.coverSide, cornerRadius: Self.coverRadius)
                .frame(width: Self.coverSide, height: Self.coverSide)
                .scaleEffect(isCoverHovered ? 1.012 : 1)
                .shadow(color: .black.opacity(isCoverHovered ? 0.24 : 0.20),
                        radius: isCoverHovered ? 22 : 18, y: isCoverHovered ? 12 : 10)
                .onHover { isCoverHovered = $0 }
                .animation(.snappy(duration: 0.25, extraBounce: 0.04), value: isCoverHovered)

            VStack(alignment: .leading, spacing: 10) {
                Text(eyebrow)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(title)
                    .font(.system(size: 30, weight: .bold))
                    .lineLimit(2)

                if !authorLine.isEmpty {
                    Text(authorLine)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)
                        .lineLimit(1)
                }

                if let descriptionLine, !descriptionLine.isEmpty {
                    Text(descriptionLine)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Text("共 \(tracks.count) 首")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button {
                        guard let first = tracks.first else { return }
                        player.play(first, in: tracks)
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
                    .disabled(tracks.isEmpty)

                    Button {
                        guard let first = tracks.first else { return }
                        player.setShuffled(true)
                        player.play(first, in: tracks)
                    } label: {
                        Label("随机播放", systemImage: "shuffle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(tracks.isEmpty)
                }
                .controlSize(.large)
                .padding(.top, 4)
            }
            .frame(maxWidth: 620, alignment: .leading)

            Spacer(minLength: 0)
        }
    }
}

struct DesktopNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let placeholder: String
    @Binding var name: String
    let commit: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            TextField(placeholder, text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(commit)
            HStack {
                Button("取消") { dismiss() }
                Button("创建", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

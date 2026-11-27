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
                Text(LocalizedStringKey(title))
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if showsSeeAll {
                    Button("Xem tất cả", action: seeAll)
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
                    Text("Trang chủ")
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
                            isRefreshingRadio ? "Đang làm mới…" : "Đổi nhạc gợi ý",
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
                            Label("Phát Đài Qishui", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MusicTint.accent)
                        .controlSize(.large)
                    }
                }

                DesktopHomeHeroes()

                if !catalog.feedTracks.isEmpty {
                    DesktopShelf(title: "Gợi ý hôm nay cho bạn") {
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
                        title: "Tuyển tập nổi bật",
                        showsSeeAll: catalog.discoverPlaylists.count > 6,
                        seeAll: { model.ui.selection = .discover }
                    ) {
                        ForEach(catalog.discoverPlaylists.prefix(6)) { pl in
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.countTracks.map { "\($0) bài" } ?? pl.desc,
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
                        title: "Nghe gần đây",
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
                        title: "Danh sách Qishui của bạn",
                        showsSeeAll: catalog.cloudPlaylists.count > 6,
                        seeAll: { model.ui.selection = .playlists }
                    ) {
                        ForEach(catalog.cloudPlaylists.prefix(6)) { pl in
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.countTracks.map { "\($0) bài" },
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
        .navigationTitle("Trang chủ")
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
                    Text("Khám phá & Bảng xếp hạng")
                        .font(.system(size: 32, weight: .bold))
                    Spacer()
                }

                if !catalog.chartSections.isEmpty {
                    DesktopShelf(title: "Bảng xếp hạng Qishui Music") {
                        ForEach(catalog.chartSections) { chart in
                            DesktopMediaCard(
                                title: chart.title,
                                subtitle: chart.subtitle ?? "\(chart.tracks.count) bài",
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
                    DesktopShelf(title: "Tuyển tập chọn lọc theo tâm trạng") {
                        ForEach(catalog.discoverPlaylists) { pl in
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.desc ?? pl.countTracks.map { "\($0) bài" },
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
        .navigationTitle("Khám phá")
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
                    Text("Danh sách")
                        .font(.system(size: 32, weight: .bold))
                    Spacer()
                    Button {
                        name = ""
                        showsCreation = true
                    } label: {
                        Label("Danh sách mới", systemImage: "plus")
                    }
                    .controlSize(.large)
                }

                if catalog.cloudPlaylists.isEmpty && library.playlists.isEmpty {
                    ContentUnavailableView(
                        "Chưa có danh sách nào",
                        systemImage: "music.note.list",
                        description: Text("Tạo danh sách phát mới hoặc lưu từ Qishui Music.")
                    )
                    .padding(.top, 60)
                } else {
                    if !catalog.cloudPlaylists.isEmpty {
                        DesktopShelf(title: "Đồng bộ từ tài khoản Qishui") {
                            ForEach(catalog.cloudPlaylists) { pl in
                                DesktopMediaCard(
                                    title: pl.title,
                                    subtitle: pl.countTracks.map { "\($0) bài" },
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
                        DesktopShelf(title: "Danh sách trên máy Mac") {
                            ForEach(library.playlists) { list in
                                let firstTrack = library.firstTrack(in: list.id)
                                DesktopMediaCard(
                                    title: list.name,
                                    subtitle: "\(list.trackCount) bài",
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
        .navigationTitle("Danh sách")
        .sheet(isPresented: $showsCreation) {
            DesktopNameSheet(title: "Danh sách mới", placeholder: "Tên danh sách", name: $name) {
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
            eyebrow: "DANH SÁCH PHÁT QISHUI",
            title: info.title,
            authorLine: info.owner?.nickname ?? "汽水音乐",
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
            eyebrow: "ALBUM",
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
                tracks = resp.tracks ?? []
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
                    eyebrow: "NGHỆ SĨ",
                    title: info.name,
                    authorLine: info.countTracks.map { "\($0) bài hát" } ?? "Qishui Artist",
                    descriptionLine: info.briefIntro,
                    artworkURL: info.avatarURL,
                    tracks: tracks
                )

                Divider()

                if isLoading && tracks.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if !tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Bài hát nổi bật")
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
                    DesktopShelf(title: "Album & Đĩa đơn") {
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
            tracks = trk?.tracks ?? det?.hotTracks ?? []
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
            eyebrow: "DANH SÁCH TRÊN MÁY",
            title: playlist?.name ?? localized("Danh sách"),
            authorLine: "Qishui Mac",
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
                        "Chưa có bài hát",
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

                Text("\(tracks.count) bài hát")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button {
                        guard let first = tracks.first else { return }
                        player.play(first, in: tracks)
                    } label: {
                        Label("Phát", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
                    .disabled(tracks.isEmpty)

                    Button {
                        guard let first = tracks.first else { return }
                        player.setShuffled(true)
                        player.play(first, in: tracks)
                    } label: {
                        Label("Ngẫu nhiên", systemImage: "shuffle")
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
            Text(LocalizedStringKey(title))
                .font(.system(size: 15, weight: .semibold))
            TextField(LocalizedStringKey(placeholder), text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(commit)
            HStack {
                Button("Huỷ") { dismiss() }
                Button("Tạo", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

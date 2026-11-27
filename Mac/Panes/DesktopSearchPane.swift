import QishuiCore
import SwiftUI
import TelegramDesignSystem

/// Multi-scope Qishui Music Search Pane (`Sug` live autocomplete + `Search` across Tracks, Playlists, Albums, and Artists).
struct DesktopSearchPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    @State private var query = ""
    @State private var scope: QishuiSearchType = .track
    @State private var suggestions: [QishuiSugItem] = []
    @State private var tracks: [QishuiTrack] = []
    @State private var playlists: [QishuiPlaylist] = []
    @State private var albums: [QishuiAlbum] = []
    @State private var artists: [QishuiArtist] = []
    @State private var isSearching = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .firstTextBaseline) {
                    Text(query.trimmingCharacters(in: .whitespaces).isEmpty
                         ? localized("Tìm kiếm")
                         : localized("Kết quả cho “%@”", query))
                        .font(.system(size: 32, weight: .bold))
                        .lineLimit(1)

                    Spacer()

                    Picker("", selection: $scope) {
                        Text("Bài hát").tag(QishuiSearchType.track)
                        Text("Danh sách").tag(QishuiSearchType.playlist)
                        Text("Album").tag(QishuiSearchType.album)
                        Text("Nghệ sĩ").tag(QishuiSearchType.artist)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 340)
                }

                if !suggestions.isEmpty && !query.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestions.prefix(8)) { item in
                                Button {
                                    query = item.suggestion
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.system(size: 10.5))
                                        Text(item.suggestion)
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .background(Color.primary.opacity(0.07), in: .capsule)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    defaultFeedSection
                } else if isSearching && isCurrentScopeEmpty {
                    ProgressView("Đang tìm trên Qishui Music…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                } else {
                    resultsContent
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle(localized("Tìm kiếm"))
        .searchable(
            text: $query,
            placement: .toolbar,
            prompt: localized("Tìm bài hát, nghệ sĩ, album trên Qishui…")
        )
        .task(id: "\(query)|\(scope.rawValue)") {
            await runDebouncedSearch()
        }
    }

    private var isCurrentScopeEmpty: Bool {
        switch scope {
        case .track: tracks.isEmpty
        case .playlist: playlists.isEmpty
        case .album: albums.isEmpty
        case .artist: artists.isEmpty
        }
    }

    @ViewBuilder private var defaultFeedSection: some View {
        let pool = DesktopPanes.all(model)
        if pool.isEmpty {
            ContentUnavailableView(
                "Tìm kiếm Qishui Music",
                systemImage: "magnifyingglass",
                description: Text("Nhập tên bài hát, ca sĩ hoặc lời bài hát để tìm trực tiếp từ kho nhạc Qishui.")
            )
            .padding(.top, 50)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Đề xuất cho bạn")
                    .font(.system(size: 17, weight: .bold))

                LazyVStack(spacing: 2) {
                    ForEach(Array(pool.prefix(40).enumerated()), id: \.element.uniqueId) { idx, item in
                        DesktopTrackRow(
                            track: item,
                            index: idx,
                            tracks: pool,
                            showsArtwork: true
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder private var resultsContent: some View {
        switch scope {
        case .track:
            if tracks.isEmpty {
                emptyResultView
            } else {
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
        case .playlist:
            if playlists.isEmpty {
                emptyResultView
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)], spacing: 20) {
                    ForEach(playlists) { pl in
                        DesktopMediaCard(
                            title: pl.title,
                            subtitle: pl.countTracks.map { "\($0) bài" },
                            artwork: .url(pl.coverURL)
                        ) {
                            model.ui.navigate(to: .cloudPlaylist(pl))
                        }
                    }
                }
            }
        case .album:
            if albums.isEmpty {
                emptyResultView
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)], spacing: 20) {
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
        case .artist:
            if artists.isEmpty {
                emptyResultView
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)], spacing: 20) {
                    ForEach(artists) { art in
                        DesktopMediaCard(
                            title: art.name,
                            subtitle: art.countTracks.map { "\($0) bài hát" },
                            artwork: .url(art.avatarURL),
                            isCircular: true
                        ) {
                            model.ui.navigate(to: .artist(art))
                        }
                    }
                }
            }
        }
    }

    private var emptyResultView: some View {
        ContentUnavailableView.search(text: query)
            .padding(.top, 50)
    }

    private func runDebouncedSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            suggestions = []
            tracks = []
            playlists = []
            albums = []
            artists = []
            return
        }

        try? await Task.sleep(for: .milliseconds(260))
        guard !Task.isCancelled else { return }

        isSearching = true
        defer { isSearching = false }

        async let sugTask = try? catalog.searchService.suggest(query: trimmed)
        async let searchTask = try? catalog.searchService.search(query: trimmed, type: scope)
        let (sugs, resp) = await (sugTask, searchTask)
        guard !Task.isCancelled else { return }

        suggestions = sugs ?? []
        if let resp {
            switch scope {
            case .track:
                tracks = resp.tracks
                library.upsertQishuiTracks(resp.tracks)
            case .playlist:
                playlists = resp.playlists
            case .album:
                albums = resp.albums
            case .artist:
                artists = resp.artists
            }
        }
    }
}

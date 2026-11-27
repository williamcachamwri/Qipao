import QishuiCore
import SwiftUI
import TelegramDesignSystem

/// Multi-scope Qishui Music Search Pane (`综合` / `单曲` / `歌单` / `专辑` / `歌手` + live `Sug` autocomplete).
/// Uses an inline search field and underline tab strip below the window drag area so every tab responds reliably
/// both before and after typing a query.
struct DesktopSearchPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @FocusState private var isSearchFieldFocused: Bool
    @State private var query = ""
    @State private var scope: QishuiSearchType = .all
    @State private var suggestions: [QishuiSugItem] = []

    @State private var tracks: [QishuiTrack] = []
    @State private var playlists: [QishuiPlaylist] = []
    @State private var albums: [QishuiAlbum] = []
    @State private var artists: [QishuiArtist] = []
    @State private var nextCursor: String?
    @State private var hasMore = false
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var activeSearchSessionID = UUID().uuidString

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerAndSearchBar

                scopeTabStrip

                if !suggestions.isEmpty && !trimmedQuery.isEmpty {
                    suggestionStrip
                }

                if trimmedQuery.isEmpty {
                    discoveryByScopeContent
                } else if isSearching && isCurrentScopeEmpty {
                    ProgressView("正在搜索…")
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                } else {
                    resultsContent
                }
            }
            .padding(.horizontal, 34)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .navigationTitle("搜索")
        .onAppear {
            DispatchQueue.main.async {
                isSearchFieldFocused = true
            }
        }
        .task(id: "\(trimmedQuery)|\(scope.rawValue)") {
            await runDebouncedSearch()
        }
    }

    // MARK: - Inline Search Field & Scope Tabs

    private var headerAndSearchBar: some View {
        HStack(alignment: .center, spacing: 16) {
            Text("搜索")
                .font(.system(size: 28, weight: .bold))

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("搜索歌曲、歌手、专辑、歌单", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($isSearchFieldFocused)
                    .onSubmit {
                        activeSearchSessionID = UUID().uuidString
                        Task { await performImmediateSearch() }
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                        suggestions = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("清空搜索词")
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: 420, minHeight: 34, maxHeight: 34)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSearchFieldFocused ? MusicTint.accent.opacity(0.55) : Color.primary.opacity(0.08),
                        lineWidth: isSearchFieldFocused ? 1 : 0.5
                    )
            }

            Spacer(minLength: 0)
        }
    }

    private var scopeTabStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 24) {
                ForEach(QishuiSearchType.allCases) { tab in
                    let isSelected = scope == tab
                    Button {
                        guard scope != tab else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            scope = tab
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Text(tab.displayTitle)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color.primary : Color.secondary)

                            Capsule()
                                .fill(isSelected ? MusicTint.accent : Color.clear)
                                .frame(width: 20, height: 2.5)
                        }
                        .padding(.top, 4)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }

            Divider()
                .opacity(0.6)
        }
    }

    private var suggestionStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions.prefix(8)) { item in
                    Button {
                        query = item.suggestion
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Text(item.suggestion)
                                .font(.system(size: 12))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.055), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Empty-Query Discovery per Tab (Every Tab Works Immediately)

    private var browsePlaylists: [QishuiPlaylist] {
        var seen = Set<String>()
        var out: [QishuiPlaylist] = []
        for pl in catalog.discoverPlaylists + catalog.cloudPlaylists + catalog.mixedCollections.compactMap(\.playlist) {
            if !pl.id.isEmpty, seen.insert(pl.id).inserted {
                out.append(pl)
            }
        }
        return out
    }

    private var browseAlbums: [QishuiAlbum] {
        var seen = Set<String>()
        var out: [QishuiAlbum] = []
        for alb in catalog.mixedCollections.compactMap(\.album) {
            if !alb.id.isEmpty, seen.insert(alb.id).inserted {
                out.append(alb)
            }
        }
        let allQTracks = catalog.feedTracks + catalog.likedTracks + catalog.cloudRecentTracks + catalog.chartSections.flatMap(\.tracks)
        for tr in allQTracks {
            if let alb = tr.album, !alb.id.isEmpty, !alb.name.isEmpty, seen.insert(alb.id).inserted {
                var enriched = alb
                if (enriched.artists ?? []).isEmpty {
                    enriched.artists = tr.artists
                }
                out.append(enriched)
            }
        }
        return out
    }

    private var browseArtists: [QishuiArtist] {
        var seen = Set<String>()
        var out: [QishuiArtist] = []
        let allQTracks = catalog.feedTracks + catalog.likedTracks + catalog.cloudRecentTracks + catalog.chartSections.flatMap(\.tracks)
        for tr in allQTracks {
            for art in tr.artists ?? [] where !art.id.isEmpty && !art.name.isEmpty {
                if seen.insert(art.id).inserted {
                    out.append(art)
                }
            }
        }
        return out
    }

    @ViewBuilder private var discoveryByScopeContent: some View {
        let pool = DesktopPanes.all(model)
        switch scope {
        case .all:
            VStack(alignment: .leading, spacing: 28) {
                if !pool.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("大家都在听")
                                .font(.system(size: 16, weight: .semibold))
                            Spacer()
                            Button("查看全部") { scope = .track }
                                .buttonStyle(.link)
                                .controlSize(.small)
                        }
                        LazyVStack(spacing: 2) {
                            ForEach(Array(pool.prefix(8).enumerated()), id: \.element.uniqueId) { idx, item in
                                DesktopTrackRow(track: item, index: idx, tracks: pool, showsArtwork: true)
                            }
                        }
                    }
                }

                if !browsePlaylists.isEmpty {
                    DesktopShelf(
                        title: "热门歌单",
                        showsSeeAll: browsePlaylists.count > 6,
                        seeAll: { scope = .playlist }
                    ) {
                        ForEach(browsePlaylists.prefix(6)) { pl in
                            playlistCard(pl)
                        }
                    }
                }

                if !browseArtists.isEmpty {
                    DesktopShelf(
                        title: "热门音乐人",
                        showsSeeAll: browseArtists.count > 6,
                        seeAll: { scope = .artist }
                    ) {
                        ForEach(browseArtists.prefix(6)) { art in
                            artistCard(art)
                        }
                    }
                }
            }

        case .track:
            if pool.isEmpty {
                ContentUnavailableView("暂无推荐单曲", systemImage: "music.note")
                    .padding(.top, 50)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("热门单曲")
                        .font(.system(size: 16, weight: .semibold))
                    LazyVStack(spacing: 2) {
                        ForEach(Array(pool.prefix(40).enumerated()), id: \.element.uniqueId) { idx, item in
                            DesktopTrackRow(track: item, index: idx, tracks: pool, showsArtwork: true)
                        }
                    }
                }
            }

        case .playlist:
            if browsePlaylists.isEmpty {
                ContentUnavailableView("暂无推荐歌单", systemImage: "music.note.list")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: "推荐歌单") {
                    ForEach(browsePlaylists) { pl in
                        playlistCard(pl)
                    }
                }
            }

        case .album:
            if browseAlbums.isEmpty {
                ContentUnavailableView("暂无推荐专辑", systemImage: "square.stack")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: "热门专辑") {
                    ForEach(browseAlbums.prefix(24)) { alb in
                        albumCard(alb)
                    }
                }
            }

        case .artist:
            if browseArtists.isEmpty {
                ContentUnavailableView("暂无推荐音乐人", systemImage: "music.mic")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: "热门音乐人") {
                    ForEach(browseArtists.prefix(24)) { art in
                        artistCard(art)
                    }
                }
            }
        }
    }

    // MARK: - Live Search Results

    private var isCurrentScopeEmpty: Bool {
        switch scope {
        case .all:
            tracks.isEmpty && playlists.isEmpty && albums.isEmpty && artists.isEmpty
        case .track:
            tracks.isEmpty
        case .playlist:
            playlists.isEmpty
        case .album:
            albums.isEmpty
        case .artist:
            artists.isEmpty
        }
    }

    @ViewBuilder private var resultsContent: some View {
        switch scope {
        case .all:
            if isCurrentScopeEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    if !artists.isEmpty {
                        DesktopShelf(
                            title: "歌手",
                            showsSeeAll: true,
                            seeAll: { scope = .artist }
                        ) {
                            ForEach(artists.prefix(6)) { art in
                                artistCard(art)
                            }
                        }
                    }

                    if !tracks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("单曲")
                                    .font(.system(size: 16, weight: .semibold))
                                Spacer()
                                Button("查看全部") { scope = .track }
                                    .buttonStyle(.link)
                                    .controlSize(.small)
                            }
                            LazyVStack(spacing: 2) {
                                ForEach(Array(tracks.prefix(10).enumerated()), id: \.element.id) { idx, track in
                                    DesktopTrackRow(track: track, index: idx, tracks: tracks, showsArtwork: true)
                                }
                            }
                        }
                    }

                    if !playlists.isEmpty {
                        DesktopShelf(
                            title: "歌单",
                            showsSeeAll: true,
                            seeAll: { scope = .playlist }
                        ) {
                            ForEach(playlists.prefix(6)) { pl in
                                playlistCard(pl)
                            }
                        }
                    }

                    if !albums.isEmpty {
                        DesktopShelf(
                            title: "专辑",
                            showsSeeAll: true,
                            seeAll: { scope = .album }
                        ) {
                            ForEach(albums.prefix(6)) { alb in
                                albumCard(alb)
                            }
                        }
                    }
                }
            }

        case .track:
            if tracks.isEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                            DesktopTrackRow(track: track, index: idx, tracks: tracks, showsArtwork: true)
                        }
                    }
                    loadMoreFooter
                }
            }

        case .playlist:
            if playlists.isEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)], spacing: 20) {
                        ForEach(playlists) { pl in
                            playlistCard(pl)
                        }
                    }
                    loadMoreFooter
                }
            }

        case .album:
            if albums.isEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)], spacing: 20) {
                        ForEach(albums) { alb in
                            albumCard(alb)
                        }
                    }
                    loadMoreFooter
                }
            }

        case .artist:
            if artists.isEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)], spacing: 20) {
                        ForEach(artists) { art in
                            artistCard(art)
                        }
                    }
                    loadMoreFooter
                }
            }
        }
    }

    @ViewBuilder private var loadMoreFooter: some View {
        if hasMore, nextCursor != nil {
            HStack {
                Spacer()
                Button {
                    Task { await loadMoreResults() }
                } label: {
                    if isLoadingMore {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("加载更多")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingMore)
                Spacer()
            }
            .padding(.top, 8)
        }
    }

    private func playlistCard(_ pl: QishuiPlaylist) -> some View {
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

    private func albumCard(_ alb: QishuiAlbum) -> some View {
        DesktopMediaCard(
            title: alb.name,
            subtitle: alb.artistDisplayName,
            artwork: .url(alb.coverURL)
        ) {
            model.ui.navigate(to: .album(alb))
        }
    }

    private func artistCard(_ art: QishuiArtist) -> some View {
        DesktopMediaCard(
            title: art.name,
            subtitle: art.countTracks.map { "\($0) 首单曲" },
            artwork: .url(art.avatarURL),
            isCircular: true
        ) {
            model.ui.navigate(to: .artist(art))
        }
    }

    private var emptyResultView: some View {
        ContentUnavailableView.search(text: trimmedQuery)
            .padding(.top, 50)
    }

    // MARK: - Search Execution

    private func runDebouncedSearch() async {
        let currentQuery = trimmedQuery
        guard !currentQuery.isEmpty else {
            suggestions = []
            tracks = []
            playlists = []
            albums = []
            artists = []
            nextCursor = nil
            hasMore = false
            return
        }

        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }
        await performImmediateSearch()
    }

    private func performImmediateSearch() async {
        let currentQuery = trimmedQuery
        guard !currentQuery.isEmpty else { return }

        isSearching = true
        defer { isSearching = false }

        async let sugTask = try? catalog.searchService.suggest(query: currentQuery)
        async let searchTask = try? catalog.searchService.search(
            query: currentQuery,
            type: scope,
            cursor: "0",
            searchID: activeSearchSessionID
        )
        let (sugs, resp) = await (sugTask, searchTask)
        guard !Task.isCancelled else { return }

        suggestions = sugs ?? []
        guard let resp else { return }

        nextCursor = resp.nextCursor
        hasMore = resp.hasMore

        switch scope {
        case .all:
            tracks = resp.tracks
            playlists = resp.playlists
            albums = resp.albums
            artists = resp.artists
            if !resp.tracks.isEmpty {
                library.upsertQishuiTracks(resp.tracks)
            }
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

    private func loadMoreResults() async {
        guard !isLoadingMore, let cursor = nextCursor, !cursor.isEmpty else { return }
        let currentQuery = trimmedQuery
        guard !currentQuery.isEmpty else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        guard let resp = try? await catalog.searchService.search(
            query: currentQuery,
            type: scope,
            cursor: cursor,
            searchID: activeSearchSessionID
        ) else { return }

        nextCursor = resp.nextCursor
        hasMore = resp.hasMore

        switch scope {
        case .all:
            break
        case .track:
            let existing = Set(tracks.map(\.id))
            let added = resp.tracks.filter { !existing.contains($0.id) }
            tracks.append(contentsOf: added)
            library.upsertQishuiTracks(added)
        case .playlist:
            let existing = Set(playlists.map(\.id))
            playlists.append(contentsOf: resp.playlists.filter { !existing.contains($0.id) })
        case .album:
            let existing = Set(albums.map(\.id))
            albums.append(contentsOf: resp.albums.filter { !existing.contains($0.id) })
        case .artist:
            let existing = Set(artists.map(\.id))
            artists.append(contentsOf: resp.artists.filter { !existing.contains($0.id) })
        }
    }
}

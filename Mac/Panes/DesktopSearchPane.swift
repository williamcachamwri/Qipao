import QishuiCore
import Support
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
    @State private var recentQueries: [String] = Self.loadHistory()
    @State private var hoveredHistoryItem: String?

    private static let historyDefaultsKey = "qishui.search.history"
    private static let maxHistoryItems = 12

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
        let _ = AppLocalization.shared.language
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
                    ProgressView(tr("正在搜索…"))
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
        .navigationTitle(Text(tr("搜索")))
        .onAppear {
            recentQueries = Self.loadHistory()
            DispatchQueue.main.async {
                isSearchFieldFocused = true
            }
        }
        .task(id: trimmedQuery) {
            await runFastSuggestionLookup()
        }
        .task(id: "\(trimmedQuery)|\(scope.rawValue)") {
            await runDebouncedSearch()
        }
    }

    // MARK: - Inline Search Field & Scope Tabs

    private var headerAndSearchBar: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(tr("搜索"))
                .font(.system(size: 28, weight: .bold))

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(tr("搜索歌曲、歌手、专辑、歌单"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($isSearchFieldFocused)
                    .onSubmit {
                        recordHistory(trimmedQuery)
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
                    .help(tr("清空搜索词"))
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

            Button {
                model.ui.showsSongRecognizerSheet = true
            } label: {
                Label(tr("听歌识曲"), systemImage: "waveform.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)

            Button {
                model.ui.showsAIAssistantSheet = true
            } label: {
                Label(tr("AI 找歌"), systemImage: "waveform.and.magnifyingglass")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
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
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("搜索建议"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.tertiary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions.prefix(10)) { item in
                        Button {
                            applySuggestedItem(item)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: Self.sugSymbol(for: item.contentType))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(MusicTint.accent)

                                Text(item.suggestion)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)

                                if let badge = Self.sugBadge(for: item.contentType) {
                                    Text(badge)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 3.5, style: .continuous))
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(Color.primary.opacity(0.055), in: .capsule)
                            .overlay {
                                Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var recentSearchHistorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("搜索历史"))
                    .font(.system(size: 15, weight: .semibold))

                Spacer()

                Button(tr("清空")) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        clearHistory()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(recentQueries, id: \.self) { term in
                        HStack(spacing: 5) {
                            Button {
                                query = term
                                recordHistory(term)
                                activeSearchSessionID = UUID().uuidString
                                Task { await performImmediateSearch() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                    Text(term)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)

                            if hoveredHistoryItem == term {
                                Button {
                                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                                        removeHistory(term)
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help(tr("移除此条记录"))
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(Color.primary.opacity(0.055), in: .capsule)
                        .onHover { hovering in
                            hoveredHistoryItem = hovering ? term : (hoveredHistoryItem == term ? nil : hoveredHistoryItem)
                        }
                    }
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
                if !recentQueries.isEmpty {
                    recentSearchHistorySection
                }

                if !pool.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(tr("大家都在听"))
                                .font(.system(size: 16, weight: .semibold))
                            Spacer()
                            Button(tr("查看全部")) { scope = .track }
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
                        title: tr("热门歌单"),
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
                        title: tr("热门音乐人"),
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
                ContentUnavailableView(tr("暂无推荐单曲"), systemImage: "music.note")
                    .padding(.top, 50)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("热门单曲"))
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
                ContentUnavailableView(tr("暂无推荐歌单"), systemImage: "music.note.list")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: tr("推荐歌单")) {
                    ForEach(browsePlaylists) { pl in
                        playlistCard(pl)
                    }
                }
            }

        case .album:
            if browseAlbums.isEmpty {
                ContentUnavailableView(tr("暂无推荐专辑"), systemImage: "square.stack")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: tr("热门专辑")) {
                    ForEach(browseAlbums.prefix(24)) { alb in
                        albumCard(alb)
                    }
                }
            }

        case .artist:
            if browseArtists.isEmpty {
                ContentUnavailableView(tr("暂无推荐音乐人"), systemImage: "music.mic")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: tr("热门音乐人")) {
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
                            title: tr("歌手"),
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
                                Text(tr("单曲"))
                                    .font(.system(size: 16, weight: .semibold))
                                Spacer()
                                Button(tr("查看全部")) { scope = .track }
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
                            title: tr("歌单"),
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
                            title: tr("专辑"),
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
                        Text(tr("加载更多"))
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
            title: pl.localizedTitle,
            subtitle: pl.countTracks.map { tr("\($0) 首") },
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
            subtitle: art.countTracks.map { tr("\($0) 首单曲") },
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

    // MARK: - Search Execution & History

    private func runFastSuggestionLookup() async {
        let currentQuery = trimmedQuery
        guard !currentQuery.isEmpty else {
            suggestions = []
            return
        }
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled else { return }
        if let sugs = try? await catalog.searchService.suggest(query: currentQuery), !Task.isCancelled {
            suggestions = sugs
        }
    }

    private func applySuggestedItem(_ item: QishuiSugItem) {
        if let ct = item.contentType?.lowercased() {
            if ct.contains("artist") { scope = .artist }
            else if ct.contains("album") { scope = .album }
            else if ct.contains("playlist") { scope = .playlist }
            else if ct.contains("track") || ct.contains("song") { scope = .track }
        }
        query = item.suggestion
        recordHistory(item.suggestion)
        activeSearchSessionID = UUID().uuidString
        Task { await performImmediateSearch() }
    }

    private static func sugSymbol(for contentType: String?) -> String {
        guard let ct = contentType?.lowercased() else { return "magnifyingglass" }
        if ct.contains("artist") { return "music.mic" }
        if ct.contains("album") { return "square.stack" }
        if ct.contains("playlist") { return "music.note.list" }
        if ct.contains("track") || ct.contains("song") { return "music.note" }
        return "magnifyingglass"
    }

    private static func sugBadge(for contentType: String?) -> String? {
        guard let ct = contentType?.lowercased() else { return nil }
        if ct.contains("artist") { return tr("歌手") }
        if ct.contains("album") { return tr("专辑") }
        if ct.contains("playlist") { return tr("歌单") }
        if ct.contains("track") || ct.contains("song") { return tr("单曲") }
        return nil
    }

    private static func loadHistory() -> [String] {
        UserDefaults.standard.stringArray(forKey: historyDefaultsKey) ?? []
    }

    private func recordHistory(_ raw: String) {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        var updated = recentQueries.filter { $0.caseInsensitiveCompare(term) != .orderedSame }
        updated.insert(term, at: 0)
        if updated.count > Self.maxHistoryItems {
            updated = Array(updated.prefix(Self.maxHistoryItems))
        }
        recentQueries = updated
        UserDefaults.standard.set(updated, forKey: Self.historyDefaultsKey)
    }

    private func removeHistory(_ term: String) {
        recentQueries.removeAll { $0 == term }
        UserDefaults.standard.set(recentQueries, forKey: Self.historyDefaultsKey)
    }

    private func clearHistory() {
        recentQueries = []
        UserDefaults.standard.removeObject(forKey: Self.historyDefaultsKey)
    }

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

        try? await Task.sleep(for: .milliseconds(260))
        guard !Task.isCancelled else { return }
        recordHistory(currentQuery)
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

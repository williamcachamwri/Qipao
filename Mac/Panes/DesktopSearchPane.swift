import QipaoCore
import Support
import SwiftUI
import QipaoDesignSystem

/// 多维度综合搜索面板（支持综合、单曲、歌单、专辑、歌手、话题与实时联想）。
struct DesktopSearchPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var searchScopeNamespace
    @FocusState private var isSearchFieldFocused: Bool
    @State private var query = ""
    @State private var scope: QipaoSearchType = .all
    @State private var suggestions: [QipaoSugItem] = []
    @State private var recentQueries: [String] = Self.loadHistory()

    private static let historyDefaultsKey = "qipao.search.history"
    private static let maxHistoryItems = 12

    @State private var tracks: [QipaoTrack] = []
    @State private var playlists: [QipaoPlaylist] = []
    @State private var albums: [QipaoAlbum] = []
    @State private var artists: [QipaoArtist] = []
    @State private var hashtags: [QipaoHashtagSearchResult] = []
    @State private var nextCursor: String?
    @State private var hasMore = false
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var activeSearchSessionID = UUID().uuidString

    @State private var cachedPool: [any Playable] = []
    @State private var cachedBrowsePlaylists: [QipaoPlaylist] = []
    @State private var cachedBrowseAlbums: [QipaoAlbum] = []
    @State private var cachedBrowseArtists: [QipaoArtist] = []
    @State private var cachedBrowseHashtags: [QipaoHashtagSearchResult] = []

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var discoveryFingerprint: String {
        "\(catalog.feedTracks.count)|\(catalog.likedTracks.count)|\(catalog.cloudRecentTracks.count)|\(catalog.discoverPlaylists.count)|\(catalog.cloudPlaylists.count)|\(catalog.mixedCollections.count)|\(catalog.recommendedHashtags.count)|\(catalog.listenDouyinTracks.count)|\(catalog.videoFeedTracks.count)|\(library.favorites.count)|\(library.recentlyPlayed.count)"
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        searchScrollContainer
            .navigationTitle(Text(tr("搜索")))
            .onAppear {
                recentQueries = Self.loadHistory()
                rebuildDiscoveryCaches()
                DispatchQueue.main.async {
                    isSearchFieldFocused = true
                }
                if catalog.recommendedHashtags.isEmpty {
                    Task {
                        await catalog.ensureRecommendedHashtagsLoaded()
                    }
                }
            }
            .onChange(of: discoveryFingerprint) { _, _ in
                if trimmedQuery.isEmpty {
                    rebuildDiscoveryCaches()
                }
            }
            .onChange(of: trimmedQuery) { _, nextTrimmed in
                if nextTrimmed.isEmpty {
                    rebuildDiscoveryCaches()
                }
            }
            .task(id: trimmedQuery) {
                await runFastSuggestionLookup()
            }
            .task(id: "\(trimmedQuery)|\(scope.rawValue)") {
                await runDebouncedSearch()
            }
    }

    @ViewBuilder
    private var searchScrollContainer: some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerAndSearchBar

                scopeChipStrip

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
            .padding(.bottom, 88)
        }

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            scroll.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            scroll
        }
        #else
        scroll
        #endif
    }

    // MARK: - 顶部胶囊搜索框与识曲/AI快捷入口

    private var headerAndSearchBar: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(tr("搜索"))
                .font(.system(size: 28, weight: .bold))
                .kerning(-0.5)

            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isSearchFieldFocused ? MusicTint.accent : .secondary)

                TextField(tr("搜索歌曲、歌手、专辑、歌单、#话题"), text: $query)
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
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            query = ""
                            suggestions = []
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 20))
                    .help(tr("清空搜索词"))
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: 460, minHeight: 38, maxHeight: 38)
            .surfaceLiquidGlass(in: Capsule(), shadowRadius: 7, shadowY: 3)
            .overlay {
                if isSearchFieldFocused {
                    Capsule()
                        .strokeBorder(MusicTint.accent.opacity(0.55), lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
            }

            Spacer(minLength: 0)

            SurfaceGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        model.ui.showsSongRecognizerSheet = true
                    } label: {
                        Label(tr("听歌识曲"), systemImage: "waveform.circle")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 13, verticalPadding: 6.5, minHeight: 34))

                    Button {
                        model.ui.showsAIAssistantSheet = true
                    } label: {
                        Label(tr("AI 找歌"), systemImage: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .buttonStyle(
                        SurfaceGlassPillButtonStyle(
                            prominent: true,
                            tint: MusicTint.accent,
                            horizontalPadding: 14,
                            verticalPadding: 6.5,
                            minHeight: 34
                        )
                    )
                }
            }
        }
    }

    private var scopeChipStrip: some View {
        SurfaceGlassContainer(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(QipaoSearchType.allCases) { tab in
                        let isSelected = scope == tab
                        Button {
                            guard scope != tab else { return }
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.08)) {
                                scope = tab
                            }
                        } label: {
                            HStack(spacing: 5.5) {
                                Image(systemName: Self.scopeSymbol(for: tab))
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tab.displayTitle)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            }
                            .matchedGeometryEffect(
                                id: tab.rawValue,
                                in: searchScopeNamespace,
                                isSource: false
                            )
                        }
                        .buttonStyle(
                            SurfaceGlassChipButtonStyle(
                                isSelected: isSelected,
                                tint: MusicTint.accent,
                                horizontalPadding: 14,
                                verticalPadding: 6.5
                            )
                        )
                    }
                }
                .padding(.horizontal, 34)
                .padding(.vertical, 3)
            }
            .padding(.horizontal, -34)
        }
    }

    private static func scopeSymbol(for tab: QipaoSearchType) -> String {
        switch tab {
        case .all: return "sparkle.magnifyingglass"
        case .track: return "music.note"
        case .playlist: return "music.note.list"
        case .album: return "square.stack"
        case .artist: return "music.mic"
        case .hashtag: return "number"
        }
    }

    private var suggestionStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("搜索建议"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.tertiary)

            SurfaceGlassContainer(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions.prefix(10)) { item in
                            Button {
                                applySuggestedItem(item)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: Self.sugSymbol(for: item.contentType))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(MusicTint.accent)

                                    Text(item.suggestion)
                                        .font(.system(size: 12.5, weight: .medium))

                                    if let badge = Self.sugBadge(for: item.contentType) {
                                        Text(badge)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.primary.opacity(0.07), in: .capsule)
                                    }
                                }
                            }
                            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 12, verticalPadding: 5.5))
                        }
                    }
                    .padding(.horizontal, 34)
                    .padding(.vertical, 3)
                }
                .padding(.horizontal, -34)
            }
        }
    }

    private var recentSearchHistorySection: some View {
        SearchHistoryChipSection(
            recentQueries: recentQueries,
            reduceMotion: reduceMotion,
            onSelectTerm: { term in
                query = term
                recordHistory(term)
                activeSearchSessionID = UUID().uuidString
                Task { await performImmediateSearch() }
            },
            onRemoveTerm: { term in
                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.0)) {
                    removeHistory(term)
                }
            },
            onClearAll: {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                    clearHistory()
                }
            }
        )
    }

    // MARK: - 空搜索词状态下的分栏探索内容

    private func rebuildDiscoveryCaches() {
        cachedPool = DesktopPanes.all(model)

        var seenPlaylists = Set<String>()
        var outPlaylists: [QipaoPlaylist] = []
        let combinedPlaylists = catalog.discoverPlaylists + catalog.cloudPlaylists + catalog.mixedCollections.compactMap(\.playlist)
        for pl in combinedPlaylists {
            if !pl.id.isEmpty, seenPlaylists.insert(pl.id).inserted {
                outPlaylists.append(pl)
            }
        }
        cachedBrowsePlaylists = outPlaylists

        var seenAlbums = Set<String>()
        var outAlbums: [QipaoAlbum] = []
        for alb in catalog.mixedCollections.compactMap(\.album) {
            if !alb.id.isEmpty, seenAlbums.insert(alb.id).inserted {
                outAlbums.append(alb)
            }
        }
        // 探索区仅展示前 24 个专辑与歌手，截断 2,600+ 红心全量扫描
        var allQTracks: [QipaoTrack] = []
        allQTracks.reserveCapacity(320)
        allQTracks.append(contentsOf: catalog.feedTracks)
        allQTracks.append(contentsOf: catalog.likedTracks.prefix(200))
        allQTracks.append(contentsOf: catalog.cloudRecentTracks.prefix(120))
        for section in catalog.chartSections {
            allQTracks.append(contentsOf: section.tracks.prefix(40))
        }
        for trk in allQTracks {
            if outAlbums.count >= 48 { break }
            if let alb = trk.album, !alb.id.isEmpty, !alb.name.isEmpty, seenAlbums.insert(alb.id).inserted {
                var enriched = alb
                if (enriched.artists ?? []).isEmpty {
                    enriched.artists = trk.artists
                }
                outAlbums.append(enriched)
            }
        }
        cachedBrowseAlbums = outAlbums

        var seenArtists = Set<String>()
        var outArtists: [QipaoArtist] = []
        for trk in allQTracks {
            if outArtists.count >= 48 { break }
            for art in trk.artists ?? [] where !art.id.isEmpty && !art.name.isEmpty {
                if seenArtists.insert(art.id).inserted {
                    outArtists.append(art)
                    if outArtists.count >= 48 { break }
                }
            }
        }
        cachedBrowseArtists = outArtists

        var seenTags = Set<String>()
        var outTags: [QipaoHashtagSearchResult] = []
        for info in catalog.recommendedHashtags where !info.text.isEmpty {
            let clean = QipaoSearchService.cleanHashtagToken(info.text)
            guard !clean.isEmpty, seenTags.insert(clean.lowercased()).inserted else { continue }
            outTags.append(
                QipaoHashtagSearchResult(
                    hashtagID: info.id,
                    cleanTitle: clean,
                    subtitle: info.description ?? info.prompt,
                    viewCount: info.viewCount ?? 0,
                    actCount: info.actCount ?? 0,
                    isOfficialTopic: true
                )
            )
        }
        let videoPool = catalog.listenDouyinTracks + catalog.videoFeedTracks + catalog.feedTracks
        for v in videoPool {
            for rawTag in v.extractedHashtags {
                let clean = QipaoSearchService.cleanHashtagToken(rawTag)
                guard !clean.isEmpty, seenTags.insert(clean.lowercased()).inserted else { continue }
                outTags.append(
                    QipaoHashtagSearchResult(
                        hashtagID: nil,
                        cleanTitle: clean,
                        subtitle: v.name,
                        coverURL: v.coverURL(sidePixels: 320),
                        matchCount: 1,
                        isOfficialTopic: false
                    )
                )
                if outTags.count >= 30 { break }
            }
            if outTags.count >= 30 { break }
        }
        cachedBrowseHashtags = outTags
    }

    private func seeAllHeaderButton(title: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center) {
            Button(action: action) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(MusicTint.accent)
                }
            }
            .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 8, showsHoverSurface: false))

            Spacer()

            Button(action: action) {
                HStack(spacing: 3.5) {
                    Text(tr("查看全部"))
                        .font(.system(size: 11.5, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)
                }
            }
            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 10, verticalPadding: 4))
        }
    }

    @ViewBuilder private var discoveryByScopeContent: some View {
        let pool = cachedPool
        switch scope {
        case .all:
            VStack(alignment: .leading, spacing: 28) {
                if !recentQueries.isEmpty {
                    recentSearchHistorySection
                }

                if !cachedBrowseHashtags.isEmpty {
                    trendingHashtagsStrip(Array(cachedBrowseHashtags.prefix(12)))
                }

                if !pool.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        seeAllHeaderButton(title: tr("大家都在听")) {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                                scope = .track
                            }
                        }

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(minimum: 260), spacing: 24),
                                GridItem(.flexible(minimum: 260), spacing: 24)
                            ],
                            spacing: 4
                        ) {
                            ForEach(Array(pool.prefix(10).enumerated()), id: \.element.uniqueId) { idx, item in
                                DesktopTrackRow(track: item, index: idx, tracks: pool, showsArtwork: true)
                            }
                        }
                    }
                }

                if !cachedBrowsePlaylists.isEmpty {
                    DesktopShelf(
                        title: tr("热门歌单"),
                        showsSeeAll: cachedBrowsePlaylists.count > 6,
                        seeAll: { scope = .playlist }
                    ) {
                        ForEach(cachedBrowsePlaylists.prefix(6)) { pl in
                            playlistCard(pl)
                        }
                    }
                }

                if !cachedBrowseArtists.isEmpty {
                    DesktopShelf(
                        title: tr("热门音乐人"),
                        showsSeeAll: cachedBrowseArtists.count > 6,
                        seeAll: { scope = .artist }
                    ) {
                        ForEach(cachedBrowseArtists.prefix(6)) { art in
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
                        .font(.system(size: 18, weight: .bold))
                    LazyVStack(spacing: 2) {
                        ForEach(Array(pool.prefix(40).enumerated()), id: \.element.uniqueId) { idx, item in
                            DesktopTrackRow(track: item, index: idx, tracks: pool, showsArtwork: true)
                        }
                    }
                }
            }

        case .playlist:
            if cachedBrowsePlaylists.isEmpty {
                ContentUnavailableView(tr("暂无推荐歌单"), systemImage: "music.note.list")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: tr("推荐歌单")) {
                    ForEach(cachedBrowsePlaylists) { pl in
                        playlistCard(pl)
                    }
                }
            }

        case .album:
            if cachedBrowseAlbums.isEmpty {
                ContentUnavailableView(tr("暂无推荐专辑"), systemImage: "square.stack")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: tr("热门专辑")) {
                    ForEach(cachedBrowseAlbums.prefix(24)) { alb in
                        albumCard(alb)
                    }
                }
            }

        case .artist:
            if cachedBrowseArtists.isEmpty {
                ContentUnavailableView(tr("暂无推荐音乐人"), systemImage: "music.mic")
                    .padding(.top, 50)
            } else {
                DesktopShelf(title: tr("热门音乐人")) {
                    ForEach(cachedBrowseArtists.prefix(24)) { art in
                        artistCard(art)
                    }
                }
            }

        case .hashtag:
            if cachedBrowseHashtags.isEmpty {
                ContentUnavailableView(tr("暂无相关话题内容"), systemImage: "number")
                    .padding(.top, 50)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("热门话题"))
                        .font(.system(size: 18, weight: .bold))

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 14)],
                        alignment: .leading,
                        spacing: 14
                    ) {
                        ForEach(cachedBrowseHashtags) { item in
                            hashtagResultCard(item)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 实时搜索结果列表

    private var isCurrentScopeEmpty: Bool {
        switch scope {
        case .all:
            tracks.isEmpty && playlists.isEmpty && albums.isEmpty && artists.isEmpty && hashtags.isEmpty
        case .track:
            tracks.isEmpty
        case .playlist:
            playlists.isEmpty
        case .album:
            albums.isEmpty
        case .artist:
            artists.isEmpty
        case .hashtag:
            hashtags.isEmpty && tracks.isEmpty && playlists.isEmpty
        }
    }

    @ViewBuilder private var resultsContent: some View {
        switch scope {
        case .all:
            if isCurrentScopeEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    if !hashtags.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            seeAllHeaderButton(title: tr("相关话题")) {
                                scope = .hashtag
                            }
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 12)],
                                alignment: .leading,
                                spacing: 12
                            ) {
                                ForEach(hashtags.prefix(trimmedQuery.hasPrefix("#") ? 6 : 3)) { item in
                                    hashtagResultCard(item)
                                }
                            }
                        }
                    }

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
                            seeAllHeaderButton(title: tr("热门单曲")) {
                                scope = .track
                            }
                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(minimum: 260), spacing: 24),
                                    GridItem(.flexible(minimum: 260), spacing: 24)
                                ],
                                spacing: 4
                            ) {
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

        case .hashtag:
            if hashtags.isEmpty && tracks.isEmpty && playlists.isEmpty {
                emptyResultView
            } else {
                VStack(alignment: .leading, spacing: 26) {
                    if !hashtags.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(tr("相关话题"))
                                .font(.system(size: 17, weight: .bold))

                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 14)],
                                alignment: .leading,
                                spacing: 14
                            ) {
                                ForEach(hashtags) { item in
                                    hashtagResultCard(item)
                                }
                            }
                        }
                    }

                    if !tracks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(tr("单曲"))
                                .font(.system(size: 17, weight: .bold))
                            LazyVStack(spacing: 2) {
                                ForEach(Array(tracks.prefix(24).enumerated()), id: \.element.id) { idx, track in
                                    DesktopTrackRow(track: track, index: idx, tracks: tracks, showsArtwork: true)
                                }
                            }
                        }
                    }

                    if !playlists.isEmpty {
                        DesktopShelf(title: tr("歌单")) {
                            ForEach(playlists.prefix(12)) { pl in
                                playlistCard(pl)
                            }
                        }
                    }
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
                    HStack(spacing: 6) {
                        if isLoadingMore {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(tr(isLoadingMore ? "正在加载…" : "加载更多"))
                            .font(.system(size: 13, weight: .medium))
                    }
                }
                .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 18, verticalPadding: 7, minHeight: 33))
                .disabled(isLoadingMore)
                Spacer()
            }
            .padding(.top, 8)
        }
    }

    private func playlistCard(_ pl: QipaoPlaylist) -> some View {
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
                    library.upsertQipaoTracks(detail.tracks)
                    model.player.play(first, in: detail.tracks)
                }
            }
        }
    }

    private func albumCard(_ alb: QipaoAlbum) -> some View {
        DesktopMediaCard(
            title: alb.name,
            subtitle: alb.artistDisplayName,
            artwork: .url(alb.coverURL)
        ) {
            model.ui.navigate(to: .album(alb))
        }
    }

    private func artistCard(_ art: QipaoArtist) -> some View {
        DesktopMediaCard(
            title: art.name,
            subtitle: art.countTracks.map { tr("\($0) 首单曲") },
            artwork: .url(art.avatarURL),
            isCircular: true
        ) {
            model.ui.navigate(to: .artist(art))
        }
    }

    private func trendingHashtagsStrip(_ items: [QipaoHashtagSearchResult]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            seeAllHeaderButton(title: tr("热门话题")) {
                scope = .hashtag
            }

            SurfaceGlassContainer(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            Button {
                                catalog.openHashtagTopic(item.cleanTitle, knownID: item.hashtagID, ui: model.ui)
                            } label: {
                                HStack(spacing: 5) {
                                    Text("#")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(MusicTint.accent)
                                    Text(QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(item.cleanTitle) : item.cleanTitle)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 12.5, verticalPadding: 6))
                        }
                    }
                    .padding(.horizontal, 34)
                    .padding(.vertical, 3)
                }
                .padding(.horizontal, -34)
            }
        }
    }

    private func hashtagResultCard(_ item: QipaoHashtagSearchResult) -> some View {
        let displayTitle = QipaoL10n.currentLanguage() == .zhHant
            ? QipaoL10n.toTraditionalChinese(item.cleanTitle)
            : item.cleanTitle
        let displaySubtitle: String? = item.subtitle.map { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(trimmed) : trimmed
        }

        return Button {
            recordHistory(item.displayTag)
            catalog.openHashtagTopic(item.cleanTitle, knownID: item.hashtagID, ui: model.ui)
        } label: {
            HStack(spacing: 12) {
                if let coverURL = item.coverURL {
                    DesktopArtworkView(url: coverURL, side: 46, cornerRadius: 10)
                        .frame(width: 46, height: 46)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(MusicTint.accent.opacity(0.14))
                            .frame(width: 46, height: 46)
                        Image(systemName: "number")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(MusicTint.accent)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("#\(displayTitle)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(tr(item.isOfficialTopic ? "官方话题" : "抖音话题"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.065), in: .capsule)
                    }

                    if let displaySubtitle, !displaySubtitle.isEmpty {
                        Text(displaySubtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if item.matchCount > 0 {
                        Text(tr("\(item.matchCount) 条内容"))
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MusicTint.accent.opacity(0.85))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceLiquidGlass(
                in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                interactive: true,
                shadowRadius: 6,
                shadowY: 3
            )
            .contentShape(.rect)
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 14, showsHoverSurface: false))
    }

    private var emptyResultView: some View {
        ContentUnavailableView.search(text: trimmedQuery)
            .padding(.top, 50)
    }

    // MARK: - 搜索执行与历史记录持久化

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

    private func applySuggestedItem(_ item: QipaoSugItem) {
        if let ct = item.contentType?.lowercased() {
            if ct.contains("hashtag") || ct.contains("topic") { scope = .hashtag }
            else if ct.contains("artist") { scope = .artist }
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
        if ct.contains("hashtag") || ct.contains("topic") { return "number" }
        if ct.contains("artist") { return "music.mic" }
        if ct.contains("album") { return "square.stack" }
        if ct.contains("playlist") { return "music.note.list" }
        if ct.contains("track") || ct.contains("song") { return "music.note" }
        return "magnifyingglass"
    }

    private static func sugBadge(for contentType: String?) -> String? {
        guard let ct = contentType?.lowercased() else { return nil }
        if ct.contains("hashtag") || ct.contains("topic") { return tr("话题") }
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
            hashtags = []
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

        let videoPool = catalog.listenDouyinTracks + catalog.videoFeedTracks
        let recommendedSnapshot = catalog.recommendedHashtags

        if scope == .hashtag {
            async let sugTask = try? catalog.searchService.suggest(query: currentQuery)
            async let tagSearchTask = try? catalog.searchService.searchHashtags(
                query: currentQuery,
                recommended: recommendedSnapshot,
                extraVideoPool: videoPool,
                searchID: activeSearchSessionID
            )
            let (sugs, tagRes) = await (sugTask, tagSearchTask)
            guard !Task.isCancelled else { return }
            suggestions = sugs ?? []
            hashtags = tagRes?.hashtags ?? []
            tracks = tagRes?.tracks ?? []
            playlists = tagRes?.playlists ?? []
            nextCursor = nil
            hasMore = false
            if !tracks.isEmpty {
                library.upsertQipaoTracks(tracks)
            }
            return
        }

        let shouldAlsoSearchHashtags = (scope == .all)
        async let sugTask = try? catalog.searchService.suggest(query: currentQuery)
        async let searchTask = try? catalog.searchService.search(
            query: currentQuery,
            type: scope,
            cursor: "0",
            searchID: activeSearchSessionID
        )
        async let hashtagTask: (hashtags: [QipaoHashtagSearchResult], tracks: [QipaoTrack], playlists: [QipaoPlaylist])? = shouldAlsoSearchHashtags
            ? (try? await catalog.searchService.searchHashtags(
                query: currentQuery,
                recommended: recommendedSnapshot,
                extraVideoPool: videoPool,
                searchID: activeSearchSessionID
            ))
            : nil

        let (sugs, resp, tagBundle) = await (sugTask, searchTask, hashtagTask)
        guard !Task.isCancelled else { return }

        suggestions = sugs ?? []
        if let tagBundle {
            hashtags = tagBundle.hashtags
        } else {
            hashtags = []
        }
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
                library.upsertQipaoTracks(resp.tracks)
            }
        case .track:
            tracks = resp.tracks
            library.upsertQipaoTracks(resp.tracks)
        case .playlist:
            playlists = resp.playlists
        case .album:
            albums = resp.albums
        case .artist:
            artists = resp.artists
        case .hashtag:
            break
        }
    }

    private func loadMoreResults() async {
        guard scope != .hashtag else { return }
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
        case .all, .hashtag:
            break
        case .track:
            let existing = Set(tracks.map(\.id))
            let added = resp.tracks.filter { !existing.contains($0.id) }
            tracks.append(contentsOf: added)
            library.upsertQipaoTracks(added)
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

// MARK: - 独立搜索历史胶囊区（隔离悬停刷新）

private struct SearchHistoryChipSection: View {
    let recentQueries: [String]
    let reduceMotion: Bool
    let onSelectTerm: (String) -> Void
    let onRemoveTerm: (String) -> Void
    let onClearAll: () -> Void

    @State private var hoveredHistoryItem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(tr("搜索历史"))
                    .font(.system(size: 15.5, weight: .semibold))

                Spacer()

                Button(action: onClearAll) {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .semibold))
                        Text(tr("清空"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 10, verticalPadding: 4))
            }

            SurfaceGlassContainer(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recentQueries, id: \.self) { term in
                            HStack(spacing: 5) {
                                Button {
                                    onSelectTerm(term)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                        Text(term)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 11, verticalPadding: 5))

                                if hoveredHistoryItem == term {
                                    Button {
                                        onRemoveTerm(term)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 20))
                                    .help(tr("移除此条记录"))
                                }
                            }
                            .onHover { hovering in
                                hoveredHistoryItem = hovering ? term : (hoveredHistoryItem == term ? nil : hoveredHistoryItem)
                            }
                        }
                    }
                    .padding(.horizontal, 34)
                    .padding(.vertical, 3)
                }
                .padding(.horizontal, -34)
            }
        }
    }
}

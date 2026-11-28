import AppKit
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

struct DesktopShelf<Content: View>: View {
    let title: String
    var showsSeeAll = false
    var seeAll: () -> Void = {}
    @ViewBuilder var content: () -> Content

    private static var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)]
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr(title))
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if showsSeeAll {
                    Button(tr("查看全部"), action: seeAll)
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

/// Widescreen `16:9` MV / Music Video card with clean monospaced duration badge and zero decorative clutter.
struct DesktopVideoCard: View {
    let track: QishuiTrack
    let onPlay: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var durationLabel: String? {
        guard let secs = track.durationSeconds, secs > 0 else { return nil }
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    var body: some View {
        Button(action: onPlay) {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    let w = max(geo.size.width, 120)
                    let h = geo.size.height
                    ZStack(alignment: .bottomTrailing) {
                        DesktopArtworkView(url: track.coverURL(sidePixels: 640), side: w, cornerRadius: 0)
                            .frame(width: w, height: h)
                            .clipped()
                            .scaleEffect(isHovered ? 1.03 : 1.0)

                        LinearGradient(
                            colors: [.clear, .black.opacity(0.52)],
                            startPoint: .center,
                            endPoint: .bottom
                        )

                        HStack {
                            Text(track.effectiveMediaType == "mv" ? "MV" : tr("视频"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.46), in: .rect(cornerRadius: 4, style: .continuous))

                            Spacer()

                            if let dur = durationLabel {
                                Text(dur)
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.92))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.black.opacity(0.46), in: .capsule)
                            }
                        }
                        .padding(8)

                        if isHovered {
                            Image(systemName: "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(.black.opacity(0.52), in: .circle)
                                .overlay {
                                    Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.5)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .transition(.opacity)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(track.artistDisplayName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
    }
}

// MARK: - Home Pane (`推荐` + `听歌模式` + `个性电台`)

struct DesktopHomePane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @State private var isRefreshingRadio = false

    var body: some View {
        let _ = AppLocalization.shared.language
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(tr("推荐"))
                        .font(.system(size: 28, weight: .bold))

                    if let modeID = catalog.activeSceneModeID,
                       let active = catalog.sceneModes.first(where: { $0.id == modeID }) {
                        Text(tr("正在播放：\(active.localizedTitle)"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(MusicTint.accent)
                            .padding(.leading, 4)
                    }

                    Spacer()

                    Button {
                        model.ui.showsAIAssistantSheet = true
                    } label: {
                        Label(tr("AI 找歌"), systemImage: "waveform.and.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Button {
                        isRefreshingRadio = true
                        Task {
                            await catalog.refreshDailyRadio(into: library)
                            isRefreshingRadio = false
                        }
                    } label: {
                        Label(
                            tr(isRefreshingRadio ? "刷新中…" : "换一批推荐"),
                            systemImage: "arrow.clockwise"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(isRefreshingRadio)

                    if !catalog.feedTracks.isEmpty {
                        Button {
                            player.play(catalog.feedTracks[0], in: catalog.feedTracks)
                        } label: {
                            Label(tr("播放个性电台"), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MusicTint.accent)
                        .controlSize(.regular)
                    }
                }

                DesktopSceneModeSection()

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
                                title: pl.localizedTitle,
                                subtitle: pl.countTracks.map { tr("\($0) 首") } ?? pl.desc,
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            } playAction: {
                                Task { await playCloudPlaylist(pl) }
                            }
                        }
                    }
                }

                if !catalog.videoFeedTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(tr("音乐视频与 MV"))
                                .font(.system(size: 17, weight: .bold))
                            Spacer()
                            Button(tr("查看全部")) {
                                model.ui.selection = .discover
                            }
                            .buttonStyle(.link)
                            .controlSize(.small)
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 20)],
                            alignment: .leading,
                            spacing: 18
                        ) {
                            ForEach(catalog.videoFeedTracks.prefix(4)) { videoTrack in
                                DesktopVideoCard(track: videoTrack) {
                                    player.prefersVideoDisplay = true
                                    player.play(videoTrack, in: catalog.videoFeedTracks)
                                    withAnimation(.spring(duration: 0.40, bounce: 0.0)) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                        }
                    }
                }

                if !recent.isEmpty {
                    DesktopShelf(
                        title: "继续收听",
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
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("推荐")))
    }

    private var recent: [any Playable] { DesktopPanes.recent(model) }

    private func playCloudPlaylist(_ pl: QishuiPlaylist) async {
        guard let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
              let first = detail.tracks.first else { return }
        library.upsertQishuiTracks(detail.tracks)
        player.play(first, in: detail.tracks)
    }
}

// MARK: - Discover & Playlist Square Pane (`发现` + `官方排行榜` + `歌单广场`)

struct DesktopDiscoverPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayedSquarePlaylists: [QishuiPlaylist] {
        if !catalog.squarePlaylists.isEmpty {
            return catalog.squarePlaylists
        }
        return catalog.discoverPlaylists
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                Text(tr("发现"))
                    .font(.system(size: 28, weight: .bold))

                if !catalog.chartSections.isEmpty {
                    DesktopShelf(title: "官方排行榜") {
                        ForEach(catalog.chartSections) { chart in
                            DesktopMediaCard(
                                title: chart.localizedTitle,
                                subtitle: chart.localizedSubtitle ?? tr("\(chart.tracks.count) 首"),
                                artwork: .url(chart.tracks.first?.coverURL(sidePixels: 512))
                            ) {
                                model.ui.navigate(
                                    to: .chart(
                                        id: chart.id,
                                        title: chart.localizedTitle,
                                        subtitle: chart.localizedSubtitle,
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

                // Official Qishui `听视频` / `MV` Widescreen Feed (`POST /luna/feed/listen-video-tab`)
                if !catalog.videoFeedTracks.isEmpty || catalog.isLoadingVideoFeed {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(tr("音乐视频与 MV"))
                                .font(.system(size: 17, weight: .bold))
                            if catalog.isLoadingVideoFeed {
                                ProgressView().controlSize(.mini)
                            }
                            Spacer()
                            Button {
                                Task { await catalog.refreshVideoFeed(into: library) }
                            } label: {
                                Label(tr("换一批视频"), systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(catalog.isLoadingVideoFeed)
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 225, maximum: 310), spacing: 20)],
                            alignment: .leading,
                            spacing: 18
                        ) {
                            ForEach(catalog.videoFeedTracks.prefix(8)) { videoTrack in
                                DesktopVideoCard(track: videoTrack) {
                                    player.prefersVideoDisplay = true
                                    player.play(videoTrack, in: catalog.videoFeedTracks)
                                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                        }
                    }
                }

                // Official Qishui `歌单广场` (`FeedPlaylistSquare` 14 Genre/Mood Categories)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        Text(tr("歌单广场"))
                            .font(.system(size: 17, weight: .bold))
                        if catalog.isLoadingSquare {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }

                    if !catalog.squareCategories.isEmpty {
                        squareCategoryStrip
                    }

                    if !displayedSquarePlaylists.isEmpty {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 145, maximum: 205), spacing: 24)],
                            alignment: .leading,
                            spacing: 20
                        ) {
                            ForEach(displayedSquarePlaylists) { pl in
                                DesktopMediaCard(
                                    title: pl.localizedTitle,
                                    subtitle: pl.desc ?? pl.countTracks.map { tr("\($0) 首") },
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
                        .opacity(catalog.isLoadingSquare ? 0.58 : 1.0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: catalog.isLoadingSquare)
                    } else if catalog.isLoadingSquare {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 44)
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("发现")))
        .task {
            if catalog.squareCategories.isEmpty {
                await catalog.selectSquareCategory(0)
            }
        }
    }

    private var squareCategoryStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(catalog.squareCategories) { cat in
                        let isSelected = catalog.selectedSquareCategoryID == cat.id
                        Button {
                            guard catalog.selectedSquareCategoryID != cat.id else { return }
                            Task { await catalog.selectSquareCategory(cat.id) }
                        } label: {
                            VStack(spacing: 8) {
                                Text(cat.localizedName)
                                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)

                                Capsule()
                                    .fill(isSelected ? MusicTint.accent : Color.clear)
                                    .frame(width: 18, height: 2.5)
                            }
                            .padding(.top, 2)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Divider().opacity(0.6)
        }
    }
}

// MARK: - Playlists Pane (Cloud + Collected + Local)

struct DesktopPlaylistsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @State private var showsCreation = false
    @State private var showsExternalImport = false
    @State private var name = ""

    private var collectedPlaylists: [QishuiPlaylist] {
        catalog.mixedCollections.compactMap(\.playlist)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(tr("歌单"))
                        .font(.system(size: 28, weight: .bold))
                    Spacer()

                    Button {
                        showsExternalImport = true
                    } label: {
                        Label(tr("导入外部歌单…"), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Button {
                        name = ""
                        showsCreation = true
                    } label: {
                        Label(tr("新建歌单"), systemImage: "plus")
                    }
                    .controlSize(.regular)
                }

                if catalog.cloudPlaylists.isEmpty && collectedPlaylists.isEmpty && library.playlists.isEmpty {
                    ContentUnavailableView(
                        tr("暂无歌单"),
                        systemImage: "music.note.list",
                        description: Text(tr("创建新歌单，或从歌单广场收藏你喜爱的歌单。"))
                    )
                    .padding(.top, 60)
                } else {
                    if !catalog.cloudPlaylists.isEmpty {
                        DesktopShelf(title: "创建的歌单") {
                            ForEach(catalog.cloudPlaylists) { pl in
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
                        }
                    }

                    if !collectedPlaylists.isEmpty {
                        DesktopShelf(title: "收藏的歌单") {
                            ForEach(collectedPlaylists) { pl in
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
                        }
                    }

                    if !library.playlists.isEmpty {
                        DesktopShelf(title: "本机歌单") {
                            ForEach(library.playlists) { list in
                                let firstTrack = library.firstTrack(in: list.id)
                                DesktopMediaCard(
                                    title: list.name,
                                    subtitle: tr("\(list.trackCount) 首"),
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
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("歌单")))
        .sheet(isPresented: $showsCreation) {
            DesktopNameSheet(title: "新建歌单", placeholder: "输入歌单名称", name: $name) {
                let targetName = name
                showsCreation = false
                Task {
                    await catalog.createCloudPlaylist(named: targetName, library: library)
                }
            }
        }
        .sheet(isPresented: $showsExternalImport) {
            DesktopExternalPlaylistImporterSheet { created in
                showsExternalImport = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(240))
                    model.ui.navigate(to: .cloudPlaylist(created))
                }
            }
            .environment(model)
            .environmentObject(catalog)
            .environmentObject(library)
            .environmentObject(player)
        }
    }
}

// MARK: - Cloud Playlist, Local Playlist, Album, and Artist Detail Pages

struct DesktopCloudPlaylistDetail: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    let playlist: QishuiPlaylist

    @State private var tracks: [QishuiTrack] = []
    @State private var fullPlaylist: QishuiPlaylist?
    @State private var isLoading = true
    @State private var showsEditSheet = false
    @State private var confirmsDelete = false
    @State private var editTitle = ""
    @State private var editDesc = ""
    @State private var editIsPrivate = false

    private var info: QishuiPlaylist {
        fullPlaylist ?? playlist
    }

    private var isOwned: Bool {
        catalog.isOwnedPlaylist(info, myUserID: session.profile?.id)
    }

    private var isEditableOwned: Bool {
        isOwned && !info.isFavoritePlaylist
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let collected = catalog.isPlaylistCollected(info.id)

        DesktopCollectionHeroPage(
            eyebrow: tr(info.isPrivate == true ? "隐私歌单" : "歌单"),
            title: info.localizedTitle,
            authorLine: info.owner?.displayName ?? tr("汽水音乐"),
            onTapAuthor: info.owner.flatMap { owner in
                guard !owner.id.isEmpty else { return nil }
                return {
                    if owner.id == session.profile?.id {
                        model.ui.openProfile()
                    } else {
                        model.ui.navigate(to: .user(owner))
                    }
                }
            },
            descriptionLine: info.desc,
            artworkURL: info.coverURL,
            tracks: tracks,
            isLoading: isLoading,
            isCollected: isOwned ? nil : collected,
            onToggleCollect: isOwned ? nil : {
                Task { await catalog.togglePlaylistCollected(info) }
            },
            onShare: {
                let target = info
                Task {
                    await catalog.copyShareLink(
                        itemType: "playlist",
                        itemID: target.id,
                        title: target.title,
                        subtitle: target.owner?.displayName
                    )
                }
            },
            onEditOwned: isEditableOwned ? {
                editTitle = info.title
                editDesc = info.desc ?? ""
                editIsPrivate = info.isPrivate ?? false
                showsEditSheet = true
            } : nil,
            onDeleteOwned: isEditableOwned ? {
                confirmsDelete = true
            } : nil,
            onRemove: isOwned ? { removed in
                tracks.removeAll { $0.id == removed.uniqueId }
                Task { await catalog.removeTrack(removed, fromCloudPlaylist: info.id) }
            } : nil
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
        .sheet(isPresented: $showsEditSheet) {
            DesktopEditPlaylistSheet(
                title: $editTitle,
                descriptionText: $editDesc,
                isPrivate: $editIsPrivate,
                currentCoverURL: info.coverURL
            ) { pickedJPEGData, pickedPreviewURL in
                let updatedName = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let updatedDesc = editDesc.trimmingCharacters(in: .whitespacesAndNewlines)
                let updatedPrivate = editIsPrivate
                showsEditSheet = false
                guard !updatedName.isEmpty else { return }
                var copy = info
                copy.title = updatedName
                copy.desc = updatedDesc
                copy.isPrivate = updatedPrivate
                if let pickedPreviewURL {
                    copy.urlCover = QishuiURLInfo(urls: [pickedPreviewURL.absoluteString])
                }
                fullPlaylist = copy
                Task {
                    var uploadedCoverURI: String?
                    if let pickedJPEGData {
                        uploadedCoverURI = try? await catalog.commentService.uploadImageData(pickedJPEGData, width: 800, height: 800)
                    }
                    await catalog.updateCloudPlaylist(
                        playlistID: info.id,
                        name: updatedName,
                        description: updatedDesc,
                        isPrivate: updatedPrivate,
                        coverURI: uploadedCoverURI,
                        localCoverPreviewURL: pickedPreviewURL
                    )
                }
            }
        }
        .confirmationDialog(tr("确定要删除歌单「\(info.localizedTitle)」吗？"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(tr("删除歌单"), role: .destructive) {
                Task {
                    await catalog.deleteCloudPlaylist(playlistID: info.id)
                    dismiss()
                }
            }
            Button(tr("取消"), role: .cancel) {}
        }
    }
}

struct DesktopAlbumDetail: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library

    let album: QishuiAlbum

    @State private var tracks: [QishuiTrack] = []
    @State private var fullAlbum: QishuiAlbum?
    @State private var isLoading = true

    var body: some View {
        let _ = AppLocalization.shared.language
        let info = fullAlbum ?? album
        let collected = catalog.isAlbumCollected(info.id)

        DesktopCollectionHeroPage(
            eyebrow: tr("专辑"),
            title: info.name,
            authorLine: info.artistDisplayName,
            onTapAuthor: info.artists?.first.flatMap { firstArtist in
                guard !firstArtist.id.isEmpty else { return nil }
                return { model.ui.navigate(to: .artist(firstArtist)) }
            },
            descriptionLine: info.desc,
            artworkURL: info.coverURL,
            tracks: tracks,
            isLoading: isLoading,
            isCollected: collected,
            onToggleCollect: {
                Task { await catalog.toggleAlbumCollected(info) }
            },
            onShare: {
                let target = info
                Task {
                    await catalog.copyShareLink(
                        itemType: "album",
                        itemID: target.id,
                        title: target.name,
                        subtitle: target.artistDisplayName
                    )
                }
            }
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
    private enum TrackSortMode: Int, CaseIterable, Identifiable {
        case hot = 0
        case newest = 1

        var id: Int { rawValue }
        var label: String { tr(self == .hot ? "最热" : "最新") }
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library

    let artist: QishuiArtist

    @State private var tracks: [QishuiTrack] = []
    @State private var hotMVs: [QishuiTrack] = []
    @State private var albums: [QishuiAlbum] = []
    @State private var fullArtist: QishuiArtist?
    @State private var sortMode: TrackSortMode = .hot
    @State private var isLoading = true
    @State private var isSortingTracks = false
    @State private var tracksCursor = "0"
    @State private var tracksHasMore = false
    @State private var isLoadingMoreTracks = false
    @State private var albumsCursor = "0"
    @State private var albumsHasMore = false
    @State private var isLoadingMoreAlbums = false
    @State private var filterQuery = ""
    @State private var isBioExpanded = false

    private var filteredTracks: [QishuiTrack] {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || ($0.albumSubtitle?.localizedCaseInsensitiveContains(q) == true)
        }
    }

    private func artistFootprint(for info: QishuiArtist) -> (
        likedCount: Int,
        bestWallRank: Int?,
        heardSongs: Int,
        listenMinutes: Int?
    ) {
        let matchTrack: (QishuiTrack) -> Bool = { t in
            (t.artists ?? []).contains { $0.id == info.id || (!info.name.isEmpty && $0.name == info.name) }
        }
        let likedCount = catalog.likedTracks.filter(matchTrack).count
        let wallRank = catalog.musicWallTracks.firstIndex(where: matchTrack).map { $0 + 1 }
        var uniqueIDs = Set<String>()
        for t in catalog.musicWallTracks where matchTrack(t) { uniqueIDs.insert(t.id) }
        for t in catalog.likedTracks where matchTrack(t) { uniqueIDs.insert(t.id) }
        for t in catalog.cloudRecentTracks where matchTrack(t) { uniqueIDs.insert(t.id) }

        let serverMins = info.totalListenDurationMs.map { max(1, $0 / 60_000) }
        let estimatedMins = uniqueIDs.isEmpty ? nil : max(uniqueIDs.count * 4, (wallRank != nil ? 28 : 0))
        return (likedCount, wallRank, uniqueIDs.count, serverMins ?? estimatedMins)
    }

    private func artistAuthorLine(for info: QishuiArtist) -> String {
        let lang = AppLocalization.shared.language
        var parts: [String] = []
        if let nat = info.artistProfile?.nationality?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nat.isEmpty,
           nat.caseInsensitiveCompare("unknown") != .orderedSame,
           nat.caseInsensitiveCompare("n/a") != .orderedSame,
           nat != "未知",
           nat != "-" {
            parts.append(lang == .zhHant ? QishuiL10n.toTraditionalChinese(nat) : tr(nat))
        }
        if let occ = info.artistProfile?.occupations?.filter({
            let t = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && t.caseInsensitiveCompare("unknown") != .orderedSame && t != "未知"
        }), !occ.isEmpty {
            let joined = occ.map { tr($0) }.joined(separator: " / ")
            parts.append(joined)
        }
        if let count = info.countTracks, count > 0 {
            parts.append(tr("\(count) 首歌曲"))
        }
        return parts.isEmpty ? tr("汽水音乐人") : parts.joined(separator: "  ·  ")
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let info = fullArtist ?? artist
        let followed = catalog.isArtistCollected(info.id)
        let footprint = artistFootprint(for: info)

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                DesktopCollectionHeaderView(
                    eyebrow: tr("歌手"),
                    title: info.name,
                    authorLine: artistAuthorLine(for: info),
                    descriptionLine: nil,
                    artworkURL: info.avatarURL,
                    tracks: tracks,
                    isCollected: followed,
                    collectLabelPair: (tr("关注"), tr("已关注")),
                    onToggleCollect: {
                        Task { await catalog.toggleArtistCollected(info) }
                    },
                    onStartRadio: {
                        Task {
                            await catalog.startArtistRadio(
                                artist: info,
                                seedTracks: tracks,
                                player: model.player,
                                library: library
                            )
                        }
                    },
                    onShare: {
                        let target = info
                        Task {
                            await catalog.copyShareLink(
                                itemType: "artist",
                                itemID: target.id,
                                title: target.name
                            )
                        }
                    }
                )

                // Artist Listening Milestones & Biography (`歌手听歌成就与档案`)
                if footprint.heardSongs > 0 || (info.followerCount ?? 0) > 0 || info.resolvedIntro != nil {
                    VStack(alignment: .leading, spacing: 14) {
                        if footprint.heardSongs > 0 || (info.followerCount ?? 0) > 0 || (info.consecutiveListenDays ?? 0) > 0 {
                            HStack(alignment: .firstTextBaseline, spacing: 28) {
                                if let followers = info.followerCount, followers > 0 {
                                    artistMilestoneItem(
                                        label: tr("关注乐迷"),
                                        value: Self.compactArtistCount(followers)
                                    )
                                }

                                if let rank = footprint.bestWallRank {
                                    artistMilestoneItem(
                                        label: tr("我的常听榜"),
                                        value: "#\(rank)"
                                    )
                                }

                                if footprint.likedCount > 0 {
                                    artistMilestoneItem(
                                        label: tr("我红心收藏"),
                                        value: tr("\(footprint.likedCount) 首")
                                    )
                                }

                                if let mins = footprint.listenMinutes, mins > 0 {
                                    artistMilestoneItem(
                                        label: tr("累计聆听"),
                                        value: mins >= 60
                                            ? tr("\(mins / 60) 小时 \(mins % 60) 分钟")
                                            : tr("\(mins) 分钟")
                                    )
                                } else if footprint.heardSongs > 0 {
                                    artistMilestoneItem(
                                        label: tr("听过作品"),
                                        value: tr("\(footprint.heardSongs) 首")
                                    )
                                }

                                if let days = info.consecutiveListenDays, days > 0 {
                                    artistMilestoneItem(
                                        label: tr("连续收听"),
                                        value: tr("\(days) 天")
                                    )
                                }

                                Spacer()
                            }
                        }

                        if let bio = info.resolvedIntro, !bio.isEmpty {
                            let lang = AppLocalization.shared.language
                            let localizedBio = lang == .zhHant ? QishuiL10n.toTraditionalChinese(bio) : bio
                            VStack(alignment: .leading, spacing: 6) {
                                Text(localizedBio)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .lineSpacing(3)
                                    .lineLimit(isBioExpanded ? nil : 2)
                                    .fixedSize(horizontal: false, vertical: true)

                                if localizedBio.count > 95 {
                                    Button {
                                        isBioExpanded.toggle()
                                    } label: {
                                        Text(tr(isBioExpanded ? "收起简介" : "展开全部简介"))
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(MusicTint.accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                Divider()

                if isLoading && tracks.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if !tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .center, spacing: 12) {
                            Text(tr("单曲与视频"))
                                .font(.system(size: 18, weight: .bold))

                            Picker("", selection: $sortMode) {
                                ForEach(TrackSortMode.allCases) { mode in
                                    Text(mode.label).lineLimit(1).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize(horizontal: true, vertical: false)

                            if isSortingTracks {
                                ProgressView().controlSize(.mini)
                            }

                            Spacer()

                            if tracks.count >= 8 {
                                DesktopInlineTrackFilterField(query: $filterQuery)
                            }
                        }

                        if filteredTracks.isEmpty {
                            ContentUnavailableView.search(text: filterQuery)
                                .padding(.vertical, 28)
                        } else {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(filteredTracks.enumerated()), id: \.element.id) { idx, track in
                                    DesktopTrackRow(
                                        track: track,
                                        index: idx,
                                        tracks: filteredTracks,
                                        showsArtwork: true
                                    )
                                }
                            }

                            if tracksHasMore && filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                HStack {
                                    Spacer()
                                    Button {
                                        Task { await loadMoreArtistTracks() }
                                    } label: {
                                        Text(tr(isLoadingMoreTracks ? "正在加载单曲…" : "加载更多单曲"))
                                            .font(.system(size: 13, weight: .medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(isLoadingMoreTracks)
                                    Spacer()
                                }
                                .padding(.top, 10)
                            }
                        }
                    }
                }

                if !hotMVs.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(tr("热门 MV 与视频（\(hotMVs.count)）"))
                            .font(.system(size: 17, weight: .bold))

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 215, maximum: 295), spacing: 20)],
                            alignment: .leading,
                            spacing: 18
                        ) {
                            ForEach(hotMVs) { mv in
                                DesktopVideoCard(track: mv) {
                                    model.player.prefersVideoDisplay = true
                                    model.player.play(mv, in: hotMVs)
                                    withAnimation( DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                        }
                    }
                }

                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        DesktopShelf(title: tr("专辑与单曲（\(albums.count)）")) {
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

                        if albumsHasMore {
                            HStack {
                                Spacer()
                                Button {
                                    Task { await loadMoreArtistAlbums() }
                                } label: {
                                    Text(tr(isLoadingMoreAlbums ? "正在加载专辑…" : "加载更多专辑"))
                                        .font(.system(size: 13, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .disabled(isLoadingMoreAlbums)
                                Spacer()
                            }
                            .padding(.top, 4)
                        }
                    }
                }
            }
            .padding(.horizontal, 42)
            .padding(.top, 16)
            .padding(.bottom, 34)
        }
        .navigationTitle(Text(info.name))
        .task(id: artist.id) {
            isLoading = true
            sortMode = .hot
            defer { isLoading = false }
            async let detailTask = try? catalog.catalogService.getArtistDetail(artistID: artist.id)
            async let tracksTask = try? catalog.catalogService.listArtistTracks(artistID: artist.id, count: 50, sortType: 0)
            async let albumsTask = try? catalog.catalogService.listArtistAlbums(artistID: artist.id, count: 24)
            let (det, trk, alb) = await (detailTask, tracksTask, albumsTask)
            fullArtist = det?.artist ?? artist
            let songList = trk?.tracks ?? det?.hotTracks ?? []
            let mvList = (det?.hotMVs ?? []).compactMap { $0.asPlayableTrack() }
            hotMVs = mvList
            tracks = Self.mergeUnique(songList + mvList)
            tracksCursor = trk?.cursor ?? ""
            tracksHasMore = (trk?.hasMore ?? false) && !tracksCursor.isEmpty
            albums = alb?.albums ?? det?.albums ?? []
            albumsCursor = alb?.cursor ?? ""
            albumsHasMore = (alb?.hasMore ?? false) && !albumsCursor.isEmpty
            library.upsertQishuiTracks(tracks)
        }
        .onChange(of: sortMode) { _, newSort in
            Task { await reloadTracks(sort: newSort) }
        }
    }

    private func reloadTracks(sort: TrackSortMode) async {
        isSortingTracks = true
        defer { isSortingTracks = false }
        if let trk = try? await catalog.catalogService.listArtistTracks(
            artistID: artist.id,
            count: 50,
            sortType: sort.rawValue
        ) {
            let list = trk.tracks ?? []
            let combined = sort == .hot ? (list + hotMVs) : list
            let merged = Self.mergeUnique(combined)
            if !merged.isEmpty {
                tracks = merged
                library.upsertQishuiTracks(merged)
            }
            tracksCursor = trk.cursor ?? ""
            tracksHasMore = (trk.hasMore ?? false) && !tracksCursor.isEmpty
        }
    }

    private func loadMoreArtistTracks() async {
        guard tracksHasMore, !tracksCursor.isEmpty, !isLoadingMoreTracks else { return }
        isLoadingMoreTracks = true
        defer { isLoadingMoreTracks = false }
        guard let trk = try? await catalog.catalogService.listArtistTracks(
            artistID: artist.id,
            cursor: tracksCursor,
            count: 50,
            sortType: sortMode.rawValue
        ) else { return }
        let more = trk.tracks ?? []
        if !more.isEmpty {
            tracks = Self.mergeUnique(tracks + more)
            library.upsertQishuiTracks(more)
        }
        tracksCursor = trk.cursor ?? ""
        tracksHasMore = (trk.hasMore ?? false) && !tracksCursor.isEmpty
    }

    private func loadMoreArtistAlbums() async {
        guard albumsHasMore, !albumsCursor.isEmpty, !isLoadingMoreAlbums else { return }
        isLoadingMoreAlbums = true
        defer { isLoadingMoreAlbums = false }
        guard let alb = try? await catalog.catalogService.listArtistAlbums(
            artistID: artist.id,
            cursor: albumsCursor,
            count: 30
        ) else { return }
        let existing = Set(albums.map(\.id))
        albums.append(contentsOf: (alb.albums ?? []).filter { !existing.contains($0.id) })
        albumsCursor = alb.cursor ?? ""
        albumsHasMore = (alb.hasMore ?? false) && !albumsCursor.isEmpty
    }

    private func artistMilestoneItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }

    private static func compactArtistCount(_ count: Int) -> String {
        switch QishuiL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
            if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000.0) }
            return "\(count)"
        case .zhHant:
            if count >= 10_000 { return String(format: "%.1f萬", Double(count) / 10_000.0) }
            return "\(count)"
        case .zhHans:
            if count >= 10_000 { return String(format: "%.1fw", Double(count) / 10_000.0) }
            return "\(count)"
        }
    }

    private static func mergeUnique(_ input: [QishuiTrack]) -> [QishuiTrack] {
        var merged: [QishuiTrack] = []
        var seen = Set<String>()
        for item in input where seen.insert(item.id).inserted {
            merged.append(item)
        }
        return merged
    }
}

struct DesktopPlaylistDetail: View {
    @EnvironmentObject private var library: Library
    let id: Int64

    var body: some View {
        let _ = AppLocalization.shared.language
        let playlist = library.playlists.first { $0.id == id }
        let tracks = library.tracks(in: id)
        DesktopCollectionHeroPage(
            eyebrow: tr("本机歌单"),
            title: playlist?.name ?? tr("歌单"),
            authorLine: tr("气泡音"),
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

// MARK: - Shared Collection Hero Page (`256pt` cover + 2-way actions)

private struct DesktopCollectionHeroPage: View {
    let eyebrow: String
    let title: String
    let authorLine: String
    var onTapAuthor: (() -> Void)?
    let descriptionLine: String?
    let artworkURL: URL?
    let tracks: [any Playable]
    let isLoading: Bool
    var isCollected: Bool?
    var onToggleCollect: (() -> Void)?
    var onStartRadio: (() -> Void)?
    var onShare: (() -> Void)?
    var onEditOwned: (() -> Void)?
    var onDeleteOwned: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?

    @State private var filterQuery = ""
    @State private var isPicking = false
    @State private var selectedIDs = Set<String>()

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
            VStack(alignment: .leading, spacing: 26) {
                DesktopCollectionHeaderView(
                    eyebrow: eyebrow,
                    title: title,
                    authorLine: authorLine,
                    onTapAuthor: onTapAuthor,
                    descriptionLine: descriptionLine,
                    artworkURL: artworkURL,
                    tracks: filteredTracks.isEmpty ? tracks : filteredTracks,
                    isCollected: isCollected,
                    onToggleCollect: onToggleCollect,
                    onShare: onShare,
                    onEditOwned: onEditOwned,
                    onDeleteOwned: onDeleteOwned,
                    isPicking: isPicking,
                    onTogglePicking: tracks.isEmpty ? nil : {
                        isPicking.toggle()
                        if !isPicking { selectedIDs.removeAll() }
                    }
                )

                HStack {
                    Spacer()
                    if tracks.count >= 8 {
                        DesktopInlineTrackFilterField(query: $filterQuery)
                    }
                }

                if isPicking && !tracks.isEmpty {
                    DesktopBatchPickbar(
                        allTracks: filteredTracks.isEmpty ? tracks : filteredTracks,
                        selectedIDs: $selectedIDs,
                        removeTitle: onRemove != nil ? "从歌单移除" : nil,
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
                }

                Divider()

                if isLoading && tracks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                } else if tracks.isEmpty {
                    ContentUnavailableView(
                        tr("暂无歌曲"),
                        systemImage: "music.note.list"
                    )
                } else if filteredTracks.isEmpty {
                    ContentUnavailableView.search(text: filterQuery)
                        .padding(.vertical, 32)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filteredTracks.enumerated()), id: \.element.uniqueId) { offset, track in
                            DesktopTrackRow(
                                track: track,
                                index: offset,
                                tracks: filteredTracks,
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
                                onRemove: onRemove
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 42)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .navigationTitle(Text(title))
    }
}

private struct DesktopCollectionHeaderView: View {
    @EnvironmentObject private var player: Player
    let eyebrow: String
    let title: String
    let authorLine: String
    var onTapAuthor: (() -> Void)?
    let descriptionLine: String?
    let artworkURL: URL?
    let tracks: [any Playable]
    var isCollected: Bool?
    var collectLabelPair: (uncollected: String, collected: String) = ("收藏", "已收藏")
    var onToggleCollect: (() -> Void)?
    var onStartRadio: (() -> Void)?
    var onShare: (() -> Void)?
    var onEditOwned: (() -> Void)?
    var onDeleteOwned: (() -> Void)?
    var isPicking = false
    var onTogglePicking: (() -> Void)?

    @State private var isCoverHovered = false

    private static let coverSide: CGFloat = 240
    private static let coverRadius: CGFloat = 11

    var body: some View {
        HStack(alignment: .bottom, spacing: 32) {
            DesktopArtworkView(url: artworkURL, side: Self.coverSide, cornerRadius: Self.coverRadius)
                .frame(width: Self.coverSide, height: Self.coverSide)
                .scaleEffect(isCoverHovered ? 1.012 : 1)
                .shadow(color: .black.opacity(isCoverHovered ? 0.24 : 0.18),
                        radius: isCoverHovered ? 22 : 16, y: isCoverHovered ? 10 : 8)
                .onHover { isCoverHovered = $0 }
                .animation(.snappy(duration: 0.25, extraBounce: 0.04), value: isCoverHovered)
                .onTapGesture(count: 2) {
                    if let url = Self.upgradedHDURL(from: artworkURL) {
                        DesktopCommentImagePreviewController.shared.presentCover(url: url, title: title)
                    }
                }
                .contextMenu {
                    if let url = Self.upgradedHDURL(from: artworkURL) {
                        Button(tr("查看高清封面"), systemImage: "magnifyingglass") {
                            DesktopCommentImagePreviewController.shared.presentCover(url: url, title: title)
                        }
                        Button(tr("复制封面图片"), systemImage: "doc.on.doc") {
                            Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: url) }
                        }
                        Button(tr("保存封面图片…"), systemImage: "arrow.down.to.line") {
                            Task { await DesktopCommentImagePreviewController.saveRemoteImage(from: url, suggestedName: title) }
                        }
                    }
                }

            VStack(alignment: .leading, spacing: 9) {
                Text(tr(eyebrow))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(title)
                    .font(.system(size: 28, weight: .bold))
                    .lineLimit(2)

                if !authorLine.isEmpty {
                    if let onTapAuthor {
                        Button(action: onTapAuthor) {
                            Text(authorLine)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(MusicTint.accent)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .help(tr("查看主页"))
                    } else {
                        Text(authorLine)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                            .lineLimit(1)
                    }
                }

                if let descriptionLine, !descriptionLine.isEmpty {
                    Text(descriptionLine)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Text(tr("共 \(tracks.count) 首"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.tertiary)

                HStack(spacing: 10) {
                    Button {
                        guard let first = tracks.first else { return }
                        player.play(first, in: tracks)
                    } label: {
                        Label(tr("播放全部"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
                    .disabled(tracks.isEmpty)

                    Button {
                        guard let first = tracks.first else { return }
                        player.setShuffled(true)
                        player.play(first, in: tracks)
                    } label: {
                        Label(tr("随机播放"), systemImage: "shuffle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(tracks.isEmpty)

                    if let onStartRadio {
                        Button(action: onStartRadio) {
                            Label(tr("歌手电台"), systemImage: "dot.radiowaves.left.and.right")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let isCollected, let onToggleCollect {
                        Button(action: onToggleCollect) {
                            Label(
                                tr(isCollected ? collectLabelPair.collected : collectLabelPair.uncollected),
                                systemImage: isCollected ? "checkmark" : "plus"
                            )
                        }
                        .buttonStyle(.bordered)
                    }

                    if let onShare {
                        Button(action: onShare) {
                            Label(tr("分享"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let onEditOwned {
                        Button(action: onEditOwned) {
                            Label(tr("编辑"), systemImage: "pencil")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let onTogglePicking {
                        Button(action: onTogglePicking) {
                            Label(tr(isPicking ? "退出批量" : "批量操作"), systemImage: "checkmark.circle")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let onDeleteOwned {
                        Button(role: .destructive, action: onDeleteOwned) {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .help(tr("删除歌单"))
                    }
                }
                .controlSize(.regular)
                .padding(.top, 4)
            }
            .frame(maxWidth: 640, alignment: .leading)

            Spacer(minLength: 0)
        }
    }

    private static func upgradedHDURL(from url: URL?) -> URL? {
        guard let url else { return nil }
        let upgraded = url.absoluteString
            .replacingOccurrences(of: "640x640", with: "1200x1200")
            .replacingOccurrences(of: "600x600", with: "1200x1200")
            .replacingOccurrences(of: "512x512", with: "1200x1200")
            .replacingOccurrences(of: "320x320", with: "1200x1200")
        return URL(string: upgraded) ?? url
    }
}

struct DesktopNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let placeholder: String
    @Binding var name: String
    let commit: () -> Void

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(spacing: 14) {
            Text(tr(title))
                .font(.system(size: 15, weight: .semibold))
            TextField(tr(placeholder), text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(commit)
            HStack {
                Button(tr("取消")) { dismiss() }
                Button(tr("创建"), action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

private struct DesktopEditPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var title: String
    @Binding var descriptionText: String
    @Binding var isPrivate: Bool
    let currentCoverURL: URL?
    let commit: (_ pickedJPEGData: Data?, _ localPreviewURL: URL?) -> Void

    @State private var pickedJPEGData: Data?
    @State private var pickedPreviewURL: URL?

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("编辑歌单资料"))
                .font(.system(size: 16, weight: .semibold))

            HStack(spacing: 16) {
                DesktopArtworkView(url: pickedPreviewURL ?? currentCoverURL, side: 82, cornerRadius: 10)
                    .frame(width: 82, height: 82)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }

                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        pickCoverFromDisk()
                    } label: {
                        Label(tr("更换歌单封面…"), systemImage: "photo.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Text(tr("支持 JPG / PNG / HEIC，保存后自动上传同步至汽水音乐云端。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("歌单名称"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(tr("输入歌单名称"), text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("歌单简介"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(tr("选填：添加歌单简介"), text: $descriptionText, axis: .vertical)
                    .lineLimit(3...5)
                    .textFieldStyle(.roundedBorder)
            }

            Toggle(isOn: $isPrivate) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("设为隐私歌单"))
                        .font(.system(size: 13, weight: .medium))
                    Text(tr("开启后仅自己可见，不会显示在公开个人主页"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            HStack {
                Spacer()
                Button(tr("取消")) { dismiss() }
                Button(tr("保存")) {
                    commit(pickedJPEGData, pickedPreviewURL)
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 400)
    }

    private func pickCoverFromDisk() {
        let panel = NSOpenPanel()
        panel.title = tr("选择歌单封面图片")
        panel.prompt = tr("选择")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url, let nsImage = NSImage(contentsOf: url) else { return }

        guard let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.90]) else {
            return
        }
        let dest = Library.coverDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        try? jpeg.write(to: dest, options: .atomic)
        pickedJPEGData = jpeg
        pickedPreviewURL = dest
    }
}

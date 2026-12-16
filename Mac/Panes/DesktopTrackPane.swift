import QipaoCore
import Support
import SwiftUI
import QipaoDesignSystem
import UniformTypeIdentifiers

/// 曲目列表轻量指纹，用于在视图构造阶段识别增删、重排与下载状态变化。
struct PlayableListSignature: Equatable {
    let count: Int
    let firstID: String
    let lastID: String
    let contentHash: Int

    init(_ tracks: [any Playable]) {
        self.count = tracks.count
        self.firstID = tracks.first?.uniqueId ?? ""
        self.lastID = tracks.last?.uniqueId ?? ""
        var hasher = Hasher()
        hasher.combine(tracks.count)
        if tracks.count <= 256 {
            for item in tracks {
                hasher.combine(item.uniqueId)
                hasher.combine(item.isDownloaded)
            }
        } else {
            // 超大列表采用首尾加均匀步长采样，避免在 View.init 内 O(N) 扫描数千首曲目
            let edgeCount = 16
            for i in 0..<edgeCount {
                let item = tracks[i]
                hasher.combine(item.uniqueId)
                hasher.combine(item.isDownloaded)
            }
            for i in (tracks.count - edgeCount)..<tracks.count {
                let item = tracks[i]
                hasher.combine(item.uniqueId)
                hasher.combine(item.isDownloaded)
            }
            let sampleCount = 64
            let span = tracks.count - 1
            for k in 0..<sampleCount {
                let idx = (k * span) / (sampleCount - 1)
                let item = tracks[idx]
                hasher.combine(item.uniqueId)
                hasher.combine(item.isDownloaded)
            }
        }
        self.contentHash = hasher.finalize()
    }
}

/// 带稳定索引的曲目项，避免列表渲染时重复构造枚举数组。
struct IndexedPlayableItem {
    let offset: Int
    let track: any Playable
    var id: String { track.uniqueId }
}

/// 曲目筛选与预热缓存盒，仅在曲目指纹或搜索词变更时重算。
@MainActor
final class PlayableTrackFilterMemo {
    private var cachedSignature: PlayableListSignature?
    private var cachedQuery: String = ""
    private var cachedFiltered: [any Playable] = []
    private var cachedIndexed: [IndexedPlayableItem] = []
    private var cachedWarmSignature: PlayableListSignature?
    private var cachedWarmIDs: [String] = []

    func resolve(
        tracks: [any Playable],
        signature: PlayableListSignature,
        query: String,
        warmLimit: Int = 0
    ) -> (shown: [any Playable], indexed: [IndexedPlayableItem], warmIDs: [String]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if cachedSignature != signature || cachedQuery != trimmed {
            cachedSignature = signature
            cachedQuery = trimmed
            if trimmed.isEmpty {
                cachedFiltered = tracks
            } else {
                cachedFiltered = tracks.filter {
                    $0.displayTitle.localizedCaseInsensitiveContains(trimmed)
                        || $0.displayPerformer.localizedCaseInsensitiveContains(trimmed)
                        || ($0.albumSubtitle?.localizedCaseInsensitiveContains(trimmed) == true)
                }
            }
            cachedIndexed = cachedFiltered.enumerated().map { IndexedPlayableItem(offset: $0.offset, track: $0.element) }
        }
        if warmLimit > 0, cachedWarmSignature != signature {
            cachedWarmSignature = signature
            cachedWarmIDs = tracks.prefix(warmLimit).map(\.uniqueId)
        }
        return (cachedFiltered, cachedIndexed, cachedWarmIDs)
    }
}

/// 通用歌曲列表面板，支持筛选、批量操作与音频拖入导入。
struct DesktopTrackPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    var subtitle: String?
    let tracks: [any Playable]
    var emptyPrompt: String?
    var openDoor: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?
    var removeMenuLabel: String
    var extraToolbarTitle: String?
    var extraToolbarIcon: String?
    var extraToolbarAction: (() -> Void)?
    var destructiveToolbarTitle: String?
    var destructiveConfirmPrompt: String?
    var destructiveToolbarAction: (() -> Void)?
    var acceptsAudioFileDrop: Bool

    private let tracksSignature: PlayableListSignature

    @State private var filterQuery = ""
    @State private var appliedFilterQuery = ""
    @State private var filterMemo = PlayableTrackFilterMemo()
    @State private var confirmsDestructive = false
    @State private var isDropTargeted = false
    @State private var isPicking = false
    @State private var selectedIDs = Set<String>()
    @State private var paneAppeared = false

    private static let coverWarm = 40
    private static let rowArtworkSide: CGFloat = 42

    init(
        title: String,
        subtitle: String? = nil,
        tracks: [any Playable],
        emptyPrompt: String? = nil,
        openDoor: (() -> Void)? = nil,
        onRemove: ((any Playable) -> Void)? = nil,
        removeMenuLabel: String = "从歌单移除",
        extraToolbarTitle: String? = nil,
        extraToolbarIcon: String? = nil,
        extraToolbarAction: (() -> Void)? = nil,
        destructiveToolbarTitle: String? = nil,
        destructiveConfirmPrompt: String? = nil,
        destructiveToolbarAction: (() -> Void)? = nil,
        acceptsAudioFileDrop: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.tracks = tracks
        self.emptyPrompt = emptyPrompt
        self.openDoor = openDoor
        self.onRemove = onRemove
        self.removeMenuLabel = removeMenuLabel
        self.extraToolbarTitle = extraToolbarTitle
        self.extraToolbarIcon = extraToolbarIcon
        self.extraToolbarAction = extraToolbarAction
        self.destructiveToolbarTitle = destructiveToolbarTitle
        self.destructiveConfirmPrompt = destructiveConfirmPrompt
        self.destructiveToolbarAction = destructiveToolbarAction
        self.acceptsAudioFileDrop = acceptsAudioFileDrop
        self.tracksSignature = PlayableListSignature(tracks)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let resolved = filterMemo.resolve(
            tracks: tracks,
            signature: tracksSignature,
            query: appliedFilterQuery,
            warmLimit: Self.coverWarm
        )
        let shown = resolved.shown
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if tracks.count >= 6 {
                    CatalogCodaSearchPillBar(
                        query: $filterQuery,
                        placeholder: "搜索列表内歌曲、歌手或专辑",
                        matchCount: shown.count,
                        totalCount: tracks.count
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(tr(title))
                                .font(.system(size: 28, weight: .bold))

                            if !tracks.isEmpty {
                                Text(tr("\(tracks.count) 首"))
                                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .contentTransition(.numericText())
                            }
                        }

                        Spacer()

                        headerActions(shown: shown)
                    }

                    if let subtitle, !subtitle.isEmpty {
                        Text(tr(subtitle))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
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
                                withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                                    isPicking = false
                                    selectedIDs.removeAll()
                                }
                            }
                        )
                        .padding(.top, 4)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }
                }

                if tracks.isEmpty {
                    emptyState
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: filterQuery)
                        .padding(.top, 44)
                } else {
                    rows(shown: shown, indexed: resolved.indexed)
                        .opacity(paneAppeared ? 1.0 : 0.0)
                        .offset(y: paneAppeared || reduceMotion ? 0 : 8)
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 24)
        }
        .navigationTitle(Text(tr(title)))
        .onAppear {
            if reduceMotion {
                paneAppeared = true
            } else {
                withAnimation(CatalogCodaMotion.heroAppear) {
                    paneAppeared = true
                }
            }
        }
        .overlay {
            if acceptsAudioFileDrop && isDropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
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
        .task(id: filterQuery) {
            if !filterQuery.isEmpty && tracks.count > 250 {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
            }
            if appliedFilterQuery != filterQuery {
                appliedFilterQuery = filterQuery
            }
        }
        .task(id: resolved.warmIDs) {
            CoverArtwork.shared.prefetch(Array(tracks.prefix(Self.coverWarm)), side: Self.rowArtworkSide)
        }
    }

    private func rows(shown: [any Playable], indexed: [IndexedPlayableItem]) -> some View {
        LazyVStack(spacing: 2) {
            ForEach(indexed, id: \.id) { entry in
                let track = entry.track
                DesktopTrackRow(
                    track: track,
                    index: entry.offset,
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
        .animation(reduceMotion || shown.count > 80 ? nil : CatalogCodaMotion.filterMorph, value: shown.count)
    }

    private func headerActions(shown: [any Playable]) -> some View {
        CatalogCodaGlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                if let extraToolbarTitle, let extraToolbarAction {
                    Button(action: extraToolbarAction) {
                        if let extraToolbarIcon {
                            Label(tr(extraToolbarTitle), systemImage: extraToolbarIcon)
                        } else {
                            Text(tr(extraToolbarTitle))
                        }
                    }
                    .catalogGlassActionButton()
                }

                if !tracks.isEmpty {
                    Button {
                        let list = shown.isEmpty ? tracks : shown
                        guard let first = list.first else { return }
                        model.player.play(first, in: list)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(tr("播放"))
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                    }
                    .buttonStyle(CatalogCodaPrimaryPlayButtonStyle(minWidth: 118, height: 36))

                    Button {
                        let list = shown.isEmpty ? tracks : shown
                        guard let randomTrack = list.randomElement() ?? list.first else { return }
                        model.player.setShuffled(true)
                        model.player.play(randomTrack, in: list)
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 36))
                    .help(tr("随机播放"))
                    .accessibilityLabel(Text(tr("随机播放")))

                    Button {
                        withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                            isPicking.toggle()
                            if !isPicking { selectedIDs.removeAll() }
                        }
                    } label: {
                        Label(
                            tr(isPicking ? "退出批量" : "批量操作"),
                            systemImage: isPicking ? "xmark.circle" : "checkmark.circle"
                        )
                    }
                    .catalogGlassActionButton(
                        prominent: isPicking,
                        tintColor: isPicking ? MusicTint.accent : nil
                    )

                    if let destructiveToolbarTitle, destructiveToolbarAction != nil {
                        Button(role: .destructive) {
                            confirmsDestructive = true
                        } label: {
                            Label(tr(destructiveToolbarTitle), systemImage: "trash")
                        }
                        .catalogGlassActionButton(tintColor: .red)
                    }
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        ContentUnavailableView {
            Label(tr(emptyPrompt ?? title), systemImage: "music.note.list")
        } description: {
            Text(tr(acceptsAudioFileDrop ? "可将本地 FLAC / MP3 / M4A 音频文件直接拖入此处，或点击右上角导入。" : "当前列表暂无歌曲。"))
        } actions: {
            if let extraToolbarTitle, let extraToolbarAction {
                Button(action: extraToolbarAction) { Text(tr(extraToolbarTitle)) }
                    .catalogGlassActionButton(prominent: true, tintColor: MusicTint.accent)
            } else if let openDoor {
                Button(action: openDoor) { Text(tr("去发现音乐")) }
                    .catalogGlassActionButton(prominent: true, tintColor: MusicTint.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }
}

/// 内联紧凑型曲目筛选输入框。
struct DesktopInlineTrackFilterField: View {
    @Binding var query: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isFocused ? MusicTint.accent : .secondary)

            TextField(tr("筛选歌曲或歌手"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .frame(width: 164)
                .focused($isFocused)

            if !query.isEmpty {
                Button {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                        query = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.92))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Color.primary.opacity(isFocused ? 0.055 : (isHovered ? 0.04 : 0.025)),
            in: .capsule
        )
        .catalogLiquidGlassCapsule(interactive: false)
        .overlay {
            if isFocused {
                Capsule()
                    .strokeBorder(MusicTint.accent.opacity(0.42), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
    }
}

/// 桌面端曲库聚合与分类数据源门面。
@MainActor
enum DesktopPanes {
    private static var allCache: (
        feedVersion: UInt64,
        likedVersion: UInt64,
        storedVersion: UInt64,
        result: [any Playable]
    )?

    private static var favoritesCache: (
        likedVersion: UInt64,
        favoritesVersion: UInt64,
        result: [any Playable]
    )?

    private static var recentCache: (
        localRecentVersion: UInt64,
        cloudRecentVersion: UInt64,
        result: [any Playable]
    )?

    private static var downloadedCache: (
        storedVersion: UInt64,
        downloadedCount: Int,
        result: [any Playable]
    )?

    static func all(_ model: DesktopAppModel) -> [any Playable] {
        let feedVer = model.catalog.feedTracksVersion
        let likedVer = model.catalog.likedTracksVersion
        let storedVer = model.library.storedTracksVersion
        if let hit = allCache,
           hit.feedVersion == feedVer,
           hit.likedVersion == likedVer,
           hit.storedVersion == storedVer {
            return hit.result
        }
        let feed = model.catalog.feedTracks
        let liked = model.catalog.likedTracks
        let stored = model.library.storedTracks
        var seen = Set<String>(minimumCapacity: feed.count + liked.count + stored.count)
        var out: [any Playable] = []
        out.reserveCapacity(feed.count + liked.count + stored.count)
        for item in feed where seen.insert(item.id).inserted {
            out.append(item)
        }
        for item in liked where seen.insert(item.id).inserted {
            out.append(item)
        }
        for row in stored where seen.insert(row.uniqueId).inserted {
            out.append(row)
        }
        allCache = (feedVer, likedVer, storedVer, out)
        return out
    }

    static func favorites(_ model: DesktopAppModel) -> [any Playable] {
        let likedVer = model.catalog.likedTracksVersion
        let favVer = model.library.favoritesVersion
        if let hit = favoritesCache,
           hit.likedVersion == likedVer,
           hit.favoritesVersion == favVer {
            return hit.result
        }
        let cloudLiked = model.catalog.likedTracks
        let localFavs = model.library.favorites
        var seen = Set<String>(minimumCapacity: cloudLiked.count + localFavs.count)
        var out: [any Playable] = []
        out.reserveCapacity(cloudLiked.count + localFavs.count)
        if !cloudLiked.isEmpty {
            for cloud in cloudLiked where seen.insert(cloud.id).inserted {
                out.append(cloud)
            }
            for fav in localFavs where fav.track.uniqueId.hasPrefix("local:") && seen.insert(fav.track.uniqueId).inserted {
                out.append(fav.track)
            }
        } else {
            for fav in localFavs where seen.insert(fav.track.uniqueId).inserted {
                out.append(fav.track)
            }
        }
        favoritesCache = (likedVer, favVer, out)
        return out
    }

    static func recent(_ model: DesktopAppModel) -> [any Playable] {
        let localVer = model.library.recentlyPlayedVersion
        let cloudVer = model.catalog.cloudRecentVersion
        if let hit = recentCache,
           hit.localRecentVersion == localVer,
           hit.cloudRecentVersion == cloudVer {
            return hit.result
        }
        let localRecent = model.library.recentlyPlayed
        let cloudRecent = model.catalog.cloudRecentTracks
        var seen = Set<String>(minimumCapacity: localRecent.count + cloudRecent.count)
        var out: [any Playable] = []
        out.reserveCapacity(localRecent.count + cloudRecent.count)
        for local in localRecent where seen.insert(local.uniqueId).inserted {
            out.append(local)
        }
        for cloud in cloudRecent where seen.insert(cloud.id).inserted {
            out.append(cloud)
        }
        recentCache = (localVer, cloudVer, out)
        return out
    }

    static func downloaded(_ model: DesktopAppModel) -> [any Playable] {
        let storedVer = model.library.storedTracksVersion
        let count = model.library.downloadedCount
        if let hit = downloadedCache,
           hit.downloadedCount == count,
           hit.storedVersion == storedVer {
            return hit.result
        }
        let stored = model.library.storedTracks
        let out: [any Playable] = stored.filter(\.isDownloaded)
        downloadedCache = (storedVer, count, out)
        return out
    }

    static func localPlaylist(_ model: DesktopAppModel, id: Int64) -> [any Playable] {
        model.library.tracks(in: id)
    }
}

// MARK: - 批量选择操作栏

/// 批量选择状态缓存盒，避免悬停菜单时重复遍历过滤全量歌曲。
@MainActor
private final class BatchSelectionMemo {
    private var cachedSignature: PlayableListSignature?
    private var cachedSelectedIDs: Set<String> = []
    private var cachedPicked: [any Playable] = []
    private var cachedIsAllSelected = false

    func resolve(
        allTracks: [any Playable],
        signature: PlayableListSignature,
        selectedIDs: Set<String>
    ) -> (picked: [any Playable], isAllSelected: Bool) {
        if cachedSignature != signature || cachedSelectedIDs != selectedIDs {
            cachedSignature = signature
            cachedSelectedIDs = selectedIDs
            if selectedIDs.isEmpty || allTracks.isEmpty {
                cachedPicked = []
                cachedIsAllSelected = false
            } else {
                var picked: [any Playable] = []
                picked.reserveCapacity(min(selectedIDs.count, allTracks.count))
                var allMatched = true
                for item in allTracks {
                    if selectedIDs.contains(item.uniqueId) {
                        picked.append(item)
                    } else {
                        allMatched = false
                    }
                }
                cachedPicked = picked
                cachedIsAllSelected = allMatched
            }
        }
        return (cachedPicked, cachedIsAllSelected)
    }
}

/// 歌单与曲目列表通用批量操作栏。
struct DesktopBatchPickbar: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let allTracks: [any Playable]
    @Binding var selectedIDs: Set<String>
    var removeTitle: String?
    var onBatchRemove: (([any Playable]) -> Void)?
    let onExit: () -> Void

    private let allTracksSignature: PlayableListSignature

    @State private var isAddMenuHovered = false
    @State private var selectionMemo = BatchSelectionMemo()

    init(
        allTracks: [any Playable],
        selectedIDs: Binding<Set<String>>,
        removeTitle: String? = nil,
        onBatchRemove: (([any Playable]) -> Void)? = nil,
        onExit: @escaping () -> Void
    ) {
        self.allTracks = allTracks
        self._selectedIDs = selectedIDs
        self.removeTitle = removeTitle
        self.onBatchRemove = onBatchRemove
        self.onExit = onExit
        self.allTracksSignature = PlayableListSignature(allTracks)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let resolvedSelection = selectionMemo.resolve(
            allTracks: allTracks,
            signature: allTracksSignature,
            selectedIDs: selectedIDs
        )
        let picked = resolvedSelection.picked
        let isAllSelected = resolvedSelection.isAllSelected
        let editableCloud = catalog.editableCloudPlaylists(myUserID: session.profile?.id)
        let canAddToPlaylist = !picked.isEmpty && (!editableCloud.isEmpty || !library.playlists.isEmpty)

        CatalogCodaGlassGroup(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                        if isAllSelected {
                            selectedIDs.removeAll()
                        } else {
                            for t in allTracks { selectedIDs.insert(t.uniqueId) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isAllSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isAllSelected ? MusicTint.accent : Color.secondary)
                            .contentTransition(.symbolEffect(.replace))
                        Text(tr(isAllSelected ? "取消全选" : "全选"))
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(.capsule)
                }
                .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.96))

                Text(tr("已选 \(picked.count) 首"))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 2)

                Divider().frame(height: 14)

                Button {
                    guard let first = picked.first else { return }
                    model.player.play(first, in: picked)
                } label: {
                    Label(tr("播放选中"), systemImage: "play.fill")
                }
                .catalogGlassActionButton(prominent: true, tintColor: MusicTint.accent)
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
                    HStack(spacing: 5) {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(tr("添加到歌单"))
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .catalogLiquidGlassCapsule(interactive: true)
                .scaleEffect(isAddMenuHovered && canAddToPlaylist && !reduceMotion ? 1.02 : 1.0)
                .opacity(canAddToPlaylist ? 1.0 : 0.45)
                .disabled(!canAddToPlaylist)
                .onHover { isAddMenuHovered = $0 }
                .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isAddMenuHovered)

                Button {
                    let downloadable = picked.filter { !$0.isDownloaded && !$0.uniqueId.hasPrefix("local:") }
                    guard !downloadable.isEmpty else {
                        catalog.showToast("所选歌曲均已下载")
                        return
                    }
                    catalog.showToast("已开始后台下载 \(downloadable.count) 首歌曲")
                    let sound = model.player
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
                .catalogGlassActionButton()
                .disabled(picked.isEmpty)

                if let removeTitle, let onBatchRemove {
                    Button(role: .destructive) {
                        let items = picked
                        onBatchRemove(items)
                        selectedIDs.removeAll()
                    } label: {
                        Label(tr(removeTitle), systemImage: "trash")
                    }
                    .catalogGlassActionButton(tintColor: .red)
                    .disabled(picked.isEmpty)
                }

                Spacer()

                Button(tr("完成"), action: onExit)
                    .catalogGlassActionButton()
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .catalogLiquidGlassRect(cornerRadius: 14, interactive: false)
    }
}

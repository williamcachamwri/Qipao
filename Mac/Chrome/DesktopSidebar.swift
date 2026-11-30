import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopSidebar: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("qipao.desktop.sidebarWidth") private var storedSidebarWidth: Double = Double(DesktopMainWindowMetrics.sidebarDefaultWidth)
    @AppStorage("qipao.sidebar.createdExpanded") private var isCreatedPlaylistsExpanded = true
    @AppStorage("qipao.sidebar.collectedExpanded") private var isCollectedPlaylistsExpanded = true

    @Namespace private var selectionNamespace
    @State private var sidebarFrame = CGRect(x: 8, y: 8, width: 228, height: 0)
    @State private var activePlayingPlaylistKey: String?
    @State private var dragStartWidth: CGFloat?
    @State private var isHoveringResizeHandle = false
    @State private var renameTarget: SidebarPlaylistRenameTarget?
    @State private var deleteTarget: SidebarPlaylistDeleteTarget?

    private let musicSections: [DesktopSection] = [.home, .discover, .search, .stream, .listenDouyin]
    private let mySections: [DesktopSection] = [.liked, .downloaded, .recent, .playlists]

    private var clampedSidebarWidth: CGFloat {
        min(
            max(CGFloat(storedSidebarWidth), DesktopMainWindowMetrics.sidebarMinimumWidth),
            DesktopMainWindowMetrics.sidebarMaximumWidth
        )
    }

    private var createdCloudPlaylists: [QipaoPlaylist] {
        let myID = session.profile?.id
        return catalog.cloudPlaylists.filter { pl in
            guard !pl.isFavoritePlaylist else { return false }
            return catalog.isOwnedPlaylist(pl, myUserID: myID)
        }
    }

    private var collectedCloudPlaylists: [QipaoPlaylist] {
        let myID = session.profile?.id
        var seen = Set<String>()
        var result: [QipaoPlaylist] = []
        for pl in catalog.mixedCollections.compactMap(\.playlist) where !pl.id.isEmpty && !pl.isFavoritePlaylist {
            if seen.insert(pl.id).inserted {
                result.append(pl)
            }
        }
        for pl in catalog.cloudPlaylists where !pl.id.isEmpty && !pl.isFavoritePlaylist {
            if !catalog.isOwnedPlaylist(pl, myUserID: myID), seen.insert(pl.id).inserted {
                result.append(pl)
            }
        }
        return result
    }

    private var sidebarCloudIDSet: Set<String> {
        var ids = Set(createdCloudPlaylists.map(\.id))
        for pl in collectedCloudPlaylists {
            ids.insert(pl.id)
        }
        return ids
    }

    private var sidebarLocalIDSet: Set<Int64> {
        Set(library.playlists.map(\.id))
    }

    var body: some View {
        @Bindable var ui = model.ui
        let activeItem = ui.activeSidebarItem(
            sidebarCloudPlaylistIDs: sidebarCloudIDSet,
            sidebarLocalPlaylistIDs: sidebarLocalIDSet
        )
        let topInset = ui.isWindowFullScreen
            ? DesktopMainWindowMetrics.sidebarFullScreenTopInset
            : DesktopMainWindowMetrics.sidebarWindowTopInset
        let outerInset = DesktopMainWindowMetrics.sidebarOuterInset
        let totalLeadingWidth = clampedSidebarWidth + outerInset + 6

        HStack(spacing: 0) {
            ZStack(alignment: .trailing) {
                sidebarCardContent(activeItem: activeItem)
                    .frame(width: clampedSidebarWidth)
                    .frame(maxHeight: .infinity)
                    .modifier(DesktopSidebarGlassSurface())
                    .padding(.leading, outerInset)
                    .padding(.bottom, outerInset)
                    .padding(.top, topInset)

                sidebarResizeHandle
                    .padding(.top, topInset + 14)
                    .padding(.bottom, outerInset + 14)
            }
            .frame(width: totalLeadingWidth)
            .ignoresSafeArea(.container, edges: .top)
            .zIndex(2)

            DesktopTabPage(section: ui.selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            ui.setTabLeadingInset(totalLeadingWidth)
        }
        .onChange(of: clampedSidebarWidth) { _, _ in
            ui.setTabLeadingInset(totalLeadingWidth)
        }
        .toolbar(removing: .sidebarToggle)
        .background {
            DesktopSidebarVisibilityLock(
                sidebarFrame: $sidebarFrame,
                navigationStamp: "\(ui.selection.rawValue)|\(ui.path.count)|\(ui.profilePath.count)|\(ui.isProfilePresented)|\(ui.isSettingsPresented)",
                reservedBottomInset: 0,
                isProfileActive: ui.isProfilePresented || ui.isSettingsPresented,
                onSidebarListClicked: {}
            )
            .frame(width: 0, height: 0)
        }
        .sheet(isPresented: $ui.showsSidebarNewPlaylistSheet) {
            DesktopSidebarCreatePlaylistSheet(
                onOpenExternalImporter: {
                    ui.showsSidebarNewPlaylistSheet = false
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(180))
                        ui.showsSidebarExternalImportSheet = true
                    }
                }
            )
            .environment(model)
            .environmentObject(catalog)
            .environmentObject(library)
        }
        .sheet(isPresented: $ui.showsSidebarExternalImportSheet) {
            DesktopExternalPlaylistImporterSheet { created in
                ui.showsSidebarExternalImportSheet = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(220))
                    ui.openSidebarCloudPlaylist(created)
                }
            }
            .environment(model)
            .environmentObject(catalog)
            .environmentObject(library)
            .environmentObject(player)
        }
        .sheet(item: $renameTarget) { target in
            DesktopSidebarRenamePlaylistSheet(target: target)
                .environmentObject(catalog)
                .environmentObject(library)
        }
        .confirmationDialog(
            deleteTarget?.dialogTitle ?? tr("确定要移除该歌单吗？"),
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = deleteTarget {
                Button(target.confirmLabel, role: .destructive) {
                    performDelete(target)
                    deleteTarget = nil
                }
            }
            Button(tr("取消"), role: .cancel) {
                deleteTarget = nil
            }
        } message: {
            if let subtitle = deleteTarget?.dialogMessage {
                Text(subtitle)
            }
        }
    }

    // MARK: - Floating Sidebar Interior

    private func sidebarCardContent(activeItem: DesktopSidebarItemID?) -> some View {
        VStack(spacing: 0) {
            DesktopSidebarAccountHeader()
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 8)

            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.5)
                .padding(.horizontal, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. 音乐
                    VStack(alignment: .leading, spacing: 3) {
                        sidebarSectionTitle(tr("音乐"))
                        ForEach(musicSections) { section in
                            DesktopSidebarNavRow(
                                section: section,
                                isSelected: activeItem == .section(section),
                                badgeCount: nil,
                                selectionNamespace: selectionNamespace,
                                reduceMotion: reduceMotion
                            ) {
                                handleSelectSection(section)
                            }
                        }
                    }

                    // 2. 我的
                    VStack(alignment: .leading, spacing: 3) {
                        sidebarSectionTitle(tr("我的"))
                        ForEach(mySections) { section in
                            DesktopSidebarNavRow(
                                section: section,
                                isSelected: activeItem == .section(section),
                                badgeCount: sectionBadgeCount(for: section),
                                selectionNamespace: selectionNamespace,
                                reduceMotion: reduceMotion
                            ) {
                                handleSelectSection(section)
                            }
                        }
                    }

                    // 3. 创建的歌单 (+ trailing Liquid Glass create button)
                    createdPlaylistsSection(activeItem: activeItem)

                    // 4. 收藏的歌单
                    if !collectedCloudPlaylists.isEmpty {
                        collectedPlaylistsSection(activeItem: activeItem)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, loadingMessage == nil ? 16 : 52)
            }
            .overlay(alignment: .bottom) {
                if let loadingMessage {
                    sidebarSyncStatusPill(text: loadingMessage)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.20), value: loadingMessage)
        }
    }

    // MARK: - Section 3: 创建的歌单

    private func createdPlaylistsSection(activeItem: DesktopSidebarItemID?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : DesktopNavigationMotion.disclosureSpring) {
                        isCreatedPlaylistsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("创建的歌单"))
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(.primary)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isCreatedPlaylistsExpanded ? 90 : 0))
                            .opacity(isCreatedPlaylistsExpanded ? 0.55 : 0.85)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion))
                .help(tr(isCreatedPlaylistsExpanded ? "收起创建的歌单" : "展开创建的歌单"))

                Spacer(minLength: 4)

                DesktopSidebarCreatePlusButton(reduceMotion: reduceMotion) {
                    model.ui.showsSidebarNewPlaylistSheet = true
                }
                .contextMenu {
                    Button(tr("新建歌单…"), systemImage: "plus") {
                        model.ui.showsSidebarNewPlaylistSheet = true
                    }
                    Button(tr("导入外部歌单…"), systemImage: "square.and.arrow.down") {
                        model.ui.showsSidebarExternalImportSheet = true
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 2)

            if isCreatedPlaylistsExpanded {
                if createdCloudPlaylists.isEmpty && library.playlists.isEmpty {
                    Button {
                        model.ui.showsSidebarNewPlaylistSheet = true
                    } label: {
                        HStack(spacing: 9) {
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .fill(Color.primary.opacity(0.055))
                                .frame(width: 28, height: 28)
                                .overlay {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                                }

                            Text(tr("新建第一个歌单…"))
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(.rect(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion))
                } else {
                    VStack(alignment: .leading, spacing: 2.5) {
                        ForEach(createdCloudPlaylists) { playlist in
                            let itemID = DesktopSidebarItemID.cloudPlaylist(playlist.id)
                            let isPlayingThis = isCloudPlaylistPlaying(playlist.id)
                            DesktopSidebarPlaylistRow(
                                title: playlist.localizedTitle,
                                coverSource: .url(playlist.coverURL),
                                isSelected: activeItem == itemID,
                                isPlaying: isPlayingThis,
                                isAudioActivelyAdvancing: player.isPlaying,
                                selectionNamespace: selectionNamespace,
                                reduceMotion: reduceMotion,
                                action: {
                                    withAnimation(reduceMotion ? nil : DesktopNavigationMotion.sidebarSelectionSpring) {
                                        model.ui.openSidebarCloudPlaylist(playlist)
                                    }
                                }
                            )
                            .contextMenu {
                                Button(tr("播放歌单"), systemImage: "play.fill") {
                                    playCloudPlaylist(playlist)
                                }
                                if !playlist.isSystemSyncedPlaylist {
                                    Button(tr("重命名歌单…"), systemImage: "pencil") {
                                        renameTarget = .cloud(playlist)
                                    }
                                }
                                Button(tr("复制分享口令"), systemImage: "square.and.arrow.up") {
                                    Task {
                                        await catalog.copyShareLink(
                                            itemType: "playlist",
                                            itemID: playlist.id,
                                            title: playlist.title
                                        )
                                    }
                                }
                                if !playlist.isSystemSyncedPlaylist {
                                    Divider()
                                    Button(tr("删除歌单…"), systemImage: "trash", role: .destructive) {
                                        deleteTarget = .cloudCreated(playlist)
                                    }
                                }
                            }
                        }

                        ForEach(library.playlists) { localList in
                            let itemID = DesktopSidebarItemID.localPlaylist(localList.id)
                            let isPlayingThis = isLocalPlaylistPlaying(localList.id)
                            DesktopSidebarPlaylistRow(
                                title: localList.name,
                                coverSource: resolveLocalPlaylistCover(localList),
                                isSelected: activeItem == itemID,
                                isPlaying: isPlayingThis,
                                isAudioActivelyAdvancing: player.isPlaying,
                                selectionNamespace: selectionNamespace,
                                reduceMotion: reduceMotion,
                                action: {
                                    withAnimation(reduceMotion ? nil : DesktopNavigationMotion.sidebarSelectionSpring) {
                                        model.ui.openSidebarLocalPlaylist(localList.id)
                                    }
                                }
                            )
                            .contextMenu {
                                Button(tr("播放歌单"), systemImage: "play.fill") {
                                    playLocalPlaylist(localList)
                                }
                                Button(tr("重命名歌单…"), systemImage: "pencil") {
                                    renameTarget = .local(localList)
                                }
                                Divider()
                                Button(tr("删除歌单…"), systemImage: "trash", role: .destructive) {
                                    deleteTarget = .localCreated(localList)
                                }
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    // MARK: - Section 4: 收藏的歌单

    private func collectedPlaylistsSection(activeItem: DesktopSidebarItemID?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : DesktopNavigationMotion.disclosureSpring) {
                        isCollectedPlaylistsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("收藏的歌单"))
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(.primary)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isCollectedPlaylistsExpanded ? 90 : 0))
                            .opacity(isCollectedPlaylistsExpanded ? 0.55 : 0.85)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion))
                .help(tr(isCollectedPlaylistsExpanded ? "收起收藏的歌单" : "展开收藏的歌单"))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 2)

            if isCollectedPlaylistsExpanded {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(collectedCloudPlaylists) { playlist in
                        let itemID = DesktopSidebarItemID.cloudPlaylist(playlist.id)
                        let isPlayingThis = isCloudPlaylistPlaying(playlist.id)
                        DesktopSidebarPlaylistRow(
                            title: playlist.localizedTitle,
                            coverSource: .url(playlist.coverURL),
                            isSelected: activeItem == itemID,
                            isPlaying: isPlayingThis,
                            isAudioActivelyAdvancing: player.isPlaying,
                            selectionNamespace: selectionNamespace,
                            reduceMotion: reduceMotion,
                            action: {
                                withAnimation(reduceMotion ? nil : DesktopNavigationMotion.sidebarSelectionSpring) {
                                    model.ui.openSidebarCloudPlaylist(playlist)
                                }
                            }
                        )
                        .contextMenu {
                            Button(tr("播放歌单"), systemImage: "play.fill") {
                                playCloudPlaylist(playlist)
                            }
                            Button(tr("复制分享口令"), systemImage: "square.and.arrow.up") {
                                Task {
                                    await catalog.copyShareLink(
                                        itemType: "playlist",
                                        itemID: playlist.id,
                                        title: playlist.title
                                    )
                                }
                            }
                            Divider()
                            Button(tr("取消收藏歌单…"), systemImage: "star.slash", role: .destructive) {
                                deleteTarget = .cloudCollected(playlist)
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: - Resize Handle & Helpers

    private var sidebarResizeHandle: some View {
        Rectangle()
            .fill(isHoveringResizeHandle ? MusicTint.accent.opacity(0.28) : Color.clear)
            .frame(width: 4)
            .contentShape(.rect)
            .onHover { hovering in
                isHoveringResizeHandle = hovering
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let initial = dragStartWidth ?? clampedSidebarWidth
                        if dragStartWidth == nil {
                            dragStartWidth = initial
                        }
                        let candidate = initial + value.translation.width
                        let clamped = min(
                            max(candidate, DesktopMainWindowMetrics.sidebarMinimumWidth),
                            DesktopMainWindowMetrics.sidebarMaximumWidth
                        )
                        storedSidebarWidth = Double(clamped)
                    }
                    .onEnded { _ in
                        dragStartWidth = nil
                    }
            )
            .accessibilityHidden(true)
    }

    private func sidebarSectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14.5, weight: .bold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
    }

    private func sidebarSyncStatusPill(text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.72)

            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
        }
    }

    private func sectionBadgeCount(for section: DesktopSection) -> Int? {
        switch section {
        case .downloaded:
            return library.downloadedCount > 0 ? library.downloadedCount : nil
        default:
            return nil
        }
    }

    private func handleSelectSection(_ section: DesktopSection) {
        if section == .stream {
            model.ui.inspector = nil
            Task {
                await catalog.ensureStreamReady(player: player, library: library, autoStartIfIdle: true)
            }
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = true
            }
        } else {
            withAnimation(reduceMotion ? nil : DesktopNavigationMotion.sidebarSelectionSpring) {
                model.ui.selectSidebarSection(section)
            }
        }
    }

    private func resolveLocalPlaylistCover(_ list: StoredPlaylist) -> SidebarCoverSource {
        if let path = list.coverPath, !path.isEmpty {
            return .url(URL(fileURLWithPath: path))
        }
        if let firstTrack = library.firstTrack(in: list.id) {
            return .track(firstTrack)
        }
        return .url(nil)
    }

    private func isCloudPlaylistPlaying(_ playlistID: String) -> Bool {
        guard player.current != nil else { return false }
        return activePlayingPlaylistKey == "cloud:\(playlistID)"
    }

    private func isLocalPlaylistPlaying(_ playlistID: Int64) -> Bool {
        guard let currentID = player.current?.uniqueId else { return false }
        if activePlayingPlaylistKey == "local:\(playlistID)" {
            return true
        }
        return library.tracks(in: playlistID).contains { $0.uniqueId == currentID }
    }

    private func playCloudPlaylist(_ playlist: QipaoPlaylist) {
        Task {
            if let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: playlist.id, count: 100),
               let first = detail.tracks.first {
                library.upsertQipaoTracks(detail.tracks)
                activePlayingPlaylistKey = "cloud:\(playlist.id)"
                player.play(first, in: detail.tracks)
            } else {
                catalog.showToast("该歌单暂无可播放曲目")
            }
        }
    }

    private func playLocalPlaylist(_ playlist: StoredPlaylist) {
        let tracks = library.tracks(in: playlist.id)
        if let first = tracks.first {
            activePlayingPlaylistKey = "local:\(playlist.id)"
            player.play(first, in: tracks)
        } else {
            catalog.showToast("该歌单暂无可播放曲目")
        }
    }

    private func performDelete(_ target: SidebarPlaylistDeleteTarget) {
        switch target {
        case let .cloudCreated(playlist):
            model.ui.popIfShowingCloudPlaylist(id: playlist.id)
            Task {
                await catalog.deleteCloudPlaylist(playlistID: playlist.id)
            }
        case let .cloudCollected(playlist):
            model.ui.popIfShowingCloudPlaylist(id: playlist.id)
            Task {
                if catalog.isPlaylistCollected(playlist.id) {
                    await catalog.togglePlaylistCollected(playlist)
                }
            }
        case let .localCreated(list):
            model.ui.popIfShowingLocalPlaylist(id: list.id)
            library.deletePlaylist(id: list.id)
            catalog.showToast("已删除本机歌单")
        }
    }

    private var loadingMessage: String? {
        if session.isAuthorized, let failure = catalog.failureLine { return tr(failure) }
        if catalog.isReading { return catalog.statusLine.map { tr($0) } }
        if session.isAuthorized && session.profile == nil { return tr("正在加载个人资料…") }
        if player.isFetchingFile { return tr("正在解析音频流…") }
        return nil
    }
}

// MARK: - Top Coda × Apple Music Account Header + Circular Liquid Glass Settings Button

struct DesktopSidebarAccountHeader: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isHoveringAccount = false
    @State private var isHoveringGear = false
    @State private var gearRotationDegrees: Double = 0

    var body: some View {
        let isProfileSelected = model.ui.isProfilePresented
        let isSettingsSelected = model.ui.isSettingsPresented

        HStack(spacing: 8) {
            Button {
                if isProfileSelected && model.ui.profilePath.isEmpty {
                    model.ui.sheet = .account
                } else {
                    withAnimation(reduceMotion ? nil : DesktopNavigationMotion.tabSwitchSpring) {
                        model.ui.openProfile()
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    DesktopAccountMark(size: 36)
                        .overlay {
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                        }
                        .shadow(color: .black.opacity(0.10), radius: 3, y: 1)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(tr("汽水音乐"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Circle()
                                .fill(session.isAuthorized ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color.secondary.opacity(0.4))
                                .frame(width: 6.5, height: 6.5)
                                .shadow(
                                    color: session.isAuthorized ? Color(red: 0.19, green: 0.82, blue: 0.35).opacity(0.45) : .clear,
                                    radius: 3
                                )

                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(MusicTint.accent)
                                .offset(x: isHoveringAccount && !reduceMotion ? 2 : 0)
                        }

                        HStack(spacing: 4.5) {
                            Text(accountSubtitle)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(isProfileSelected ? MusicTint.accent : .secondary)
                                .lineLimit(1)

                            if session.vipTier != .none {
                                QipaoProfileVIPBadge(tier: session.vipTier, size: .compact)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            isProfileSelected
                                ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                                : (isHoveringAccount ? Color.primary.opacity(0.048) : Color.clear)
                        )
                )
                .contentShape(.rect(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion))
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : DesktopNavigationMotion.buttonHoverSpring) {
                    isHoveringAccount = hovering
                }
            }
            .help(tr("查看个人主页（再次点击管理账号）"))
            .contextMenu {
                Button(tr("打开个人主页"), systemImage: "person.crop.circle") {
                    withAnimation(reduceMotion ? nil : DesktopNavigationMotion.tabSwitchSpring) {
                        model.ui.openProfile()
                    }
                }
                Button(tr("账号与会员权益…"), systemImage: "crown") {
                    model.ui.sheet = .account
                }
                Button(tr("年度 / 听歌报告…"), systemImage: "chart.bar.xaxis") {
                    model.ui.showsListeningReportSheet = true
                }
                Divider()
                Button(
                    tr(lyricsPrefs.desktopLyricsEnabled ? "关闭桌面歌词（⌘⇧D）" : "开启桌面歌词（⌘⇧D）"),
                    systemImage: "captions.bubble"
                ) {
                    model.floatingLyrics.toggle()
                }
            }

            Button {
                withAnimation(reduceMotion ? nil : DesktopNavigationMotion.gearRotationSpring) {
                    gearRotationDegrees += 180
                }
                withAnimation(reduceMotion ? nil : DesktopNavigationMotion.tabSwitchSpring) {
                    if isSettingsSelected {
                        model.ui.dismissSettings()
                    } else {
                        model.ui.openSettings()
                    }
                }
            } label: {
                gearGlyph(isSelected: isSettingsSelected)
            }
            .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion, pressedScale: 0.91))
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : DesktopNavigationMotion.buttonHoverSpring) {
                    isHoveringGear = hovering
                }
            }
            .help(tr("设置（⌘,）"))
            .accessibilityLabel(tr("设置"))
        }
    }

    private var accountSubtitle: String {
        if let name = session.profile?.displayName, !name.isEmpty {
            return name
        }
        return tr("未登录")
    }

    @ViewBuilder
    private func gearGlyph(isSelected: Bool) -> some View {
        let icon = Image(systemName: isSelected ? "gearshape.fill" : "gearshape")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(MusicTint.accent)
            .rotationEffect(.degrees(gearRotationDegrees))
            .frame(width: 31, height: 31)
            .contentShape(.circle)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            icon
                .background(
                    (isSelected ? MusicTint.accent.opacity(0.14) : (isHoveringGear ? Color.primary.opacity(0.06) : Color.clear)),
                    in: .circle
                )
                .glassEffect(
                    .regular.tint(isSelected ? MusicTint.accent.opacity(0.18) : .clear).interactive(),
                    in: .circle
                )
        } else {
            fallbackGearGlyph(icon, isSelected: isSelected)
        }
        #else
        fallbackGearGlyph(icon, isSelected: isSelected)
        #endif
    }

    private func fallbackGearGlyph<Content: View>(_ icon: Content, isSelected: Bool) -> some View {
        icon
            .background(.ultraThinMaterial, in: .circle)
            .background(
                (isSelected ? MusicTint.accent.opacity(0.15) : (isHoveringGear ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03))),
                in: .circle
            )
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.28 : 0.62),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.20 : 0.06), radius: 4, y: 1.5)
    }
}

typealias DesktopSidebarAccountFooter = DesktopSidebarAccountHeader

// MARK: - Section Navigation Row + Sliding Liquid Glass Pill

private struct DesktopSidebarNavRow: View {
    let section: DesktopSection
    let isSelected: Bool
    let badgeCount: Int?
    let selectionNamespace: Namespace.ID
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var bounceCount = 0

    var body: some View {
        Button {
            bounceCount += 1
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(MusicTint.accent)
                    .symbolEffect(.bounce, options: .speed(1.3), value: reduceMotion ? 0 : bounceCount)
                    .frame(width: 20, height: 20)

                Text(section.title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badgeCount, badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 33)
            .background {
                DesktopSidebarRowHighlightBackground(
                    isSelected: isSelected,
                    isHovered: isHovered,
                    selectionNamespace: selectionNamespace
                )
            }
            .contentShape(.rect(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion))
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : DesktopNavigationMotion.buttonHoverSpring) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Playlist Row (`28×28pt` Rounded-Square Cover `cornerRadius: 6.5` + Playing Equalizer)

private enum SidebarCoverSource {
    case url(URL?)
    case track(any Playable)
}

private struct DesktopSidebarPlaylistRow: View {
    let title: String
    let coverSource: SidebarCoverSource
    let isSelected: Bool
    let isPlaying: Bool
    let isAudioActivelyAdvancing: Bool
    let selectionNamespace: Namespace.ID
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9.5) {
                coverThumbnail
                    .frame(width: 28, height: 28)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)

                Text(title)
                    .font(.system(size: 13, weight: (isSelected || isPlaying) ? .medium : .regular))
                    .foregroundStyle(isPlaying ? MusicTint.accent : .primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isPlaying {
                    Image(systemName: isAudioActivelyAdvancing ? "waveform" : "speaker.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)
                        .symbolEffect(
                            .variableColor.iterative,
                            options: .repeating,
                            isActive: isAudioActivelyAdvancing && !reduceMotion
                        )
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background {
                DesktopSidebarRowHighlightBackground(
                    isSelected: isSelected,
                    isHovered: isHovered,
                    selectionNamespace: selectionNamespace
                )
            }
            .contentShape(.rect(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion))
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : DesktopNavigationMotion.buttonHoverSpring) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private var coverThumbnail: some View {
        switch coverSource {
        case let .url(url):
            DesktopArtworkView(url: url, side: 28, cornerRadius: 6.5)
        case let .track(track):
            DesktopArtworkView(track: track, side: 28, cornerRadius: 6.5)
        }
    }
}

// MARK: - Circular Liquid Glass `+` Button for `创建的歌单`

private struct DesktopSidebarCreatePlusButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            plusSurface
        }
        .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion, pressedScale: 0.90))
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : DesktopNavigationMotion.buttonHoverSpring) {
                isHovered = hovering
            }
        }
        .help(tr("新建歌单（右键可导入外部歌单）"))
        .accessibilityLabel(tr("新建歌单"))
    }

    @ViewBuilder
    private var plusSurface: some View {
        let icon = Image(systemName: "plus")
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(isHovered ? Color.primary : Color.secondary)
            .frame(width: 24, height: 24)
            .contentShape(.circle)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            icon
                .background(Color.primary.opacity(isHovered ? 0.08 : 0.0), in: .circle)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            fallbackPlusSurface(icon)
        }
        #else
        fallbackPlusSurface(icon)
        #endif
    }

    private func fallbackPlusSurface<Content: View>(_ icon: Content) -> some View {
        icon
            .background(
                Color.primary.opacity(isHovered ? 0.09 : 0.045),
                in: .circle
            )
            .overlay {
                Circle()
                    .strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? (isHovered ? 0.24 : 0.12) : (isHovered ? 0.56 : 0.34)),
                        lineWidth: 0.6
                    )
            }
    }
}

// MARK: - Shared Liquid Glass Row Pill & Floating Sidebar Surface

private struct DesktopSidebarRowHighlightBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    let isSelected: Bool
    let isHovered: Bool
    let selectionNamespace: Namespace.ID

    var body: some View {
        ZStack {
            if isSelected {
                selectedPill
                    .matchedGeometryEffect(id: "sidebarActivePill", in: selectionNamespace)
            } else if isHovered {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.048))
            }
        }
    }

    @ViewBuilder
    private var selectedPill: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.075))
                .glassEffect(.regular.tint(Color.primary.opacity(0.04)), in: .rect(cornerRadius: 10))
        } else {
            fallbackSelectedPill
        }
        #else
        fallbackSelectedPill
        #endif
    }

    private var fallbackSelectedPill: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.088))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.20 : 0.56),
                                Color.primary.opacity(0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.6
                    )
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.04), radius: 3, y: 1)
    }
}

private struct DesktopSidebarGlassSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        let radius = DesktopMainWindowMetrics.sidebarCornerRadius
        if reduceTransparency {
            content
                .background(
                    Color(nsColor: .controlBackgroundColor),
                    in: .rect(cornerRadius: radius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                }
                .opacity(appearsActive ? 1.0 : 0.88)
        } else {
            glassBody(content: content, radius: radius)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.30 : 0.09),
                    radius: 16,
                    x: 0,
                    y: 6
                )
                .opacity(appearsActive ? 1.0 : 0.88)
        }
    }

    @ViewBuilder
    private func glassBody(content: Content, radius: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                content
                    .clipShape(.rect(cornerRadius: radius, style: .continuous))
                    .glassEffect(.regular, in: .rect(cornerRadius: radius))
            }
        } else {
            fallbackGlassBody(content: content, radius: radius)
        }
        #else
        fallbackGlassBody(content: content, radius: radius)
        #endif
    }

    private func fallbackGlassBody(content: Content, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(colorScheme == .dark ? Color.black.opacity(0.14) : Color.white.opacity(0.46))
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.08 : 0.24),
                                Color.white.opacity(0.01)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.28 : 0.62),
                            Color.primary.opacity(0.07)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
            }
    }
}

private struct DesktopSidebarSubtlePressStyle: ButtonStyle {
    let reduceMotion: Bool
    var pressedScale: CGFloat = 0.98

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(reduceMotion ? nil : DesktopNavigationMotion.buttonPressSpring, value: configuration.isPressed)
    }
}

// MARK: - Sidebar Playlist Create / Rename / Delete Models & Liquid Glass Sheets

private enum SidebarPlaylistRenameTarget: Identifiable {
    case cloud(QipaoPlaylist)
    case local(StoredPlaylist)

    var id: String {
        switch self {
        case let .cloud(pl): "cloud:\(pl.id)"
        case let .local(list): "local:\(list.id)"
        }
    }

    var currentName: String {
        switch self {
        case let .cloud(pl): pl.title
        case let .local(list): list.name
        }
    }
}

private enum SidebarPlaylistDeleteTarget {
    case cloudCreated(QipaoPlaylist)
    case cloudCollected(QipaoPlaylist)
    case localCreated(StoredPlaylist)

    var dialogTitle: String {
        switch self {
        case let .cloudCreated(pl):
            return localized("确定要删除歌单「%@」吗？", pl.localizedTitle)
        case let .cloudCollected(pl):
            return localized("确定要取消收藏「%@」吗？", pl.localizedTitle)
        case let .localCreated(list):
            return localized("确定要删除本机歌单「%@」吗？", list.name)
        }
    }

    var dialogMessage: String {
        switch self {
        case .cloudCreated:
            return tr("删除后将同步从汽水音乐云端移除，不可恢复。")
        case .cloudCollected:
            return tr("取消收藏后，该歌单将从你的「收藏的歌单」列表中移除。")
        case .localCreated:
            return tr("仅移除本机歌单分组，已导入的本地音频文件不会被删除。")
        }
    }

    var confirmLabel: String {
        switch self {
        case .cloudCreated, .localCreated:
            return tr("删除歌单")
        case .cloudCollected:
            return tr("取消收藏")
        }
    }
}

private struct DesktopSidebarCreatePlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    let onOpenExternalImporter: () -> Void

    @State private var name = ""
    @FocusState private var isFieldFocused: Bool

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Text(tr("新建歌单"))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                DesktopSidebarSheetGlassIconButton(systemImage: "xmark", reduceMotion: reduceMotion) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }

            Text(tr("输入歌单名称，创建后将同步保存至汽水音乐云端。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField(tr("请输入歌单名称"), text: $name)
                .focused($isFieldFocused)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    Color.primary.opacity(isFieldFocused ? 0.065 : 0.04),
                    in: .rect(cornerRadius: 10, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isFieldFocused ? MusicTint.accent.opacity(0.65) : Color.primary.opacity(0.11),
                            lineWidth: isFieldFocused ? 1.0 : 0.6
                        )
                }
                .onSubmit(commitCreate)

            HStack(spacing: 10) {
                DesktopSidebarSheetGlassActionButton(
                    title: tr("导入外部歌单…"),
                    systemImage: "square.and.arrow.down",
                    isProminent: false,
                    reduceMotion: reduceMotion
                ) {
                    onOpenExternalImporter()
                }

                Spacer(minLength: 8)

                DesktopSidebarSheetGlassActionButton(
                    title: tr("取消"),
                    systemImage: nil,
                    isProminent: false,
                    reduceMotion: reduceMotion
                ) {
                    dismiss()
                }

                DesktopSidebarSheetGlassActionButton(
                    title: tr("创建"),
                    systemImage: "plus",
                    isProminent: true,
                    isDisabled: trimmedName.isEmpty,
                    reduceMotion: reduceMotion,
                    action: commitCreate
                )
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 392)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            isFieldFocused = true
        }
    }

    private func commitCreate() {
        let targetName = trimmedName
        guard !targetName.isEmpty else { return }
        let cat = catalog
        let lib = library
        Task {
            await cat.createCloudPlaylist(named: targetName, library: lib)
        }
        dismiss()
    }
}

private struct DesktopSidebarRenamePlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    let target: SidebarPlaylistRenameTarget
    @State private var name: String
    @FocusState private var isFieldFocused: Bool

    init(target: SidebarPlaylistRenameTarget) {
        self.target = target
        _name = State(initialValue: target.currentName)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Text(tr("重命名歌单"))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                DesktopSidebarSheetGlassIconButton(systemImage: "xmark", reduceMotion: reduceMotion) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }

            TextField(tr("请输入新歌单名称"), text: $name)
                .focused($isFieldFocused)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    Color.primary.opacity(isFieldFocused ? 0.065 : 0.04),
                    in: .rect(cornerRadius: 10, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isFieldFocused ? MusicTint.accent.opacity(0.65) : Color.primary.opacity(0.11),
                            lineWidth: isFieldFocused ? 1.0 : 0.6
                        )
                }
                .onSubmit(commitRename)

            HStack(spacing: 10) {
                Spacer()

                DesktopSidebarSheetGlassActionButton(
                    title: tr("取消"),
                    systemImage: nil,
                    isProminent: false,
                    reduceMotion: reduceMotion
                ) {
                    dismiss()
                }

                DesktopSidebarSheetGlassActionButton(
                    title: tr("保存"),
                    systemImage: "checkmark",
                    isProminent: true,
                    isDisabled: trimmedName.isEmpty,
                    reduceMotion: reduceMotion,
                    action: commitRename
                )
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 356)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            isFieldFocused = true
        }
    }

    private func commitRename() {
        let updated = trimmedName
        guard !updated.isEmpty else { return }
        switch target {
        case let .cloud(pl):
            let cat = catalog
            Task {
                await cat.updateCloudPlaylist(
                    playlistID: pl.id,
                    name: updated,
                    description: pl.desc,
                    isPrivate: pl.isPrivate
                )
            }
        case let .local(list):
            library.renamePlaylist(id: list.id, name: updated)
        }
        dismiss()
    }
}

private struct DesktopSidebarSheetGlassIconButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let systemImage: String
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            let glyph = Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                .frame(width: 26, height: 26)
                .contentShape(.circle)

            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                glyph
                    .background(Color.primary.opacity(isHovered ? 0.08 : 0.0), in: .circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            } else {
                fallback(glyph)
            }
            #else
            fallback(glyph)
            #endif
        }
        .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion, pressedScale: 0.92))
        .onHover { isHovered = $0 }
    }

    private func fallback<Content: View>(_ glyph: Content) -> some View {
        glyph
            .background(.ultraThinMaterial, in: .circle)
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.56), lineWidth: 0.6)
            }
    }
}

private struct DesktopSidebarSheetGlassActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let systemImage: String?
    let isProminent: Bool
    var isDisabled: Bool = false
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if isProminent {
                Button(action: action) {
                    labelContent(prominentFallbackText: false)
                }
                .buttonStyle(.glassProminent)
                .tint(MusicTint.accent)
                .disabled(isDisabled)
            } else {
                Button(action: action) {
                    labelContent(prominentFallbackText: false)
                }
                .buttonStyle(.glass)
                .disabled(isDisabled)
            }
        } else {
            fallbackButton
        }
        #else
        fallbackButton
        #endif
    }

    private func labelContent(prominentFallbackText: Bool) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 12.5, weight: isProminent ? .semibold : .medium))
        }
        .foregroundStyle(prominentFallbackText ? Color.white : Color.primary)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
    }

    private var fallbackButton: some View {
        Button(action: action) {
            labelContent(prominentFallbackText: isProminent)
                .padding(.horizontal, 6)
                .frame(height: 30)
                .background {
                    if isProminent {
                        Capsule()
                            .fill(MusicTint.accent.opacity(isDisabled ? 0.42 : (isHovered ? 0.92 : 1.0)))
                    } else {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay {
                                Capsule()
                                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0.04))
                            }
                    }
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isProminent ? 0.36 : (colorScheme == .dark ? 0.24 : 0.56)),
                                    Color.primary.opacity(0.08)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.65
                        )
                }
                .contentShape(.capsule)
        }
        .buttonStyle(DesktopSidebarSubtlePressStyle(reduceMotion: reduceMotion, pressedScale: 0.96))
        .onHover { isHovered = $0 }
        .disabled(isDisabled)
    }
}

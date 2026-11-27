import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Native macOS Profile page (`个人主页`), faithful to Qishui Music (`Me`) and Apple Music HIG.
/// Open canvas header without boxed hero cards, colored-icon KPI bento grids, or pill clutter.
struct DesktopProfilePane: View {
    private enum SectionTab: String, CaseIterable, Identifiable {
        case playlists = "歌单"
        case collections = "收藏"
        case recent = "历史播放"
        case following = "关注"
        case followers = "粉丝"

        var id: String { rawValue }
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: SectionTab = .playlists
    @State private var confirmsLogout = false
    @State private var showsLikedPraiseAlert = false
    @State private var isRefreshing = false

    @State private var followingItems: [QishuiFollowItem] = []
    @State private var followerItems: [QishuiFollowItem] = []
    @State private var isLoadingFollows = false

    private let accountService = QishuiAccountService()

    private var totalListenSeconds: Int {
        let serverOrCloudBase = max(
            session.stats?.listenDurationSeconds ?? 0,
            catalog.cloudHistoryListenSeconds
        )
        let combined = serverOrCloudBase + library.liveListenSeconds
        return max(combined, library.totalListenTime)
    }

    private var listenHoursAndMinutes: (hours: Int, minutes: Int) {
        let secs = max(0, totalListenSeconds)
        return (secs / 3600, (secs % 3600) / 60)
    }

    private var favorites: [any Playable] {
        DesktopPanes.favorites(model)
    }

    private var recentTracks: [any Playable] {
        DesktopPanes.recent(model)
    }

    private var createdPlaylists: [QishuiPlaylist] {
        let myID = session.profile?.id
        if let myID, !myID.isEmpty {
            let owned = catalog.cloudPlaylists.filter { $0.owner?.id == myID || $0.isFavoritePlaylist }
            if !owned.isEmpty { return owned }
        }
        return catalog.cloudPlaylists
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                profileHeader
                    .padding(.bottom, 22)

                tabBar
                    .padding(.bottom, 24)

                tabContent
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 36)
        }
        .navigationTitle("个人主页")
        .task(id: "\(selectedTab.rawValue)|\(session.profile?.id ?? "")") {
            await loadFollowTabIfNeeded()
        }
        .alert("获赞详情", isPresented: $showsLikedPraiseAlert) {
            Button("知道啦", role: .cancel) {}
        } message: {
            let praised = session.stats?.allCommentsLikedDetail?.count ?? 0
            Text("你分享的音乐及评论共获得了 \(praised) 次赞。")
        }
        .confirmationDialog(
            "确定要退出汽水音乐登录吗？",
            isPresented: $confirmsLogout,
            titleVisibility: .visible
        ) {
            Button("退出登录", role: .destructive) {
                let appModel = model
                Task { await appModel.signOut() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前账号的登录凭证、试听缓存与封面缓存将被清理。")
        }
    }

    // MARK: - Open Canvas Header (No Container Box, No Pill Clutter)

    private var profileHeader: some View {
        HStack(alignment: .center, spacing: 22) {
            DesktopAccountMark(size: 80)
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                }

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    Text(session.profile?.displayName ?? "汽水音乐用户")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if session.vipTier != .none {
                        QishuiProfileVIPBadge(tier: session.vipTier, size: .small)
                    }
                }

                statsAndListeningLine

                let metaText = metadataSummaryLine
                if !metaText.isEmpty {
                    Text(metaText)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                if let sig = session.profile?.signature?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !sig.isEmpty {
                    Text(sig)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 1)
                }
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
                Button {
                    guard !isRefreshing else { return }
                    isRefreshing = true
                    Task {
                        await session.verifySessionAndLoadProfile()
                        catalog.syncAll(into: library)
                        await loadFollowTabIfNeeded(force: true)
                        try? await Task.sleep(for: .milliseconds(450))
                        isRefreshing = false
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                        .animation(
                            isRefreshing && !reduceMotion
                                ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                : .default,
                            value: isRefreshing
                        )
                        .frame(width: 28, height: 28)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help("刷新资料")

                Button("退出登录") {
                    confirmsLogout = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var statsAndListeningLine: some View {
        let hm = listenHoursAndMinutes

        return HStack(alignment: .firstTextBaseline, spacing: 18) {
            clickableStat(
                count: session.stats?.countFollowing ?? 0,
                label: "关注"
            ) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    selectedTab = .following
                }
            }

            clickableStat(
                count: session.stats?.countFollower ?? 0,
                label: "粉丝"
            ) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    selectedTab = .followers
                }
            }

            clickableStat(
                count: session.stats?.allCommentsLikedDetail?.count ?? 0,
                label: "获赞"
            ) {
                showsLikedPraiseAlert = true
            }

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 11)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("累计听歌")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 2)

                Text("\(hm.hours)")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText(value: Double(hm.hours)))
                Text("小时")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 2)

                Text("\(hm.minutes)")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText(value: Double(hm.minutes)))
                Text("分钟")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("累计听歌 \(hm.hours) 小时 \(hm.minutes) 分钟")
        }
    }

    private func clickableStat(count: Int, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Self.formatCompactCount(count))
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var metadataSummaryLine: String {
        guard let profile = session.profile else { return "" }
        var parts: [String] = []

        let g = profile.gender?.uppercased()
        if let age = profile.age, age > 0 {
            if g == "MALE" {
                parts.append("男 · \(age)岁")
            } else if g == "FEMALE" {
                parts.append("女 · \(age)岁")
            } else {
                parts.append("\(age)岁")
            }
        } else if g == "MALE" {
            parts.append("男")
        } else if g == "FEMALE" {
            parts.append("女")
        }

        if let locs = profile.displayLocations?.filter({ !$0.isEmpty }), !locs.isEmpty {
            parts.append(locs.joined(separator: " "))
        }
        if let school = profile.school, !school.isEmpty {
            parts.append(school)
        }
        if let douyinID = profile.douyinID, !douyinID.isEmpty {
            parts.append("抖音号 \(douyinID)")
        }
        if let reg = profile.lunaRegisterTime, reg > 1_500_000_000 {
            let days = max(1, Int((Date().timeIntervalSince1970 - Double(reg)) / 86_400))
            parts.append("村龄 \(days) 天")
        }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: - Underline Tab Strip

    private var tabBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 26) {
                ForEach(SectionTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            selectedTab = tab
                        }
                    } label: {
                        VStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(tab.rawValue)
                                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)

                                if let countText = badgeCount(for: tab) {
                                    Text(countText)
                                        .font(.system(size: 11.5).monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Capsule()
                                .fill(isSelected ? MusicTint.accent : Color.clear)
                                .frame(width: 20, height: 2.5)
                        }
                        .padding(.top, 2)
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

    private func badgeCount(for tab: SectionTab) -> String? {
        switch tab {
        case .playlists:
            let total = createdPlaylists.count + (createdPlaylists.contains(where: \.isFavoritePlaylist) ? 0 : 1)
            return total > 0 ? "\(total)" : nil
        case .collections:
            return catalog.mixedCollections.isEmpty ? nil : "\(catalog.mixedCollections.count)"
        case .recent:
            return recentTracks.isEmpty ? nil : "\(recentTracks.count)"
        case .following:
            let c = session.stats?.countFollowing ?? followingItems.count
            return c > 0 ? "\(c)" : nil
        case .followers:
            let c = session.stats?.countFollower ?? followerItems.count
            return c > 0 ? "\(c)" : nil
        }
    }

    // MARK: - Tab Contents

    @ViewBuilder private var tabContent: some View {
        switch selectedTab {
        case .playlists:
            playlistsSection
        case .collections:
            collectionsSection
        case .recent:
            recentTracksSection
        case .following:
            followListSection(items: followingItems, emptyTitle: "暂无关注")
        case .followers:
            followListSection(items: followerItems, emptyTitle: "暂无粉丝")
        }
    }

    private var playlistsSection: some View {
        let nonFavoritePlaylists = createdPlaylists.filter { !$0.isFavoritePlaylist }
        let favPlaylist = createdPlaylists.first(where: \.isFavoritePlaylist)

        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150, maximum: 205), spacing: 24)],
            alignment: .leading,
            spacing: 22
        ) {
            // Built-in "我喜欢的音乐" card first, matching Qishui `Me` (`is-favorite: z.type === 1`)
            DesktopMediaCard(
                title: "我喜欢的音乐",
                subtitle: "\(max(favorites.count, favPlaylist?.countTracks ?? 0)) 首",
                artwork: favPlaylist?.coverURL != nil
                    ? .url(favPlaylist?.coverURL)
                    : (favorites.first.map { .track($0) } ?? .glyph("heart.fill"))
            ) {
                model.ui.selection = .liked
            } playAction: {
                if let first = favorites.first {
                    player.play(first, in: favorites)
                }
            }

            ForEach(nonFavoritePlaylists) { pl in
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

    @ViewBuilder private var collectionsSection: some View {
        if catalog.mixedCollections.isEmpty {
            ContentUnavailableView(
                "暂无收藏的歌单与专辑",
                systemImage: "square.stack",
                description: Text("你在汽水音乐收藏的歌单与专辑将自动同步到这里。")
            )
            .padding(.top, 48)
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150, maximum: 205), spacing: 24)],
                alignment: .leading,
                spacing: 22
            ) {
                ForEach(catalog.mixedCollections) { item in
                    if let pl = item.playlist {
                        DesktopMediaCard(
                            title: pl.title,
                            subtitle: pl.countTracks.map { "歌单 · \($0) 首" } ?? "收藏歌单",
                            artwork: .url(pl.coverURL)
                        ) {
                            model.ui.navigate(to: .cloudPlaylist(pl))
                        } playAction: {
                            Task { await playCloudPlaylist(pl) }
                        }
                    } else if let alb = item.album {
                        DesktopMediaCard(
                            title: alb.name,
                            subtitle: alb.artistDisplayName.isEmpty ? "收藏专辑" : "专辑 · \(alb.artistDisplayName)",
                            artwork: .url(alb.coverURL)
                        ) {
                            model.ui.navigate(to: .album(alb))
                        }
                    } else if let art = item.artist {
                        DesktopMediaCard(
                            title: art.name,
                            subtitle: art.countTracks.map { "歌手 · \($0) 首歌曲" } ?? "关注的歌手",
                            artwork: .url(art.avatarURL)
                        ) {
                            model.ui.navigate(to: .artist(art))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var recentTracksSection: some View {
        if recentTracks.isEmpty {
            ContentUnavailableView(
                "暂无播放记录",
                systemImage: "clock"
            )
            .padding(.top, 48)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button {
                        if let first = recentTracks.first {
                            player.play(first, in: recentTracks)
                        }
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MusicTint.accent)
                    .controlSize(.regular)

                    Spacer()
                }

                LazyVStack(spacing: 2) {
                    ForEach(Array(recentTracks.prefix(100).enumerated()), id: \.element.uniqueId) { idx, track in
                        DesktopTrackRow(
                            track: track,
                            index: idx,
                            tracks: recentTracks,
                            showsArtwork: true
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder private func followListSection(items: [QishuiFollowItem], emptyTitle: String) -> some View {
        if isLoadingFollows && items.isEmpty {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
        } else if items.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: "person.2")
                .padding(.top, 48)
        } else {
            LazyVStack(spacing: 2) {
                ForEach(items) { item in
                    ProfileFollowRow(item: item) {
                        if let art = item.navigableArtist, !art.id.isEmpty {
                            model.ui.navigate(to: .artist(art))
                        } else if let usr = item.user, !usr.id.isEmpty {
                            model.ui.navigate(to: .user(usr))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Data Loading

    private func loadFollowTabIfNeeded(force: Bool = false) async {
        guard let userID = session.profile?.id, !userID.isEmpty else { return }
        switch selectedTab {
        case .following:
            guard force || followingItems.isEmpty else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowingList(userID: userID, count: 60) {
                followingItems = resp.followItems ?? []
            }
        case .followers:
            guard force || followerItems.isEmpty else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowerList(userID: userID, count: 60) {
                followerItems = resp.followItems ?? []
            }
        default:
            break
        }
    }

    private func playCloudPlaylist(_ pl: QishuiPlaylist) async {
        guard let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
              let first = detail.tracks.first else { return }
        library.upsertQishuiTracks(detail.tracks)
        player.play(first, in: detail.tracks)
    }

    private static func formatCompactCount(_ count: Int) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000.0)
        }
        if count >= 10_000 {
            return String(format: "%.1fw", Double(count) / 10_000.0)
        }
        return "\(count)"
    }
}

private struct ProfileFollowRow: View {
    let item: QishuiFollowItem
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let isNavigable = item.navigableArtist != nil || (item.user?.id.isEmpty == false)

        Button(action: action) {
            HStack(spacing: 12) {
                DesktopArtworkView(url: item.avatarURL, side: 44, cornerRadius: 22)
                    .frame(width: 44, height: 44)
                    .clipShape(.circle)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.displayName)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let vip = item.user?.vipTier, vip != .none {
                            QishuiProfileVIPBadge(tier: vip, size: .compact)
                        }
                    }

                    if let sub = item.subtitle, !sub.isEmpty {
                        Text(sub)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 12)

                if isNavigable {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 58)
            .background(
                isHovered ? Color.primary.opacity(0.045) : Color.clear,
                in: .rect(cornerRadius: 8, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isNavigable)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Public Qishui User Profile Page (`/user/:id`)

struct DesktopUserDetail: View {
    private enum PublicTab: String, CaseIterable, Identifiable {
        case playlists = "歌单"
        case collections = "收藏"
        case following = "关注"
        case followers = "粉丝"

        var id: String { rawValue }
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let initialProfile: QishuiUserProfile

    @State private var fullProfile: QishuiUserProfile?
    @State private var stats: QishuiUserStats?
    @State private var isFollowing = false
    @State private var selectedTab: PublicTab = .playlists
    @State private var playlists: [QishuiPlaylist] = []
    @State private var collections: [QishuiMixedCollectionItem] = []
    @State private var followingItems: [QishuiFollowItem] = []
    @State private var followerItems: [QishuiFollowItem] = []
    @State private var isLoading = true
    @State private var isLoadingFollows = false

    private let accountService = QishuiAccountService()

    private var profile: QishuiUserProfile {
        fullProfile ?? initialProfile
    }

    private var isMe: Bool {
        !profile.id.isEmpty && profile.id == session.profile?.id
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.bottom, 22)

                tabBar
                    .padding(.bottom, 24)

                tabBody
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 36)
        }
        .navigationTitle(Text(profile.displayName))
        .task(id: initialProfile.id) {
            await loadAll()
        }
        .task(id: "\(selectedTab.rawValue)|\(initialProfile.id)") {
            await loadFollowsIfNeeded()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 22) {
            DesktopArtworkView(url: profile.bestAvatarURL, side: 80, cornerRadius: 40)
                .frame(width: 80, height: 80)
                .clipShape(.circle)
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                }

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    Text(profile.displayName.isEmpty ? "汽水音乐用户" : profile.displayName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if profile.vipTier != .none {
                        QishuiProfileVIPBadge(tier: profile.vipTier, size: .small)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    statButton(count: stats?.countFollowing ?? 0, label: "关注") {
                        selectedTab = .following
                    }
                    statButton(count: stats?.countFollower ?? 0, label: "粉丝") {
                        selectedTab = .followers
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(stats?.allCommentsLikedDetail?.count ?? 0)")
                            .font(.system(size: 14, weight: .medium).monospacedDigit())
                        Text("获赞")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }

                let meta = metadataLine
                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                if let sig = profile.signature?.trimmingCharacters(in: .whitespacesAndNewlines), !sig.isEmpty {
                    Text(sig)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 1)
                }
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
                if let artist = profile.artistBrief, !artist.id.isEmpty {
                    Button {
                        model.ui.navigate(to: .artist(artist))
                    } label: {
                        Label("歌手页", systemImage: "music.mic")
                    }
                    .buttonStyle(.bordered)
                }

                if !isMe && !profile.id.isEmpty {
                    Button {
                        toggleFollow()
                    } label: {
                        Label(
                            isFollowing ? "已关注" : "关注",
                            systemImage: isFollowing ? "checkmark" : "plus"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isFollowing ? .secondary : MusicTint.accent)
                }

                Button {
                    let uid = profile.id
                    let uname = profile.displayName
                    Task {
                        await catalog.copyShareLink(
                            itemType: "user",
                            itemID: uid,
                            title: uname
                        )
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .help("复制用户主页分享链接")
            }
            .controlSize(.regular)
        }
    }

    private func statButton(count: Int, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(count)")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let locs = profile.displayLocations?.filter({ !$0.isEmpty }), !locs.isEmpty {
            parts.append(locs.joined(separator: " "))
        }
        if let school = profile.school, !school.isEmpty {
            parts.append(school)
        }
        if let douyin = profile.douyinID, !douyin.isEmpty {
            parts.append("抖音号 \(douyin)")
        }
        return parts.joined(separator: "  ·  ")
    }

    private var tabBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 26) {
                ForEach(PublicTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            selectedTab = tab
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Text(tab.rawValue)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color.primary : Color.secondary)

                            Capsule()
                                .fill(isSelected ? MusicTint.accent : Color.clear)
                                .frame(width: 20, height: 2.5)
                        }
                        .padding(.top, 2)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            Divider().opacity(0.6)
        }
    }

    @ViewBuilder private var tabBody: some View {
        switch selectedTab {
        case .playlists:
            if isLoading && playlists.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 48)
            } else if playlists.isEmpty {
                ContentUnavailableView("暂无公开歌单", systemImage: "music.note.list")
                    .padding(.top, 44)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150, maximum: 205), spacing: 24)],
                    alignment: .leading,
                    spacing: 22
                ) {
                    ForEach(playlists) { pl in
                        DesktopMediaCard(
                            title: pl.title,
                            subtitle: pl.countTracks.map { "\($0) 首" },
                            artwork: .url(pl.coverURL)
                        ) {
                            model.ui.navigate(to: .cloudPlaylist(pl))
                        } playAction: {
                            Task {
                                if let det = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                   let first = det.tracks.first {
                                    library.upsertQishuiTracks(det.tracks)
                                    player.play(first, in: det.tracks)
                                }
                            }
                        }
                    }
                }
            }

        case .collections:
            if isLoading && collections.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 48)
            } else if collections.isEmpty {
                ContentUnavailableView("暂无公开收藏", systemImage: "square.stack")
                    .padding(.top, 44)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150, maximum: 205), spacing: 24)],
                    alignment: .leading,
                    spacing: 22
                ) {
                    ForEach(collections) { item in
                        if let pl = item.playlist {
                            DesktopMediaCard(
                                title: pl.title,
                                subtitle: pl.countTracks.map { "歌单 · \($0) 首" } ?? "收藏歌单",
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            }
                        } else if let alb = item.album {
                            DesktopMediaCard(
                                title: alb.name,
                                subtitle: alb.artistDisplayName.isEmpty ? "收藏专辑" : "专辑 · \(alb.artistDisplayName)",
                                artwork: .url(alb.coverURL)
                            ) {
                                model.ui.navigate(to: .album(alb))
                            }
                        } else if let art = item.artist {
                            DesktopMediaCard(
                                title: art.name,
                                subtitle: "关注的歌手",
                                artwork: .url(art.avatarURL)
                            ) {
                                model.ui.navigate(to: .artist(art))
                            }
                        }
                    }
                }
            }

        case .following:
            publicFollowRows(items: followingItems, emptyTitle: "暂无公开关注")

        case .followers:
            publicFollowRows(items: followerItems, emptyTitle: "暂无粉丝")
        }
    }

    @ViewBuilder private func publicFollowRows(items: [QishuiFollowItem], emptyTitle: String) -> some View {
        if isLoadingFollows && items.isEmpty {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 48)
        } else if items.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: "person.2").padding(.top, 44)
        } else {
            LazyVStack(spacing: 2) {
                ForEach(items) { item in
                    ProfileFollowRow(item: item) {
                        if let art = item.navigableArtist, !art.id.isEmpty {
                            model.ui.navigate(to: .artist(art))
                        } else if let usr = item.user, !usr.id.isEmpty {
                            model.ui.navigate(to: .user(usr))
                        }
                    }
                }
            }
        }
    }

    private func toggleFollow() {
        let next = !isFollowing
        isFollowing = next
        let uid = profile.id
        let uname = profile.displayName
        catalog.showToast(next ? "已关注「\(uname)」" : "已取消关注「\(uname)」")
        Task {
            try? await accountService.setUserFollowed(userID: uid, followed: next)
        }
    }

    private func loadAll() async {
        let uid = initialProfile.id
        guard !uid.isEmpty else {
            isLoading = false
            return
        }
        isLoading = true
        isFollowing = initialProfile.isFollowing ?? false
        defer { isLoading = false }

        async let infoTask = try? accountService.getUserInfo(userID: uid)
        async let plTask = try? accountService.getUserPlaylists(userID: uid, count: 60)
        async let colTask = try? accountService.getUserMixedCollections(userID: uid, count: 80)

        let (infoResp, fetchedPlaylists, fetchedCollections) = await (infoTask, plTask, colTask)
        if let infoResp {
            if let u = infoResp.userInfo, !u.id.isEmpty {
                fullProfile = u
            }
            stats = infoResp.userStats
            if let f = infoResp.isFollowing {
                isFollowing = f
            }
        }
        playlists = fetchedPlaylists ?? []
        collections = fetchedCollections?.mixedCollections ?? []
    }

    private func loadFollowsIfNeeded() async {
        let uid = initialProfile.id
        guard !uid.isEmpty else { return }
        switch selectedTab {
        case .following:
            guard followingItems.isEmpty else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowingList(userID: uid, count: 60) {
                followingItems = resp.followItems ?? []
            }
        case .followers:
            guard followerItems.isEmpty else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowerList(userID: uid, count: 60) {
                followerItems = resp.followItems ?? []
            }
        default:
            break
        }
    }
}

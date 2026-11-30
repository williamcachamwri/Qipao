import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

/// 个人主页与公开用户主页视图。
struct DesktopProfilePane: View {
    private enum SectionTab: String, CaseIterable, Identifiable {
        case playlists = "歌单"
        case musicWall = "听歌排行"
        case collections = "收藏"
        case recent = "历史播放"
        case following = "关注"
        case followers = "粉丝"

        var id: String { rawValue }
        var displayTitle: String { tr(rawValue) }
    }

    /// 关注与粉丝双来源场景类型。
    fileprivate enum RelationScene: Int, CaseIterable, Identifiable, Hashable {
        case qipao = 2
        case douyin = 1

        var id: Self { self }
        var title: String { tr(self == .qipao ? "汽水音乐" : "抖音同步") }
    }

    fileprivate struct TopArtistMetric: Identifiable {
        var id: String { artist.id }
        let artist: QipaoArtist
        let score: Int
        let trackCount: Int
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: SectionTab = .playlists
    @State private var confirmsLogout = false
    @State private var showsEditProfile = false
    @State private var showsLikedPraiseAlert = false
    @State private var showsListenCalibration = false
    @State private var isListenStatHovered = false
    @State private var isRefreshing = false
    @State private var isClaimingVIP = false

    @State private var followingScene: RelationScene = .qipao
    @State private var followerScene: RelationScene = .qipao
    @State private var didAutoSelectFollowScene = false
    @State private var followingItems: [RelationScene: [QipaoFollowItem]] = [:]
    @State private var followingCursor: [RelationScene: String] = [:]
    @State private var followingHasMore: [RelationScene: Bool] = [:]
    @State private var followerItems: [RelationScene: [QipaoFollowItem]] = [:]
    @State private var followerCursor: [RelationScene: String] = [:]
    @State private var followerHasMore: [RelationScene: Bool] = [:]
    @State private var isLoadingFollows = false

    @State private var cachedFavorites: [any Playable] = []
    @State private var cachedRecentTracks: [any Playable] = []
    @State private var cachedCreatedPlaylists: [QipaoPlaylist] = []
    @State private var cachedTopArtists: [TopArtistMetric] = []

    private let accountService = QipaoAccountService()

    private static let groupedIntegerFormatter: NumberFormatter = {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        return fmt
    }()

    private var profileCollectionsFingerprint: String {
        "\(session.profile?.id ?? "")|\(catalog.cloudPlaylists.count)|\(catalog.likedTracks.count)|\(catalog.musicWallTracks.count)|\(catalog.cloudRecentTracks.count)|\(library.favorites.count)|\(library.recentlyPlayed.count)"
    }

    private var totalListenSeconds: Int {
        let serverSeconds = session.stats?.listenDurationSeconds ?? catalog.musicWallListenSeconds
        return library.effectiveTotalListenSeconds(
            serverSeconds: serverSeconds,
            cloudEstimateSeconds: catalog.cloudHistoryListenSeconds
        )
    }

    private var listenHoursAndMinutes: (hours: Int, minutes: Int) {
        let secs = max(0, totalListenSeconds)
        return (secs / 3600, (secs % 3600) / 60)
    }

    private func rebuildProfileCaches() {
        cachedFavorites = DesktopPanes.favorites(model)
        cachedRecentTracks = DesktopPanes.recent(model)

        let myID = session.profile?.id
        if let myID, !myID.isEmpty {
            let owned = catalog.cloudPlaylists.filter { $0.owner?.id == myID || $0.isFavoritePlaylist }
            cachedCreatedPlaylists = owned.isEmpty ? catalog.cloudPlaylists : owned
        } else {
            cachedCreatedPlaylists = catalog.cloudPlaylists
        }

        var bucket: [String: (artist: QipaoArtist, score: Int, trackIDs: Set<String>)] = [:]
        func ingest(_ list: [QipaoTrack], weight: Int) {
            for track in list {
                for art in track.artists ?? [] where !art.id.isEmpty && !art.name.isEmpty {
                    var entry = bucket[art.id] ?? (artist: art, score: 0, trackIDs: [])
                    if entry.artist.urlAvatar == nil, art.urlAvatar != nil {
                        entry.artist = art
                    }
                    entry.score += weight
                    entry.trackIDs.insert(track.id)
                    bucket[art.id] = entry
                }
            }
        }
        ingest(catalog.musicWallTracks, weight: 4)
        ingest(catalog.likedTracks, weight: 2)
        ingest(Array(catalog.cloudRecentTracks.prefix(80)), weight: 1)

        cachedTopArtists = bucket.values
            .map { TopArtistMetric(artist: $0.artist, score: $0.score, trackCount: $0.trackIDs.count) }
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.trackCount > $1.trackCount
            }
            .prefix(8)
            .map { $0 }
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        profileScrollContainer
            .navigationTitle(Text(tr("个人主页")))
            .onAppear {
                rebuildProfileCaches()
                applyDefaultRelationScenesIfNeeded()
            }
            .onChange(of: profileCollectionsFingerprint) { _, _ in
                rebuildProfileCaches()
            }
            .onChange(of: session.stats) { _, _ in
                applyDefaultRelationScenesIfNeeded()
            }
            .onChange(of: selectedTab) { _, _ in
                applyDefaultRelationScenesIfNeeded()
            }
            .task(id: "\(selectedTab.rawValue)|\(followingScene.rawValue)|\(followerScene.rawValue)|\(session.profile?.id ?? "")") {
                await loadFollowTabIfNeeded()
            }
            .alert(tr("获赞详情"), isPresented: $showsLikedPraiseAlert) {
                Button(tr("知道啦"), role: .cancel) {}
            } message: {
                let praised = session.stats?.allCommentsLikedDetail?.count ?? 0
                Text(tr("你分享的音乐及评论共获得了 \(praised) 次赞。"))
            }
            .confirmationDialog(
                tr("确定要退出汽水音乐登录吗？"),
                isPresented: $confirmsLogout,
                titleVisibility: .visible
            ) {
                Button(tr("退出登录"), role: .destructive) {
                    let appModel = model
                    Task { await appModel.signOut() }
                }
                Button(tr("取消"), role: .cancel) {}
            } message: {
                Text(tr("当前账号的登录凭证、试听缓存与封面缓存将被清理。"))
            }
            .sheet(isPresented: $showsEditProfile) {
                DesktopEditProfileSheet()
                    .environmentObject(session)
                    .environmentObject(catalog)
            }
    }

    @ViewBuilder
    private var profileScrollContainer: some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                profileHeader
                    .padding(.bottom, 22)

                tabBar
                    .padding(.bottom, 24)

                tabContent
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity, alignment: .leading)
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

    // MARK: - 个人主页顶部身份与操作区

    private var profileHeader: some View {
        HStack(alignment: .top, spacing: 24) {
            ZStack(alignment: .bottomTrailing) {
                DesktopAccountMark(size: 96)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.7)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

                Circle()
                    .fill(Color(red: 0.298, green: 0.788, blue: 0.122))
                    .frame(width: 14, height: 14)
                    .overlay {
                        Circle()
                            .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 2.5)
                    }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 9) {
                    Text(session.profile?.displayName ?? tr("汽水音乐用户"))
                        .font(.system(size: 25, weight: .bold))
                        .kerning(-0.4)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if session.vipTier != .none {
                        QipaoProfileVIPBadge(tier: session.vipTier, size: .small)
                    }

                    Spacer(minLength: 16)

                    SurfaceGlassContainer(spacing: 8) {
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
                                    .font(.system(size: 12, weight: .semibold))
                                    .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                                    .animation(
                                        isRefreshing && !reduceMotion
                                            ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                            : .default,
                                        value: isRefreshing
                                    )
                            }
                            .buttonStyle(SurfaceGlassCircleButtonStyle(size: 31))
                            .help(tr("刷新资料"))

                            Button {
                                model.ui.showsAICreationStudioSheet = true
                            } label: {
                                Label(tr("AI 创作"), systemImage: "sparkles")
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, minHeight: 31))

                            Button {
                                guard !isClaimingVIP else { return }
                                isClaimingVIP = true
                                Task {
                                    await catalog.claimFreeDailyVIP(session: session)
                                    isClaimingVIP = false
                                }
                            } label: {
                                let vipText = catalog.freeVIPStatus?.formattedExpiryDate.map { "VIP · \($0)" } ?? "免费领 VIP"
                                HStack(spacing: 4) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(QipaoBrandTokens.vipGold)
                                    Text(tr(isClaimingVIP ? "领取中…" : vipText))
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, minHeight: 31))
                            .disabled(isClaimingVIP)
                            .help(tr("查看或领取汽水每日免费 VIP 畅听权益"))

                            Button {
                                model.ui.showsListeningReportSheet = true
                            } label: {
                                Label(tr("听歌报告"), systemImage: "chart.bar.xaxis")
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, minHeight: 31))

                            Button {
                                showsEditProfile = true
                            } label: {
                                Text(tr("编辑资料"))
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, minHeight: 31))

                            Button {
                                confirmsLogout = true
                            } label: {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(MusicTint.accent)
                            }
                            .buttonStyle(SurfaceGlassCircleButtonStyle(size: 31))
                            .help(tr("退出登录"))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                statsAndListeningLine

                let metaText = metadataSummaryLine
                if !metaText.isEmpty {
                    Text(metaText)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let sig = session.profile?.signature?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !sig.isEmpty {
                    Text(sig)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var statsAndListeningLine: some View {
        let hm = listenHoursAndMinutes
        let serverSeconds = session.stats?.listenDurationSeconds ?? catalog.musicWallListenSeconds
        let serverHasExact = (serverSeconds ?? 0) > 0

        return HStack(alignment: .firstTextBaseline, spacing: 18) {
            clickableStat(
                count: session.stats?.countFollowing ?? 0,
                label: tr("关注")
            ) {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                    selectedTab = .following
                }
            }

            clickableStat(
                count: session.stats?.countFollower ?? 0,
                label: tr("粉丝")
            ) {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                    selectedTab = .followers
                }
            }

            clickableStat(
                count: session.stats?.allCommentsLikedDetail?.count ?? 0,
                label: tr("获赞")
            ) {
                showsLikedPraiseAlert = true
            }

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 11)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }

            Button {
                showsListenCalibration = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(tr("累计听歌"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.trailing, 2)

                    Text(Self.formatGroupedInteger(hm.hours))
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .contentTransition(.numericText(value: Double(hm.hours)))
                    Text(tr("小时"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.trailing, 2)

                    Text("\(hm.minutes)")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .contentTransition(.numericText(value: Double(hm.minutes)))
                    Text(tr("分钟"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !library.hasCalibratedListenDuration && !serverHasExact {
                        Text(tr("同步App时长"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                            .lineLimit(1)
                            .padding(.leading, 4)
                    } else if isListenStatHovered {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 3)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentShape(.rect)
            }
            .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 7))
            .onHover { isListenStatHovered = $0 }
            .help(tr("点击校准或同步汽水音乐手机 App 累计/年度听歌时长"))
            .popover(isPresented: $showsListenCalibration, arrowEdge: .bottom) {
                ListenDurationCalibrationPopover(
                    initialHours: hm.hours,
                    initialMinutes: hm.minutes,
                    serverSyncedSeconds: serverSeconds,
                    weekListenSeconds: session.stats?.weekListenDurationSeconds,
                    serverSubtitle: session.stats?.listenDurationSubtitle,
                    hasCalibration: library.hasCalibratedListenDuration,
                    onSave: { h, m in
                        library.setCalibratedListenDuration(hours: h, minutes: m)
                        showsListenCalibration = false
                        catalog.showToast("已同步累计听歌时长：\(h) 小时 \(m) 分钟")
                    },
                    onReset: {
                        library.clearCalibratedListenDuration()
                        showsListenCalibration = false
                        catalog.showToast("已恢复自动统计时长")
                    }
                )
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(tr("累计听歌 \(hm.hours) 小时 \(hm.minutes) 分钟")))

            Spacer(minLength: 0)
        }
    }

    private static func formatGroupedInteger(_ value: Int) -> String {
        groupedIntegerFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func clickableStat(count: Int, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Self.formatCompactCount(count))
                    .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(.rect)
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 7))
    }

    private var metadataSummaryLine: String {
        guard let profile = session.profile else { return "" }
        let lang = AppLocalization.shared.language
        var parts: [String] = []

        let g = profile.gender?.uppercased()
        if let age = profile.age, age > 0 {
            if g == "MALE" {
                parts.append(tr("男 · \(age)岁"))
            } else if g == "FEMALE" {
                parts.append(tr("女 · \(age)岁"))
            } else {
                parts.append(tr("\(age)岁"))
            }
        } else if g == "MALE" {
            parts.append(tr("男"))
        } else if g == "FEMALE" {
            parts.append(tr("女"))
        }

        if let locs = profile.displayLocations?.filter({ !$0.isEmpty }), !locs.isEmpty {
            let locJoined = locs.joined(separator: " ")
            parts.append(lang == .zhHant ? QipaoL10n.toTraditionalChinese(locJoined) : locJoined)
        }
        if let school = profile.school, !school.isEmpty {
            parts.append(lang == .zhHant ? QipaoL10n.toTraditionalChinese(school) : school)
        }
        if let douyinID = profile.douyinID, !douyinID.isEmpty {
            parts.append(tr("抖音号 \(douyinID)"))
        }
        if let reg = profile.lunaRegisterTime, reg > 1_500_000_000 {
            let days = max(1, Int((Date().timeIntervalSince1970 - Double(reg)) / 86_400))
            parts.append(tr("村龄 \(days) 天"))
        }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: - 分栏胶囊切换条

    private var tabBar: some View {
        SurfaceGlassContainer(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SectionTab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.08)) {
                                selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(tab.displayTitle)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)

                                if let countText = badgeCount(for: tab) {
                                    Text(countText)
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .opacity(0.76)
                                        .lineLimit(1)
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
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
                .padding(.vertical, 2)
            }
        }
    }

    private func badgeCount(for tab: SectionTab) -> String? {
        switch tab {
        case .playlists:
            let total = cachedCreatedPlaylists.count + (cachedCreatedPlaylists.contains(where: \.isFavoritePlaylist) ? 0 : 1)
            return total > 0 ? "\(total)" : nil
        case .musicWall:
            return catalog.musicWallTracks.isEmpty ? nil : "\(catalog.musicWallTracks.count)"
        case .collections:
            return catalog.mixedCollections.isEmpty ? nil : "\(catalog.mixedCollections.count)"
        case .recent:
            return cachedRecentTracks.isEmpty ? nil : "\(cachedRecentTracks.count)"
        case .following:
            let fallback = followingItems[.qipao]?.count ?? 0
            let c = session.stats?.countFollowing ?? fallback
            return c > 0 ? "\(c)" : nil
        case .followers:
            let fallback = followerItems[.qipao]?.count ?? 0
            let c = session.stats?.countFollower ?? fallback
            return c > 0 ? "\(c)" : nil
        }
    }

    // MARK: - 分栏内容主体

    @ViewBuilder private var tabContent: some View {
        switch selectedTab {
        case .playlists:
            playlistsSection
        case .musicWall:
            musicWallSection
        case .collections:
            collectionsSection
        case .recent:
            recentTracksSection
        case .following:
            dualSceneFollowSection(
                scene: $followingScene,
                qipaoCount: session.stats?.countLunaFollowing,
                douyinCount: session.stats.map(\.countDouyinFollowing),
                items: followingItems[followingScene] ?? [],
                hasMore: followingHasMore[followingScene] ?? false,
                emptyTitle: followingScene == .qipao ? "暂无汽水关注" : "暂无抖音关注同步",
                onLoadMore: { Task { await loadMoreFollows(isFollowingTab: true) } }
            )
        case .followers:
            dualSceneFollowSection(
                scene: $followerScene,
                qipaoCount: session.stats?.countLunaFollower,
                douyinCount: session.stats.map(\.countDouyinFollower),
                items: followerItems[followerScene] ?? [],
                hasMore: followerHasMore[followerScene] ?? false,
                emptyTitle: followerScene == .qipao ? "暂无汽水粉丝" : "暂无抖音粉丝同步",
                onLoadMore: { Task { await loadMoreFollows(isFollowingTab: false) } }
            )
        }
    }

    private var playlistsSection: some View {
        let nonFavoritePlaylists = cachedCreatedPlaylists.filter { !$0.isFavoritePlaylist }
        let favPlaylist = cachedCreatedPlaylists.first(where: \.isFavoritePlaylist)

        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 24)],
            alignment: .leading,
            spacing: 22
        ) {
            DesktopMediaCard(
                title: tr("我喜欢的音乐"),
                subtitle: tr("\(max(cachedFavorites.count, favPlaylist?.countTracks ?? 0)) 首"),
                artwork: favPlaylist?.coverURL != nil
                    ? .url(favPlaylist?.coverURL)
                    : (cachedFavorites.first.map { .track($0) } ?? .glyph("heart.fill"))
            ) {
                model.ui.selection = .liked
            } playAction: {
                if let first = cachedFavorites.first {
                    model.player.play(first, in: cachedFavorites)
                }
            }

            if !catalog.aiCreations.isEmpty {
                let author = session.profile?.displayName ?? "汽水 AI 创作"
                DesktopMediaCard(
                    title: tr("我的 AI 创作"),
                    subtitle: tr("\(catalog.aiCreations.count) 首原创"),
                    artwork: catalog.aiCreations.first?.resolvedCoverURL.map { .url($0) } ?? .glyph("sparkles")
                ) {
                    model.ui.showsAICreationStudioSheet = true
                } playAction: {
                    let aiPlayables = catalog.aiCreations
                        .filter(\.isPlayableReady)
                        .map { $0.asPlayableTrack(fallbackAuthor: author) }
                    if let first = aiPlayables.first {
                        catalog.aiCreationService.registerStreams(for: catalog.aiCreations, authorName: author)
                        library.upsertQipaoTracks(aiPlayables)
                        model.player.play(first, in: aiPlayables)
                    } else {
                        model.ui.showsAICreationStudioSheet = true
                    }
                }
            }

            ForEach(nonFavoritePlaylists) { pl in
                DesktopMediaCard(
                    title: pl.localizedTitle,
                    subtitle: pl.countTracks.map { pl.isPrivate == true ? tr("隐私 · \($0) 首") : tr("\($0) 首") },
                    artwork: .url(pl.coverURL)
                ) {
                    model.ui.navigate(to: .cloudPlaylist(pl))
                } playAction: {
                    Task { await playCloudPlaylist(pl) }
                }
            }
        }
    }

    @ViewBuilder private var musicWallSection: some View {
        let weeklyDuration = session.listenStats?.resolvedListenDuration?.weekDuration
            ?? session.stats?.weekListenDurationSeconds
        let weeklyRank = session.listenStats?.resolvedListenDuration?.weekRank
        let durationLikes = session.listenStats?.resolvedListenDuration?.likeCount
        let friendRows = session.listenStats?.friendRankings?.rankings ?? []
        let topArtists = cachedTopArtists

        if catalog.musicWallTracks.isEmpty && friendRows.isEmpty && (weeklyDuration ?? 0) == 0 {
            ContentUnavailableView(
                tr("暂无听歌排行"),
                systemImage: "chart.bar",
                description: Text(tr("多听几首喜欢的歌，你的常听歌曲排行榜会自动生成。"))
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            VStack(alignment: .leading, spacing: 26) {
                if (weeklyDuration ?? 0) > 0 || (weeklyRank ?? 0) > 0 || !catalog.musicWallTracks.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 28) {
                        if let w = weeklyDuration, w > 0 {
                            let wh = w / 3600
                            let wm = (w % 3600) / 60
                            editorialStatBlock(
                                label: tr("本周听歌"),
                                value: wh > 0 ? tr("\(wh) 小时 \(wm) 分钟") : tr("\(max(1, wm)) 分钟")
                            )
                        }

                        if let r = weeklyRank, r > 0 {
                            editorialStatBlock(
                                label: tr("好友周榜排名"),
                                value: "#\(r)"
                            )
                        }

                        if let likes = durationLikes, likes > 0 {
                            editorialStatBlock(
                                label: tr("周榜获赞"),
                                value: "\(likes)"
                            )
                        }

                        if !catalog.musicWallTracks.isEmpty {
                            editorialStatBlock(
                                label: tr("常听上榜歌曲"),
                                value: tr("\(catalog.musicWallTracks.count) 首")
                            )
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .surfaceLiquidGlass(
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous),
                        shadowRadius: 6,
                        shadowY: 2
                    )
                }

                if !topArtists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tr("最常听歌手"))
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(.primary)

                        SurfaceGlassContainer(spacing: 12) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(Array(topArtists.enumerated()), id: \.element.artist.id) { idx, entry in
                                        Button {
                                            model.ui.navigate(to: .artist(entry.artist))
                                        } label: {
                                            HStack(spacing: 10) {
                                                Text(String(format: "%02d", idx + 1))
                                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(idx == 0 ? MusicTint.accent : Color.secondary.opacity(0.65))

                                                DesktopArtworkView(url: entry.artist.avatarURL, side: 38, cornerRadius: 19)
                                                    .frame(width: 38, height: 38)
                                                    .clipShape(.circle)

                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(entry.artist.name)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)

                                                    Text(tr("\(entry.trackCount) 首常听"))
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .surfaceLiquidGlass(
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous),
                                                interactive: true,
                                                shadowRadius: 4,
                                                shadowY: 2
                                            )
                                        }
                                        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 12, showsHoverSurface: false))
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }

                if !friendRows.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(tr("好友听歌周榜"))
                                .font(.system(size: 15.5, weight: .bold))
                            Spacer()
                            if let total = session.listenStats?.friendRankings?.total, total > 0 {
                                Text(tr("共 \(total) 位好友"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        VStack(spacing: 3) {
                            ForEach(Array(friendRows.prefix(15).enumerated()), id: \.element.id) { idx, row in
                                FriendWeeklyRankRow(
                                    index: row.rank ?? (idx + 1),
                                    item: row,
                                    myUserID: session.profile?.id,
                                    onNavigate: {
                                        if let art = row.userArtistInfo?.artistBrief, !art.id.isEmpty {
                                            model.ui.navigate(to: .artist(art))
                                        } else if let usr = row.userBrief, !usr.id.isEmpty {
                                            model.ui.navigate(to: .user(usr))
                                        }
                                    },
                                    onToggleLike: {
                                        let targetID = row.userBrief?.id ?? row.id
                                        Task { await session.toggleFriendListenDurationLike(userID: targetID) }
                                    }
                                )
                            }
                        }
                    }
                }

                if !catalog.musicWallTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Button {
                                if let first = catalog.musicWallTracks.first {
                                    model.player.play(first, in: catalog.musicWallTracks)
                                }
                            } label: {
                                Label(tr("播放常听排行"), systemImage: "play.fill")
                            }
                            .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 136, height: 36))

                            if !catalog.musicWallTags.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(catalog.musicWallTags, id: \.self) { tag in
                                            Text(tr(tag))
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .surfaceLiquidGlass(in: Capsule(), shadowRadius: 2, shadowY: 1)
                                        }
                                    }
                                }
                            }

                            Spacer()
                        }

                        LazyVStack(spacing: 2) {
                            ForEach(Array(catalog.musicWallTracks.enumerated()), id: \.element.id) { idx, track in
                                DesktopTrackRow(
                                    track: track,
                                    index: idx,
                                    tracks: catalog.musicWallTracks,
                                    showsArtwork: true,
                                    displayNumber: String(format: "%02d", idx + 1)
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private func editorialStatBlock(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .bold).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }

    @ViewBuilder private var collectionsSection: some View {
        if catalog.mixedCollections.isEmpty {
            ContentUnavailableView(
                tr("暂无收藏的歌单与专辑"),
                systemImage: "square.stack",
                description: Text(tr("你在汽水音乐收藏的歌单与专辑将自动同步到这里。"))
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 24)],
                alignment: .leading,
                spacing: 22
            ) {
                ForEach(catalog.mixedCollections) { item in
                    if let pl = item.playlist {
                        DesktopMediaCard(
                            title: pl.localizedTitle,
                            subtitle: pl.countTracks.map { tr("歌单 · \($0) 首") } ?? tr("收藏歌单"),
                            artwork: .url(pl.coverURL)
                        ) {
                            model.ui.navigate(to: .cloudPlaylist(pl))
                        } playAction: {
                            Task { await playCloudPlaylist(pl) }
                        }
                    } else if let alb = item.album {
                        DesktopMediaCard(
                            title: alb.name,
                            subtitle: alb.artistDisplayName.isEmpty ? tr("收藏专辑") : tr("专辑 · \(alb.artistDisplayName)"),
                            artwork: .url(alb.coverURL)
                        ) {
                            model.ui.navigate(to: .album(alb))
                        }
                    } else if let art = item.artist {
                        DesktopMediaCard(
                            title: art.name,
                            subtitle: art.countTracks.map { tr("歌手 · \($0) 首歌曲") } ?? tr("关注的歌手"),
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

    @ViewBuilder private var recentTracksSection: some View {
        let recent = cachedRecentTracks
        if recent.isEmpty {
            ContentUnavailableView(
                tr("暂无播放记录"),
                systemImage: "clock"
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                SurfaceGlassContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            if let first = recent.first {
                                model.player.setShuffled(true)
                                model.player.play(first, in: recent)
                            }
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .buttonStyle(SurfaceGlassCircleButtonStyle(size: 36))
                        .help(tr("随机播放"))

                        Button {
                            if let first = recent.first {
                                model.player.play(first, in: recent)
                            }
                        } label: {
                            Label(tr("播放全部"), systemImage: "play.fill")
                        }
                        .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 124, height: 36))

                        Spacer()
                    }
                }

                LazyVStack(spacing: 2) {
                    ForEach(Array(recent.prefix(120).enumerated()), id: \.element.uniqueId) { idx, track in
                        DesktopTrackRow(
                            track: track,
                            index: idx,
                            tracks: recent,
                            showsArtwork: true
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder private func dualSceneFollowSection(
        scene: Binding<RelationScene>,
        qipaoCount: Int? = nil,
        douyinCount: Int? = nil,
        items: [QipaoFollowItem],
        hasMore: Bool,
        emptyTitle: String,
        onLoadMore: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SurfaceGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(RelationScene.allCases) { sc in
                        let isSel = scene.wrappedValue == sc
                        let cnt = sc == .qipao ? qipaoCount : douyinCount
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
                                scene.wrappedValue = sc
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(sc.title)
                                    .font(.system(size: 12.5, weight: isSel ? .semibold : .medium))
                                if let cnt {
                                    Text("\(cnt)")
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .opacity(0.78)
                                }
                            }
                        }
                        .buttonStyle(
                            SurfaceGlassChipButtonStyle(
                                isSelected: isSel,
                                tint: MusicTint.accent,
                                horizontalPadding: 13,
                                verticalPadding: 5.5
                            )
                        )
                    }

                    Spacer()
                }
            }

            if isLoadingFollows && items.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
            } else if items.isEmpty {
                ContentUnavailableView(tr(emptyTitle), systemImage: "person.2")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 3) {
                    ForEach(items) { item in
                        ProfileFollowRow(
                            item: item,
                            myUserID: session.profile?.id,
                            onNavigate: {
                                if let art = item.navigableArtist, !art.id.isEmpty {
                                    model.ui.navigate(to: .artist(art))
                                } else if let usr = item.user, !usr.id.isEmpty {
                                    model.ui.navigate(to: .user(usr))
                                }
                            },
                            onToggleFollow: {
                                Task { await toggleItemFollow(item) }
                            }
                        )
                    }
                }

                if hasMore {
                    HStack {
                        Spacer()
                        Button {
                            onLoadMore()
                        } label: {
                            Text(tr(isLoadingFollows ? "正在加载…" : "加载更多"))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 18, verticalPadding: 7, minHeight: 33))
                        .disabled(isLoadingFollows)
                        Spacer()
                    }
                    .padding(.top, 10)
                }
            }
        }
    }

    // MARK: - 关系列表与歌单异步加载

    private func applyDefaultRelationScenesIfNeeded() {
        guard !didAutoSelectFollowScene,
              let st = session.stats,
              (st.countFollowing != nil || st.countFollower != nil) else { return }
        didAutoSelectFollowScene = true
        if (st.countLunaFollowing ?? 0) == 0 && st.countDouyinFollowing > 0 {
            followingScene = .douyin
        }
        if (st.countLunaFollower ?? 0) == 0 && st.countDouyinFollower > 0 {
            followerScene = .douyin
        }
    }

    private func loadFollowTabIfNeeded(force: Bool = false) async {
        guard let userID = session.profile?.id, !userID.isEmpty else { return }
        switch selectedTab {
        case .following:
            let sc = followingScene
            guard force || (followingItems[sc]?.isEmpty ?? true) else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowingList(userID: userID, cursor: "", count: 50, scene: sc.rawValue) {
                followingItems[sc] = resp.followItems ?? []
                followingCursor[sc] = resp.cursor ?? ""
                followingHasMore[sc] = resp.hasMore ?? false
            }
        case .followers:
            let sc = followerScene
            guard force || (followerItems[sc]?.isEmpty ?? true) else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowerList(userID: userID, cursor: "", count: 50, scene: sc.rawValue) {
                followerItems[sc] = resp.followItems ?? []
                followerCursor[sc] = resp.cursor ?? ""
                followerHasMore[sc] = resp.hasMore ?? false
            }
        default:
            break
        }
    }

    private func loadMoreFollows(isFollowingTab: Bool) async {
        guard let userID = session.profile?.id, !userID.isEmpty, !isLoadingFollows else { return }
        isLoadingFollows = true
        defer { isLoadingFollows = false }

        if isFollowingTab {
            let sc = followingScene
            guard followingHasMore[sc] == true else { return }
            let cur = followingCursor[sc] ?? ""
            guard let resp = try? await accountService.getFollowingList(userID: userID, cursor: cur, count: 50, scene: sc.rawValue) else { return }
            let current = followingItems[sc] ?? []
            let seen = Set(current.map(\.id))
            followingItems[sc] = current + (resp.followItems ?? []).filter { !seen.contains($0.id) }
            followingCursor[sc] = resp.cursor ?? ""
            followingHasMore[sc] = resp.hasMore ?? false
        } else {
            let sc = followerScene
            guard followerHasMore[sc] == true else { return }
            let cur = followerCursor[sc] ?? ""
            guard let resp = try? await accountService.getFollowerList(userID: userID, cursor: cur, count: 50, scene: sc.rawValue) else { return }
            let current = followerItems[sc] ?? []
            let seen = Set(current.map(\.id))
            followerItems[sc] = current + (resp.followItems ?? []).filter { !seen.contains($0.id) }
            followerCursor[sc] = resp.cursor ?? ""
            followerHasMore[sc] = resp.hasMore ?? false
        }
    }

    private func toggleItemFollow(_ item: QipaoFollowItem) async {
        if let artist = item.navigableArtist, !artist.id.isEmpty, item.user == nil {
            await catalog.toggleArtistCollected(artist)
            return
        }
        guard let uid = item.user?.id, !uid.isEmpty else { return }
        let targetFollow = !item.isFollowedByMe
        mutateFollowItem(id: item.id) { row in
            row.followStatus = targetFollow ? 1 : 0
        }
        do {
            try await accountService.setUserFollowed(userID: uid, followed: targetFollow)
            catalog.showToast(targetFollow ? "已关注「\(item.displayName)」" : "已取消关注「\(item.displayName)」")
        } catch {
            mutateFollowItem(id: item.id) { row in
                row.followStatus = targetFollow ? 0 : 1
            }
        }
    }

    private func mutateFollowItem(id: String, _ update: (inout QipaoFollowItem) -> Void) {
        for sc in RelationScene.allCases {
            if var list = followingItems[sc] {
                for idx in list.indices where list[idx].id == id { update(&list[idx]) }
                followingItems[sc] = list
            }
            if var list = followerItems[sc] {
                for idx in list.indices where list[idx].id == id { update(&list[idx]) }
                followerItems[sc] = list
            }
        }
    }

    private func playCloudPlaylist(_ pl: QipaoPlaylist) async {
        guard let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
              let first = detail.tracks.first else { return }
        library.upsertQipaoTracks(detail.tracks)
        model.player.play(first, in: detail.tracks)
    }

    fileprivate static func formatCompactCount(_ count: Int) -> String {
        switch QipaoL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 {
                return String(format: "%.1fM", Double(count) / 1_000_000.0)
            }
            if count >= 1_000 {
                return String(format: "%.1fK", Double(count) / 1_000.0)
            }
            return "\(count)"
        case .zhHant:
            if count >= 100_000_000 {
                return String(format: "%.1f億", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1f萬", Double(count) / 100_000_000.0)
            }
            return "\(count)"
        case .zhHans:
            if count >= 100_000_000 {
                return String(format: "%.1f亿", Double(count) / 100_000_000.0)
            }
            if count >= 10_000 {
                return String(format: "%.1fw", Double(count) / 10_000.0)
            }
            return "\(count)"
        }
    }
}

// MARK: - 累计听歌时长同步校准弹窗

private struct ListenDurationCalibrationPopover: View {
    let serverSyncedSeconds: Int?
    let weekListenSeconds: Int?
    let serverSubtitle: String?
    let hasCalibration: Bool
    let onSave: (Int, Int) -> Void
    let onReset: () -> Void

    @State private var hoursString: String
    @State private var minutesString: String

    init(
        initialHours: Int,
        initialMinutes: Int,
        serverSyncedSeconds: Int? = nil,
        weekListenSeconds: Int? = nil,
        serverSubtitle: String? = nil,
        hasCalibration: Bool,
        onSave: @escaping (Int, Int) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.serverSyncedSeconds = serverSyncedSeconds
        self.weekListenSeconds = weekListenSeconds
        self.serverSubtitle = serverSubtitle
        self.hasCalibration = hasCalibration
        self.onSave = onSave
        self.onReset = onReset
        _hoursString = State(initialValue: initialHours > 0 ? "\(initialHours)" : "")
        _minutesString = State(initialValue: "\(initialMinutes)")
    }

    var body: some View {
        let lang = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("同步汽水音乐累计听歌时长"))
                .font(.system(size: 14.5, weight: .bold))

            if let srv = serverSyncedSeconds, srv > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    if let sub = serverSubtitle, !sub.isEmpty {
                        Text(lang == .zhHant ? QipaoL10n.toTraditionalChinese(sub) : tr(sub))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MusicTint.accent)
                    }
                    if let week = weekListenSeconds, week > 0 {
                        let wh = week / 3600
                        let wm = (week % 3600) / 60
                        Text(tr("本周听歌 \(wh) 小时 \(wm) 分钟"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(tr("由于汽水音乐 PC 接口在海外网络未下发手机端的年度/历史总听歌时长，你可填入手机 App「我的」页面显示的时长，此后 Mac 端每一分钟播放都会在此基础上实时累加。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    TextField("1500", text: $hoursString)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(width: 88)
                        .surfaceLiquidGlass(in: RoundedRectangle(cornerRadius: 8, style: .continuous), shadowRadius: 2, shadowY: 1)
                    Text(tr("小时"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    TextField("0", text: $minutesString)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(width: 66)
                        .surfaceLiquidGlass(in: RoundedRectangle(cornerRadius: 8, style: .continuous), shadowRadius: 2, shadowY: 1)
                    Text(tr("分钟"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }

            SurfaceGlassContainer(spacing: 8) {
                HStack {
                    if hasCalibration {
                        Button {
                            onReset()
                        } label: {
                            Text(tr("恢复自动估算"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 11, verticalPadding: 5, minHeight: 28))
                    }

                    Spacer()

                    Button {
                        let h = max(0, Int(hoursString.filter(\.isNumber)) ?? 0)
                        let m = min(59, max(0, Int(minutesString.filter(\.isNumber)) ?? 0))
                        onSave(h, m)
                    } label: {
                        Text(tr("保存同步"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .buttonStyle(
                        SurfaceGlassPillButtonStyle(
                            prominent: true,
                            tint: MusicTint.accent,
                            horizontalPadding: 14,
                            verticalPadding: 5,
                            minHeight: 28
                        )
                    )
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18)
        .frame(width: 344)
    }
}

private struct ProfileFollowRow: View {
    @EnvironmentObject private var catalog: QipaoCatalogController

    let item: QipaoFollowItem
    var myUserID: String? = nil
    let onNavigate: () -> Void
    var onToggleFollow: (() -> Void)? = nil

    private var isSelf: Bool {
        guard let myUserID, !myUserID.isEmpty else { return false }
        return item.user?.id == myUserID
    }

    private var isFollowed: Bool {
        if let artist = item.navigableArtist, !artist.id.isEmpty, item.user == nil {
            return catalog.isArtistCollected(artist.id)
        }
        return item.isFollowedByMe
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let isNavigable = item.navigableArtist != nil || (item.user?.id.isEmpty == false)

        HStack(spacing: 12) {
            Button(action: onNavigate) {
                HStack(spacing: 12) {
                    DesktopArtworkView(url: item.avatarURL, side: 44, cornerRadius: 22)
                        .frame(width: 44, height: 44)
                        .clipShape(.circle)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.displayName)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if let vip = item.user?.vipTier, vip != .none {
                                QipaoProfileVIPBadge(tier: vip, size: .compact)
                            }
                        }

                        if let sub = item.subtitle, !sub.isEmpty {
                            Text(tr(sub))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 12)
                }
                .padding(.vertical, 6)
                .contentShape(.rect)
            }
            .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 9))
            .disabled(!isNavigable)

            if let onToggleFollow, !isSelf {
                Button(action: onToggleFollow) {
                    Text(isFollowed ? tr(item.resolvedFollowStatus == 2 ? "互相关注" : "已关注") : item.followButtonTitle)
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(
                    SurfaceGlassChipButtonStyle(
                        isSelected: !isFollowed,
                        tint: MusicTint.accent,
                        horizontalPadding: 12,
                        verticalPadding: 5
                    )
                )
            } else if isNavigable {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 56)
    }
}

private struct FriendWeeklyRankRow: View {
    let index: Int
    let item: QipaoMyListenStatsResponse.FriendRankingItem
    let myUserID: String?
    let onNavigate: () -> Void
    let onToggleLike: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var weekDurationLabel: String {
        let secs = max(0, item.weekDuration ?? 0)
        let h = secs / 3600
        let m = (secs % 3600) / 60
        if h > 0 {
            return tr("\(h) 小时 \(m) 分钟")
        }
        return tr("\(max(1, m)) 分钟")
    }

    var body: some View {
        let isSelf = (myUserID != nil && item.userBrief?.id == myUserID)
        let liked = item.likedByMe ?? false
        let likeCount = item.likedCount ?? 0

        HStack(spacing: 12) {
            Text(String(format: "%02d", index))
                .font(.system(size: 12, weight: index <= 3 ? .semibold : .regular, design: .monospaced))
                .foregroundStyle(index <= 3 ? MusicTint.accent : Color.secondary)
                .frame(width: 24, alignment: .leading)

            Button(action: onNavigate) {
                HStack(spacing: 10) {
                    DesktopArtworkView(url: item.avatarURL, side: 38, cornerRadius: 19)
                        .frame(width: 38, height: 38)
                        .clipShape(.circle)

                    HStack(spacing: 6) {
                        Text(item.displayName)
                            .font(.system(size: 13.5, weight: isSelf ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if isSelf {
                            Text(tr("我"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.07), in: .capsule)
                        }

                        if let vip = item.userBrief?.vipTier, vip != .none {
                            QipaoProfileVIPBadge(tier: vip, size: .compact)
                        }
                    }

                    Spacer(minLength: 10)
                }
                .padding(.vertical, 5)
                .contentShape(.rect)
            }
            .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 8))

            Text(weekDurationLabel)
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)

            Button(action: onToggleLike) {
                HStack(spacing: 4) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(liked ? MusicTint.accent : .secondary)
                        .symbolEffect(.bounce.up.byLayer, options: .speed(1.3), value: liked && !reduceMotion)
                    if likeCount > 0 {
                        Text("\(likeCount)")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(liked ? MusicTint.accent : .secondary)
                    }
                }
            }
            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 9, verticalPadding: 4))
            .help(tr("为本周听歌时长点赞"))
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 50)
    }
}

// MARK: - 公开用户个人主页详情视图

struct DesktopUserDetail: View {
    private enum PublicTab: String, CaseIterable, Identifiable {
        case playlists = "歌单"
        case collections = "收藏"
        case following = "关注"
        case followers = "粉丝"

        var id: String { rawValue }
        var displayTitle: String { tr(rawValue) }
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let initialProfile: QipaoUserProfile

    @State private var fullProfile: QipaoUserProfile?
    @State private var stats: QipaoUserStats?
    @State private var isFollowing = false
    @State private var isBlocked = false
    @State private var selectedTab: PublicTab = .playlists
    @State private var followingScene: DesktopProfilePane.RelationScene = .qipao
    @State private var followerScene: DesktopProfilePane.RelationScene = .qipao
    @State private var playlists: [QipaoPlaylist] = []
    @State private var collections: [QipaoMixedCollectionItem] = []
    @State private var cachedCreatorVideos: [QipaoTrack] = []
    @State private var followingItems: [DesktopProfilePane.RelationScene: [QipaoFollowItem]] = [:]
    @State private var followingCursor: [DesktopProfilePane.RelationScene: String] = [:]
    @State private var followingHasMore: [DesktopProfilePane.RelationScene: Bool] = [:]
    @State private var followerItems: [DesktopProfilePane.RelationScene: [QipaoFollowItem]] = [:]
    @State private var followerCursor: [DesktopProfilePane.RelationScene: String] = [:]
    @State private var followerHasMore: [DesktopProfilePane.RelationScene: Bool] = [:]
    @State private var isLoading = true
    @State private var isLoadingFollows = false

    private let accountService = QipaoAccountService()

    private var profile: QipaoUserProfile {
        fullProfile ?? initialProfile
    }

    private var isMe: Bool {
        !profile.id.isEmpty && profile.id == session.profile?.id
    }

    private var creatorVideosFingerprint: String {
        "\(profile.id)|\(profile.displayName)|\(catalog.listenDouyinTracks.count)|\(catalog.videoFeedTracks.count)|\(catalog.myPublishedVideos.count)"
    }

    private func refreshCreatorVideos() {
        cachedCreatorVideos = catalog.discoveredVideos(forUserID: profile.id, nickname: profile.displayName)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                userHeroHeader
                    .padding(.bottom, 24)

                tabBar
                    .padding(.bottom, 24)

                tabBody
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 42)
        }
        .navigationTitle(Text(profile.displayName))
        .onAppear {
            refreshCreatorVideos()
        }
        .onChange(of: creatorVideosFingerprint) { _, _ in
            refreshCreatorVideos()
        }
        .task(id: initialProfile.id) {
            await loadAll()
        }
        .task(id: "\(selectedTab.rawValue)|\(followingScene.rawValue)|\(followerScene.rawValue)|\(initialProfile.id)") {
            await loadFollowsIfNeeded()
        }
    }

    // 用户圆形头像、数据统计与操作按钮栏
    private var userHeroHeader: some View {
        let creatorVideos = cachedCreatorVideos
        let canQuickPlay = !playlists.isEmpty || !creatorVideos.isEmpty

        return HStack(alignment: .center, spacing: 28) {
            DesktopArtworkView(url: profile.bestAvatarURL, side: 152, cornerRadius: 76)
                .frame(width: 152, height: 152)
                .clipShape(.circle)
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.20), radius: 16, y: 8)

            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 8) {
                    Text(profile.displayName.isEmpty ? tr("汽水音乐用户") : profile.displayName)
                        .font(.system(size: 28, weight: .bold))
                        .kerning(-0.5)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if profile.vipTier != .none {
                        QipaoProfileVIPBadge(tier: profile.vipTier, size: .small)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    statButton(count: stats?.countFollowing ?? 0, label: tr("关注")) {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                            selectedTab = .following
                        }
                    }
                    statButton(count: stats?.countFollower ?? 0, label: tr("粉丝")) {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0)) {
                            selectedTab = .followers
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(DesktopProfilePane.formatCompactCount(stats?.allCommentsLikedDetail?.count ?? 0))
                            .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                        Text(tr("获赞"))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                let meta = metadataLine
                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let sig = profile.signature?.trimmingCharacters(in: .whitespacesAndNewlines), !sig.isEmpty {
                    Text(sig)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // 用户主页核心液态玻璃操作按钮行
                SurfaceGlassContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        if !isMe && !profile.id.isEmpty {
                            Button {
                                toggleFollow()
                            } label: {
                                Image(systemName: isFollowing ? "checkmark" : "plus")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(isFollowing ? MusicTint.accent : Color.primary)
                                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            }
                            .buttonStyle(
                                SurfaceGlassCircleButtonStyle(
                                    size: 40,
                                    tint: isFollowing ? MusicTint.accent.opacity(0.14) : nil
                                )
                            )
                            .help(tr(isFollowing ? "已关注（点击取消关注）" : "关注该用户"))
                        }

                        if canQuickPlay {
                            Button {
                                Task { await quickPlayUserTopCollection(videos: creatorVideos) }
                            } label: {
                                Label(tr("播放"), systemImage: "play.fill")
                            }
                            .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 132, height: 40))
                        }

                        if let artist = profile.artistBrief, !artist.id.isEmpty {
                            Button {
                                model.ui.navigate(to: .artist(artist))
                            } label: {
                                Label(tr("歌手页"), systemImage: "music.mic")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 7, minHeight: 40))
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
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .buttonStyle(SurfaceGlassCircleButtonStyle(size: 40))
                        .help(tr("复制用户主页分享链接"))

                        if !isMe && !profile.id.isEmpty {
                            Menu {
                                Button(
                                    tr(isBlocked ? "解除拉黑该用户" : "拉黑该用户"),
                                    systemImage: isBlocked ? "hand.raised" : "hand.raised.slash",
                                    role: isBlocked ? nil : .destructive
                                ) {
                                    let targetBlocked = !isBlocked
                                    isBlocked = targetBlocked
                                    if targetBlocked { isFollowing = false }
                                    let uid = profile.id
                                    let uname = profile.displayName
                                    Task {
                                        await catalog.setAccountBlocked(id: uid, itemType: "user", name: uname, blocked: targetBlocked)
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(width: 40, height: 40)
                                    .contentShape(.circle)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .frame(width: 40, height: 40)
                            .surfaceLiquidGlass(in: Circle(), interactive: true, shadowRadius: 5, shadowY: 2)
                        }
                    }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func quickPlayUserTopCollection(videos: [QipaoTrack]) async {
        if let firstPl = playlists.first,
           let det = try? await catalog.playlistService.getPlaylistDetail(playlistID: firstPl.id, count: 80),
           let firstTrack = det.tracks.first {
            library.upsertQipaoTracks(det.tracks)
            model.player.play(firstTrack, in: det.tracks)
            return
        }
        if let firstVid = videos.first {
            model.player.prefersVideoDisplay = true
            model.player.play(firstVid, in: videos)
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = true
            }
        }
    }

    private func statButton(count: Int, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(DesktopProfilePane.formatCompactCount(count))
                    .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .contentShape(.rect)
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 7))
    }

    private var metadataLine: String {
        let lang = AppLocalization.shared.language
        var parts: [String] = []
        if let locs = profile.displayLocations?.filter({ !$0.isEmpty }), !locs.isEmpty {
            let locJoined = locs.joined(separator: " ")
            parts.append(lang == .zhHant ? QipaoL10n.toTraditionalChinese(locJoined) : locJoined)
        }
        if let school = profile.school, !school.isEmpty {
            parts.append(lang == .zhHant ? QipaoL10n.toTraditionalChinese(school) : school)
        }
        if let douyin = profile.douyinID, !douyin.isEmpty {
            parts.append(tr("抖音号 \(douyin)"))
        }
        return parts.joined(separator: "  ·  ")
    }

    private var tabBar: some View {
        SurfaceGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(PublicTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.08)) {
                            selectedTab = tab
                        }
                    } label: {
                        Text(tab.displayTitle)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    }
                    .buttonStyle(
                        SurfaceGlassChipButtonStyle(
                            isSelected: isSelected,
                            tint: MusicTint.accent,
                            horizontalPadding: 15,
                            verticalPadding: 6.5
                        )
                    )
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private var tabBody: some View {
        switch selectedTab {
        case .playlists:
            let creatorVideos = cachedCreatorVideos
            VStack(alignment: .leading, spacing: 26) {
                if !creatorVideos.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(tr("发布的音乐视频（\(creatorVideos.count)）"))
                            .font(.system(size: 16.5, weight: .bold))

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 20)],
                            alignment: .leading,
                            spacing: 18
                        ) {
                            ForEach(creatorVideos) { vid in
                                DesktopVideoCard(track: vid) {
                                    model.player.prefersVideoDisplay = true
                                    model.player.play(vid, in: creatorVideos)
                                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                        }
                    }
                }

                if isLoading && playlists.isEmpty && creatorVideos.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 48)
                } else if playlists.isEmpty && creatorVideos.isEmpty {
                    ContentUnavailableView(tr("暂无公开歌单与视频"), systemImage: "music.note.list")
                        .padding(.top, 44)
                } else if !playlists.isEmpty {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 150, maximum: 205), spacing: 24)],
                        alignment: .leading,
                        spacing: 22
                    ) {
                        ForEach(playlists) { pl in
                            DesktopMediaCard(
                                title: pl.localizedTitle,
                                subtitle: pl.countTracks.map { tr("\($0) 首") },
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            } playAction: {
                                Task {
                                    if let det = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                       let first = det.tracks.first {
                                        library.upsertQipaoTracks(det.tracks)
                                        model.player.play(first, in: det.tracks)
                                    }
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
                ContentUnavailableView(tr("暂无公开收藏"), systemImage: "square.stack")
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
                                title: pl.localizedTitle,
                                subtitle: pl.countTracks.map { tr("歌单 · \($0) 首") } ?? tr("收藏歌单"),
                                artwork: .url(pl.coverURL)
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            }
                        } else if let alb = item.album {
                            DesktopMediaCard(
                                title: alb.name,
                                subtitle: alb.artistDisplayName.isEmpty ? tr("收藏专辑") : tr("专辑 · \(alb.artistDisplayName)"),
                                artwork: .url(alb.coverURL)
                            ) {
                                model.ui.navigate(to: .album(alb))
                            }
                        } else if let art = item.artist {
                            DesktopMediaCard(
                                title: art.name,
                                subtitle: tr("关注的歌手"),
                                artwork: .url(art.avatarURL),
                                isCircular: true
                            ) {
                                model.ui.navigate(to: .artist(art))
                            }
                        }
                    }
                }
            }

        case .following:
            publicFollowRows(
                scene: $followingScene,
                qipaoCount: stats?.countLunaFollowing,
                douyinCount: stats.map(\.countDouyinFollowing),
                items: followingItems[followingScene] ?? [],
                hasMore: followingHasMore[followingScene] ?? false,
                emptyTitle: "暂无公开关注",
                onLoadMore: { Task { await loadMorePublicFollows(isFollowingTab: true) } }
            )

        case .followers:
            publicFollowRows(
                scene: $followerScene,
                qipaoCount: stats?.countLunaFollower,
                douyinCount: stats.map(\.countDouyinFollower),
                items: followerItems[followerScene] ?? [],
                hasMore: followerHasMore[followerScene] ?? false,
                emptyTitle: "暂无粉丝",
                onLoadMore: { Task { await loadMorePublicFollows(isFollowingTab: false) } }
            )
        }
    }

    @ViewBuilder private func publicFollowRows(
        scene: Binding<DesktopProfilePane.RelationScene>,
        qipaoCount: Int? = nil,
        douyinCount: Int? = nil,
        items: [QipaoFollowItem],
        hasMore: Bool,
        emptyTitle: String,
        onLoadMore: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SurfaceGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(DesktopProfilePane.RelationScene.allCases) { sc in
                        let isSel = scene.wrappedValue == sc
                        let cnt = sc == .qipao ? qipaoCount : douyinCount
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
                                scene.wrappedValue = sc
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(sc.title)
                                    .font(.system(size: 12.5, weight: isSel ? .semibold : .medium))
                                if let cnt {
                                    Text("\(cnt)")
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .opacity(0.78)
                                }
                            }
                        }
                        .buttonStyle(
                            SurfaceGlassChipButtonStyle(
                                isSelected: isSel,
                                tint: MusicTint.accent,
                                horizontalPadding: 13,
                                verticalPadding: 5.5
                            )
                        )
                    }

                    Spacer()
                }
            }

            if isLoadingFollows && items.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 48)
            } else if items.isEmpty {
                ContentUnavailableView(tr(emptyTitle), systemImage: "person.2")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 3) {
                    ForEach(items) { item in
                        ProfileFollowRow(
                            item: item,
                            myUserID: session.profile?.id,
                            onNavigate: {
                                if let art = item.navigableArtist, !art.id.isEmpty {
                                    model.ui.navigate(to: .artist(art))
                                } else if let usr = item.user, !usr.id.isEmpty {
                                    model.ui.navigate(to: .user(usr))
                                }
                            }
                        )
                    }
                }

                if hasMore {
                    HStack {
                        Spacer()
                        Button {
                            onLoadMore()
                        } label: {
                            Text(tr(isLoadingFollows ? "正在加载…" : "加载更多"))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 18, verticalPadding: 7, minHeight: 33))
                        .disabled(isLoadingFollows)
                        Spacer()
                    }
                    .padding(.top, 10)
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
        isBlocked = catalog.isEntityBlocked(uid)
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
            if let st = infoResp.userStats {
                if (st.countLunaFollowing ?? 0) == 0 && st.countDouyinFollowing > 0 {
                    followingScene = .douyin
                }
                if (st.countLunaFollower ?? 0) == 0 && st.countDouyinFollower > 0 {
                    followerScene = .douyin
                }
            }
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
            let sc = followingScene
            guard followingItems[sc]?.isEmpty ?? true else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowingList(userID: uid, cursor: "", count: 50, scene: sc.rawValue) {
                followingItems[sc] = resp.followItems ?? []
                followingCursor[sc] = resp.cursor ?? ""
                followingHasMore[sc] = resp.hasMore ?? false
            }
        case .followers:
            let sc = followerScene
            guard followerItems[sc]?.isEmpty ?? true else { return }
            isLoadingFollows = true
            defer { isLoadingFollows = false }
            if let resp = try? await accountService.getFollowerList(userID: uid, cursor: "", count: 50, scene: sc.rawValue) {
                followerItems[sc] = resp.followItems ?? []
                followerCursor[sc] = resp.cursor ?? ""
                followerHasMore[sc] = resp.hasMore ?? false
            }
        default:
            break
        }
    }

    private func loadMorePublicFollows(isFollowingTab: Bool) async {
        let uid = initialProfile.id
        guard !uid.isEmpty, !isLoadingFollows else { return }
        isLoadingFollows = true
        defer { isLoadingFollows = false }

        if isFollowingTab {
            let sc = followingScene
            guard followingHasMore[sc] == true else { return }
            let cur = followingCursor[sc] ?? ""
            guard let resp = try? await accountService.getFollowingList(userID: uid, cursor: cur, count: 50, scene: sc.rawValue) else { return }
            let current = followingItems[sc] ?? []
            let seen = Set(current.map(\.id))
            followingItems[sc] = current + (resp.followItems ?? []).filter { !seen.contains($0.id) }
            followingCursor[sc] = resp.cursor ?? ""
            followingHasMore[sc] = resp.hasMore ?? false
        } else {
            let sc = followerScene
            guard followerHasMore[sc] == true else { return }
            let cur = followerCursor[sc] ?? ""
            guard let resp = try? await accountService.getFollowerList(userID: uid, cursor: cur, count: 50, scene: sc.rawValue) else { return }
            let current = followerItems[sc] ?? []
            let seen = Set(current.map(\.id))
            followerItems[sc] = current + (resp.followItems ?? []).filter { !seen.contains($0.id) }
            followerCursor[sc] = resp.cursor ?? ""
            followerHasMore[sc] = resp.hasMore ?? false
        }
    }
}

// MARK: - 个人资料与头像编辑弹窗

private struct DesktopEditProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController

    @State private var nickname = ""
    @State private var signature = ""
    @State private var genderSelection = ""
    @State private var pickedAvatarImage: NSImage?
    @State private var pickedAvatarJPEG: Data?
    @State private var isSaving = false

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(tr("编辑个人资料"))
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 28))
            }

            HStack(spacing: 16) {
                Button {
                    chooseAvatarFromDisk()
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Group {
                            if let pickedAvatarImage {
                                Image(nsImage: pickedAvatarImage)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                DesktopAccountMark(size: 68)
                            }
                        }
                        .frame(width: 68, height: 68)
                        .clipShape(.circle)
                        .overlay {
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                        }

                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(MusicTint.onAccent)
                            .frame(width: 22, height: 22)
                            .background(MusicTint.accent, in: .circle)
                            .overlay {
                                Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.6)
                            }
                    }
                }
                .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 34, showsHoverSurface: false))

                VStack(alignment: .leading, spacing: 5) {
                    Button {
                        chooseAvatarFromDisk()
                    } label: {
                        Label(tr("更换头像…"), systemImage: "photo")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 5, minHeight: 28))

                    Text(tr("支持 JPG / PNG 高清头像，自动同步至汽水音乐资料"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("昵称"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    TextField(tr("输入你的昵称"), text: $nickname)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .surfaceLiquidGlass(
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous),
                            shadowRadius: 2,
                            shadowY: 1
                        )
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("性别"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Picker("", selection: $genderSelection) {
                        Text(tr("保密")).tag("")
                        Text(tr("男")).tag("male")
                        Text(tr("女")).tag("female")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("个人简介"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    TextField(tr("写一句关于你喜欢的音乐…"), text: $signature, axis: .vertical)
                        .lineLimit(3...4)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(10)
                        .surfaceLiquidGlass(
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous),
                            shadowRadius: 2,
                            shadowY: 1
                        )
                }
            }

            SurfaceGlassContainer(spacing: 10) {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("取消"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 15, verticalPadding: 6, minHeight: 33))

                    Button {
                        saveChanges()
                    } label: {
                        Text(tr(isSaving ? "保存中…" : "保存资料"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 112, height: 33, usesAccentFill: true))
                    .disabled(isSaving || nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 448)
        .onAppear {
            if let me = session.profile {
                nickname = me.nickname
                signature = me.signature ?? ""
                let g = (me.gender ?? "").lowercased()
                if (g.contains("male") && !g.contains("female")) || g == "1" || g == "男" {
                    genderSelection = "male"
                } else if g.contains("female") || g == "2" || g == "女" {
                    genderSelection = "female"
                } else {
                    genderSelection = ""
                }
            }
        }
    }

    private func chooseAvatarFromDisk() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .jpeg, .png, .heic]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let image = NSImage(contentsOf: url) else { return }

        let targetSide: CGFloat = 640
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(targetSide),
            pixelsHigh: Int(targetSide),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        if let rep {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let srcSize = image.size
            let scale = max(targetSide / max(srcSize.width, 1), targetSide / max(srcSize.height, 1))
            let drawW = srcSize.width * scale
            let drawH = srcSize.height * scale
            let drawRect = NSRect(x: (targetSide - drawW) * 0.5, y: (targetSide - drawH) * 0.5, width: drawW, height: drawH)
            image.draw(in: drawRect, from: .zero, operation: .copy, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
            if let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88]) {
                pickedAvatarImage = NSImage(data: jpeg) ?? image
                pickedAvatarJPEG = jpeg
            }
        }
    }

    private func saveChanges() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            let ok = await session.updateUserProfile(
                nickname: nickname,
                signature: signature,
                gender: genderSelection.isEmpty ? nil : genderSelection,
                avatarJPEGData: pickedAvatarJPEG,
                commentService: catalog.commentService
            )
            isSaving = false
            if ok {
                catalog.showToast("个人资料已更新")
                dismiss()
            } else {
                catalog.showToast("保存个人资料失败，请稍后重试")
            }
        }
    }
}

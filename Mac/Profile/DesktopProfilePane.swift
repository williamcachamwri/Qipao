import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Dedicated native macOS Profile workspace (`个人主页`), inspired by Qishui Music's `Me` screen and Apple Music HIG.
/// Displays user identity, authentic VIP / SVIP badge, social metrics, cumulative listening duration (`X 小时 Y 分钟`),
/// recent listening grid, created playlists, and collected playlists/albums.
struct DesktopProfilePane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var confirmsLogout = false
    @State private var isRefreshing = false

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

    private var heardSongsCount: Int {
        var ids = Set<String>()
        for t in catalog.cloudRecentTracks { ids.insert(t.id) }
        for t in library.recentlyPlayed { ids.insert(t.uniqueId) }
        return max(ids.count, library.songsHeardCount)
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
            LazyVStack(alignment: .leading, spacing: 28) {
                heroHeaderCard

                listeningInsightsRow

                if !recentTracks.isEmpty {
                    recentTracksSection
                }

                if !createdPlaylists.isEmpty {
                    DesktopShelf(
                        title: "创建的歌单",
                        showsSeeAll: createdPlaylists.count > 6,
                        seeAll: { model.ui.selection = .playlists }
                    ) {
                        ForEach(createdPlaylists.prefix(12)) { pl in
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

                if !catalog.mixedCollections.isEmpty {
                    DesktopShelf(title: "收藏的歌单与专辑") {
                        ForEach(catalog.mixedCollections.prefix(12)) { item in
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
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
        }
        .navigationTitle("个人主页")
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

    // MARK: - 1. Hero Identity Card

    private var heroHeaderCard: some View {
        HStack(alignment: .center, spacing: 24) {
            DesktopAccountMark(size: 88)
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.14), radius: 14, y: 6)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Text(session.profile?.displayName ?? "汽水音乐用户")
                        .font(.system(size: 26, weight: .bold))
                        .kerning(-0.3)
                        .lineLimit(1)

                    if session.vipTier != .none {
                        QishuiProfileVIPBadge(tier: session.vipTier, size: .normal)
                    }
                }

                if let sig = session.profile?.signature?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !sig.isEmpty {
                    Text(sig)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 20) {
                    socialMetric(title: "关注", value: session.stats?.countFollowing ?? 0)
                    socialMetric(title: "粉丝", value: session.stats?.countFollower ?? 0)
                    socialMetric(title: "获赞", value: session.stats?.allCommentsLikedDetail?.count ?? 0)
                }
                .padding(.top, 2)

                let badges = profileBadgeChips
                if !badges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(badges, id: \.text) { chip in
                            HStack(spacing: 4) {
                                if let symbol = chip.symbol, let tint = chip.tint {
                                    Text(symbol)
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(tint)
                                }
                                Text(chip.text)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color.primary.opacity(0.055), in: .capsule)
                        }
                    }
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        guard !isRefreshing else { return }
                        isRefreshing = true
                        Task {
                            await session.verifySessionAndLoadProfile()
                            catalog.syncAll(into: library)
                            try? await Task.sleep(for: .milliseconds(500))
                            isRefreshing = false
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                            .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                            .animation(
                                isRefreshing && !reduceMotion
                                    ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                    : .default,
                                value: isRefreshing
                            )
                            .frame(width: 30, height: 30)
                            .background(Color.primary.opacity(0.06), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .help("刷新个人资料")

                    Button("退出登录") {
                        confirmsLogout = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
            }
        }
        .padding(24)
        .background(
            Color.primary.opacity(0.038),
            in: .rect(cornerRadius: 18, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.065), lineWidth: 0.5)
        }
    }

    private func socialMetric(title: String, value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(Self.formatCompactCount(value))
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
    }

    private struct BadgeChip {
        let symbol: String?
        let tint: Color?
        let text: String
    }

    private var profileBadgeChips: [BadgeChip] {
        var out: [BadgeChip] = []
        if let profile = session.profile {
            let g = profile.gender?.uppercased()
            let ageStr = profile.age.map { "\($0)岁" } ?? ""
            if g == "MALE" {
                out.append(BadgeChip(symbol: "♂", tint: Color(rgb: 0x19A3FE), text: ageStr.isEmpty ? "男生" : ageStr))
            } else if g == "FEMALE" {
                out.append(BadgeChip(symbol: "♀", tint: Color(rgb: 0xE65240), text: ageStr.isEmpty ? "女生" : ageStr))
            } else if !ageStr.isEmpty {
                out.append(BadgeChip(symbol: nil, tint: nil, text: ageStr))
            }

            if let locs = profile.displayLocations?.filter({ !$0.isEmpty }), !locs.isEmpty {
                out.append(BadgeChip(symbol: nil, tint: nil, text: locs.joined(separator: " · ")))
            }

            if let school = profile.school, !school.isEmpty {
                out.append(BadgeChip(symbol: nil, tint: nil, text: school))
            }

            if let douyinID = profile.douyinID, !douyinID.isEmpty {
                out.append(BadgeChip(symbol: nil, tint: nil, text: "抖音号：\(douyinID)"))
            }

            if let reg = profile.lunaRegisterTime, reg > 1_500_000_000 {
                let days = max(1, Int((Date().timeIntervalSince1970 - Double(reg)) / 86_400))
                out.append(BadgeChip(symbol: nil, tint: nil, text: "相伴 \(days) 天"))
            }
        }
        return out
    }

    // MARK: - 2. Listening Insights Row (`累计听歌时长`: `X 小时 Y 分钟`)

    private var listeningInsightsRow: some View {
        let hm = listenHoursAndMinutes

        return HStack(spacing: 16) {
            // Card 1: Cumulative Listening Time (`X 小时 Y 分钟`)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "headphones")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(QishuiBrandTokens.sodaMint)
                    Text("累计听歌时长")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(hm.hours)")
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText(value: Double(hm.hours)))
                    Text("小时")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)

                    Text("\(hm.minutes)")
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText(value: Double(hm.minutes)))
                    Text("分钟")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Text("累计播放 \(heardSongsCount) 首歌曲")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.038), in: .rect(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("累计听歌时长 \(hm.hours) 小时 \(hm.minutes) 分钟")

            // Card 2: Liked Music
            ProfileInteractiveMetricCard(
                icon: "heart.fill",
                iconTint: MusicTint.accent,
                label: "我喜欢的音乐",
                primaryNumber: "\(favorites.count)",
                unit: "首",
                footnote: favorites.first.map { "最近喜欢：《\($0.displayTitle)》" } ?? "同步红心单曲",
                canPlay: !favorites.isEmpty,
                action: { model.ui.selection = .liked },
                playAction: {
                    if let first = favorites.first {
                        player.play(first, in: favorites)
                    }
                }
            )

            // Card 3: Playlists & Collections
            ProfileInteractiveMetricCard(
                icon: "music.note.list",
                iconTint: .teal,
                label: "歌单与收藏",
                primaryNumber: "\(createdPlaylists.count + catalog.mixedCollections.count)",
                unit: "个",
                footnote: "创建 \(createdPlaylists.count) 个 · 收藏 \(catalog.mixedCollections.count) 个",
                canPlay: false,
                action: { model.ui.selection = .playlists },
                playAction: nil
            )
        }
    }

    // MARK: - 3. Recent Listening Quick Section

    private var recentTracksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("最近常听")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if recentTracks.count > 6 {
                    Button("查看全部") {
                        model.ui.selection = .recent
                    }
                    .buttonStyle(.link)
                    .controlSize(.small)
                }
            }

            LazyVStack(spacing: 2) {
                ForEach(Array(recentTracks.prefix(6).enumerated()), id: \.element.uniqueId) { idx, track in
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

private struct ProfileInteractiveMetricCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let icon: String
    let iconTint: Color
    let label: String
    let primaryNumber: String
    let unit: String
    let footnote: String
    let canPlay: Bool
    let action: () -> Void
    let playAction: (() -> Void)?

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(iconTint)
                        Text(label)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(primaryNumber)
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(unit)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    Text(footnote)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if canPlay, let playAction, isHovered {
                Button(action: playAction) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(MusicTint.accent, in: .circle)
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .padding(14)
                .help("立即播放")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .background(
            Color.primary.opacity(isHovered ? 0.06 : 0.038),
            in: .rect(cornerRadius: 15, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.primary.opacity(isHovered ? 0.10 : 0.06), lineWidth: 0.5)
        }
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                isHovered = hovering
            }
        }
    }
}

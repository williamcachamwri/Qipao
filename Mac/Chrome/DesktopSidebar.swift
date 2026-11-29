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
    @State private var sidebarFrame = CGRect(x: 8, y: 8, width: 199, height: 0)

    private let primarySections: [DesktopSection] = [.search, .home, .stream, .listenDouyin, .discover]
    private let librarySections: [DesktopSection] = [
        .liked, .playlists, .downloaded, .recent
    ]

    var body: some View {
        @Bindable var ui = model.ui
        let selectionBinding = Binding<DesktopSection>(
            get: { model.ui.selection },
            set: { next in
                if next == .stream {
                    model.ui.inspector = nil
                    Task {
                        await catalog.ensureStreamReady(player: player, library: library, autoStartIfIdle: true)
                    }
                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                        model.ui.isNowPlayingPresented = true
                    }
                } else {
                    model.ui.selection = next
                }
            }
        )

        TabView(selection: selectionBinding) {
            ForEach(visible(primarySections)) { section in
                tab(for: section)
            }

            TabSection(tr("我的音乐")) {
                ForEach(visible(librarySections)) { section in
                    tab(for: section)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .overlay(alignment: .bottomLeading) {
            pinnedFooter
                .frame(width: max(sidebarFrame.width, 1))
                .padding(.leading, max(sidebarFrame.minX, 0))
                .padding(.bottom, max(sidebarFrame.minY, 0))
        }
        .toolbar(removing: .sidebarToggle)
        .background {
            DesktopSidebarVisibilityLock(
                sidebarFrame: $sidebarFrame,
                navigationStamp: "\(model.ui.selection.rawValue)|\(model.ui.path.count)|\(model.ui.profilePath.count)|\(model.ui.isProfilePresented)|\(model.ui.isSettingsPresented)",
                reservedBottomInset: pinnedFooterHeight,
                isProfileActive: model.ui.isProfilePresented || model.ui.isSettingsPresented,
                onSidebarListClicked: {
                    withAnimation(.smooth(duration: 0.20)) {
                        model.ui.dismissProfile()
                        model.ui.dismissSettings()
                    }
                }
            )
            .frame(width: 0, height: 0)
        }
    }

    private func visible(_ sections: [DesktopSection]) -> [DesktopSection] {
        sections.filter { section in
            if section == model.ui.selection || section.alwaysVisible { return true }
            switch section {
            case .recent: return !library.recentlyPlayed.isEmpty || !catalog.cloudRecentTracks.isEmpty
            case .downloaded: return library.downloadedCount > 0
            default: return true
            }
        }
    }

    private var pinnedFooterHeight: CGFloat {
        loadingMessage == nil ? 54 : 90
    }

    private var pinnedFooter: some View {
        VStack(spacing: 0) {
            if let loadingMessage {
                Text(loadingMessage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .padding(.horizontal, 10)
                    .transition(.opacity)
            }

            DesktopSidebarAccountFooter()
        }
        .animation(.easeInOut(duration: 0.18), value: loadingMessage)
    }

    private var loadingMessage: String? {
        if session.isAuthorized, let failure = catalog.failureLine { return tr(failure) }
        if catalog.isReading { return catalog.statusLine.map { tr($0) } }
        if session.isAuthorized && session.profile == nil { return tr("正在加载个人资料…") }
        if player.isFetchingFile { return tr("正在解析音频流…") }
        return nil
    }

    private func tab(for section: DesktopSection) -> some TabContent<DesktopSection> {
        Tab(section.title, systemImage: section.systemImage, value: section) {
            DesktopTabPage(section: section)
                .toolbar(removing: .sidebarToggle)
        }
    }
}

struct DesktopSidebarAccountFooter: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isHoveringProfile = false
    @State private var isHoveringLyrics = false
    @State private var isHoveringSettings = false

    var body: some View {
        let isProfileSelected = model.ui.isProfilePresented

        HStack(spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                    model.ui.openProfile()
                }
            } label: {
                HStack(spacing: 8) {
                    DesktopAccountMark(size: 30)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(session.profile?.displayName ?? tr("未登录"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if session.vipTier != .none {
                                QipaoProfileVIPBadge(tier: session.vipTier, size: .compact)
                            }
                        }

                        Text(isProfileSelected ? tr("个人主页") : (session.profile?.douyinID.map { tr("抖音号：\($0)") } ?? tr("查看个人主页")))
                            .font(.system(size: 10))
                            .foregroundStyle(isProfileSelected ? MusicTint.accent : .secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    isProfileSelected
                        ? Color.primary.opacity(0.09)
                        : (isHoveringProfile ? Color.primary.opacity(0.045) : Color.clear),
                    in: .rect(cornerRadius: 9, style: .continuous)
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHoveringProfile = $0 }
            .help(tr("打开个人主页"))

            HStack(spacing: 2) {
                Button {
                    model.floatingLyrics.toggle()
                } label: {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(lyricsPrefs.desktopLyricsEnabled ? MusicTint.accent : .secondary)
                        .frame(width: 27, height: 27)
                        .background(
                            lyricsPrefs.desktopLyricsEnabled
                                ? MusicTint.accent.opacity(0.14)
                                : (isHoveringLyrics ? Color.primary.opacity(0.06) : Color.clear),
                            in: .circle
                        )
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .onHover { isHoveringLyrics = $0 }
                .help(tr("开启 / 关闭桌面歌词（⌘⇧D）"))

                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                        model.ui.openSettings()
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(model.ui.isSettingsPresented ? MusicTint.accent : .secondary)
                        .frame(width: 27, height: 27)
                        .background(
                            model.ui.isSettingsPresented
                                ? MusicTint.accent.opacity(0.14)
                                : (isHoveringSettings ? Color.primary.opacity(0.06) : Color.clear),
                            in: .circle
                        )
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .onHover { isHoveringSettings = $0 }
                .help(tr("设置（⌘,）"))
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 54)
    }
}

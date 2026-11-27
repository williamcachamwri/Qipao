import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopSidebar: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player
    @State private var sidebarFrame = CGRect(x: 8, y: 8, width: 199, height: 0)

    private let primarySections: [DesktopSection] = [.search, .home, .discover]
    private let librarySections: [DesktopSection] = [
        .liked, .playlists, .localMusic, .downloaded, .recent
    ]

    var body: some View {
        @Bindable var ui = model.ui

        TabView(selection: $ui.selection) {
            ForEach(visible(primarySections)) { section in
                tab(for: section)
            }

            TabSection("Thư viện") {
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
                reservedBottomInset: pinnedFooterHeight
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
        loadingMessage == nil ? 52 : 88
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
        if session.isAuthorized, let failure = catalog.failureLine { return failure }
        if catalog.isReading { return catalog.statusLine }
        if session.isAuthorized && session.profile == nil { return localized("Đang tải hồ sơ Qishui…") }
        if player.isFetchingFile { return localized("Đang giải mã luồng nhạc…") }
        return nil
    }

    private func tab(for section: DesktopSection) -> some TabContent<DesktopSection> {
        Tab(localized(section.title), systemImage: section.systemImage, value: section) {
            DesktopTabPage(section: section)
                .toolbar(removing: .sidebarToggle)
        }
    }
}

struct DesktopSidebarAccountFooter: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.ui.sheet = .settings
            } label: {
                HStack(spacing: 9) {
                    DesktopAccountMark(size: 30)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(session.profile?.nickname ?? localized("Chưa đăng nhập"))
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)

                            if session.profile?.isVIP == true {
                                Text("VIP")
                                    .font(.system(size: 9, weight: .heavy))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background(QishuiBrandTokens.vipGold, in: .capsule)
                            }
                        }

                        if let douyinID = session.profile?.douyinID, !douyinID.isEmpty {
                            Text("ID: \(douyinID)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button {
                model.floatingLyrics.toggle()
            } label: {
                Image(systemName: "captions.bubble")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(lyricsPrefs.desktopLyricsEnabled ? MusicTint.accent : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        lyricsPrefs.desktopLyricsEnabled
                            ? MusicTint.accent.opacity(0.14)
                            : Color.clear,
                        in: .circle
                    )
            }
            .buttonStyle(.plain)
            .help("Bật / Tắt lời bài hát nổi trên Desktop (⌘⇧D)")
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
    }
}

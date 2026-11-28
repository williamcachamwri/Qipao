import SwiftUI
import TelegramDesignSystem

enum DesktopHomeAction: String, CaseIterable, Identifiable {
    case dailyRadio, resume, liked, discover, playlists, downloaded

    var id: Self { self }

    var eyebrow: String {
        switch self {
        case .dailyRadio: tr("专属推荐")
        case .resume: tr("继续收听")
        case .liked: tr("红心珍藏")
        case .discover: tr("热歌榜单")
        case .playlists: tr("私人收藏")
        case .downloaded: tr("离线畅听")
        }
    }

    var title: String {
        switch self {
        case .dailyRadio: tr("个性电台")
        case .resume: tr("最近播放")
        case .liked: tr("我喜欢的音乐")
        case .discover: tr("发现音乐")
        case .playlists: tr("我的歌单")
        case .downloaded: tr("离线下载")
        }
    }

    var subtitle: String {
        switch self {
        case .dailyRadio: tr("根据你的听歌口味实时推荐好音乐")
        case .resume: tr("接着播放最近听过的歌曲")
        case .liked: tr("同步你在汽水音乐收藏的全部红心单曲")
        case .discover: tr("全站热歌榜、新歌榜与精选歌单")
        case .playlists: tr("自建歌单与收藏歌单")
        case .downloaded: tr("无网络也能畅听无损与高品质音乐")
        }
    }

    var systemImage: String {
        switch self {
        case .dailyRadio: "dot.radiowaves.left.and.right"
        case .resume: "play.circle"
        case .liked: "heart.fill"
        case .discover: "sparkles"
        case .playlists: "music.note.list"
        case .downloaded: "arrow.down.circle.fill"
        }
    }

    var backgroundColors: [Color] {
        switch self {
        case .dailyRadio: [Color(rgb: 0x059669), Color(rgb: 0x0F766E), Color(rgb: 0x111827)]
        case .resume: [.indigo, .blue, .mint]
        case .liked: [.orange, .red]
        case .discover: [.purple, .blue]
        case .playlists: [.teal, .indigo]
        case .downloaded: [.black, .indigo, .gray]
        }
    }

    var tint: Color {
        switch self {
        case .dailyRadio: QishuiBrandTokens.sodaMint
        case .resume: .blue
        case .liked: .orange
        case .discover: .purple
        case .playlists: .teal
        case .downloaded: .indigo
        }
    }

    var startsPlayback: Bool {
        self == .dailyRadio || self == .resume
    }
}

struct DesktopHomeHeroes: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player

    private static let minimumCardWidth: CGFloat = 200
    private static let spacing: CGFloat = 20

    var body: some View {
        let actions = visible
        if !actions.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("为你精选"))
                    .font(.system(size: 17, weight: .bold))

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: Self.minimumCardWidth, maximum: 260), spacing: Self.spacing)],
                    alignment: .leading,
                    spacing: Self.spacing
                ) {
                    ForEach(actions) { action in
                        DesktopHeroCard(action: action, width: nil) {
                            perform(action)
                        }
                    }
                }
            }
        }
    }

    private var visible: [DesktopHomeAction] {
        DesktopHomeAction.allCases.filter { action in
            switch action {
            case .dailyRadio, .discover: true
            case .resume: !DesktopPanes.recent(model).isEmpty
            case .liked: !DesktopPanes.favorites(model).isEmpty
            case .playlists: !catalog.cloudPlaylists.isEmpty || !library.playlists.isEmpty
            case .downloaded: library.downloadedCount > 0
            }
        }
    }

    private func perform(_ action: DesktopHomeAction) {
        switch action {
        case .dailyRadio:
            let tracks = catalog.feedTracks
            if let first = tracks.first {
                player.play(first, in: tracks)
            } else {
                Task {
                    await catalog.refreshDailyRadio(into: library)
                    if let first = catalog.feedTracks.first {
                        player.play(first, in: catalog.feedTracks)
                    }
                }
            }
        case .resume:
            let tracks = DesktopPanes.recent(model)
            guard let first = tracks.first else { return }
            player.play(first, in: tracks)
        case .liked:
            model.ui.selection = .liked
        case .discover:
            model.ui.selection = .discover
        case .playlists:
            model.ui.selection = .playlists
        case .downloaded:
            model.ui.selection = .downloaded
        }
    }
}

struct DesktopHeroCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let action: DesktopHomeAction
    let width: CGFloat?
    let perform: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: perform) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { box in
                    background(height: box.size.height)
                }
                .aspectRatio(3 / 4, contentMode: .fit)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Spacer()
                        Label(tr("汽水音乐"), systemImage: "music.note")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                    }

                    Spacer()

                    VStack(alignment: .leading, spacing: 5) {
                        Text(action.eyebrow)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.68))

                        Text(action.title)
                            .font(.system(size: 25, weight: .bold))
                            .foregroundStyle(.white)

                        Text(action.subtitle)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(2)
                    }
                }
                .padding(24)
            }
            .contentShape(.rect(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered ? 1.012 : 1)
        .shadow(color: .black.opacity(isHovered ? 0.22 : 0.10),
                radius: isHovered ? 18 : 6, y: isHovered ? 9 : 3)
        .clipShape(.rect(cornerRadius: 15, style: .continuous))
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
    }

    private func background(height: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: action.backgroundColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: action.systemImage)
                .font(.system(size: min(height * 0.34, 150)))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white.opacity(0.22))
                .offset(y: -height * 0.08)

            LinearGradient(
                colors: [action.tint.opacity(0.06), .clear, .black.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

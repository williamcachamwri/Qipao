import Support
import SwiftUI
import TelegramDesignSystem

/// 推荐页顶部精选快捷入口枚举。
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
        case .dailyRadio: QipaoBrandTokens.sodaMint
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

/// 推荐页为你精选横向卡片展架。
struct DesktopHomeHeroes: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var appeared = false

    private static let minimumCardWidth: CGFloat = 200
    private static let spacing: CGFloat = 20

    var body: some View {
        let _ = AppLocalization.shared.language
        let actions = visible
        if !actions.isEmpty {
            VStack(alignment: .leading, spacing: 15) {
                Text(tr("为你精选"))
                    .font(.system(size: 19, weight: .bold))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.spacing) {
                        ForEach(Array(actions.enumerated()), id: \.element.id) { idx, action in
                            DesktopHeroCard(action: action, width: 228) {
                                perform(action)
                            }
                            .opacity(appeared ? 1.0 : 0.0)
                            .offset(y: appeared || reduceMotion ? 0 : 12)
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .spring(duration: 0.42, bounce: 0.12).delay(Double(idx) * 0.035),
                                value: appeared
                            )
                        }
                    }
                    .padding(.horizontal, 34)
                    .padding(.vertical, 4)
                }
                .padding(.horizontal, -34)
            }
            .onAppear {
                appeared = true
            }
        }
    }

    private var visible: [DesktopHomeAction] {
        DesktopHomeAction.allCases.filter { action in
            switch action {
            case .dailyRadio, .discover: true
            case .resume: !library.recentlyPlayed.isEmpty || !catalog.cloudRecentTracks.isEmpty
            case .liked: !catalog.likedTracks.isEmpty || !library.favorites.isEmpty
            case .playlists: !catalog.cloudPlaylists.isEmpty || !library.playlists.isEmpty
            case .downloaded: library.downloadedCount > 0
            }
        }
    }

    private func perform(_ action: DesktopHomeAction) {
        let player = model.player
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

/// 三比四比例精选渐变入口卡片。
struct DesktopHeroCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let action: DesktopHomeAction
    let width: CGFloat?
    let perform: () -> Void

    @State private var isHovered = false

    var body: some View {
        let cardWidth: CGFloat = width ?? 228
        let cardHeight: CGFloat = (cardWidth * 4.0 / 3.0).rounded()

        Button(action: perform) {
            ZStack(alignment: .bottomLeading) {
                background(height: cardHeight)
                    .frame(width: cardWidth, height: cardHeight)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(action.eyebrow)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: .capsule)
                            .environment(\.colorScheme, .dark)

                        Spacer()

                        Label(tr("汽水音乐"), systemImage: "music.note")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.86))
                    }

                    Spacer()

                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(action.title)
                                .font(.system(size: 19.5, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)

                            Text(action.subtitle)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.88))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 4)

                        Image(systemName: action.startsPlayback ? "play.fill" : "arrow.up.right")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.white)
                            .modifier(
                                CatalogCodaCircleGlassModifier(
                                    diameter: 36,
                                    isHighlighted: false,
                                    isHovered: isHovered
                                )
                            )
                            .environment(\.colorScheme, .dark)
                            .scaleEffect(isHovered && !reduceMotion ? 1.06 : 0.96)
                            .opacity(isHovered ? 1.0 : 0.84)
                    }
                }
                .padding(20)
                .frame(width: cardWidth, height: cardHeight, alignment: .bottomLeading)
            }
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(isHovered ? 0.36 : 0.20), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            }
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
        .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
        .shadow(
            color: .black.opacity(isHovered ? 0.24 : 0.11),
            radius: isHovered ? 20 : 8,
            y: isHovered ? 10 : 4
        )
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
    }

    private func background(height: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: action.backgroundColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: action.systemImage)
                .font(.system(size: min(height * 0.34, 146)))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white.opacity(isHovered ? 0.28 : 0.21))
                .scaleEffect(isHovered && !reduceMotion ? 1.05 : 1.0)
                .offset(y: -height * 0.06)

            LinearGradient(
                colors: [action.tint.opacity(0.08), .clear, .black.opacity(0.80)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

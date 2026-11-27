import SwiftUI
import TelegramDesignSystem

struct DesktopNowPlayingWindow: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var artwork: CoverArtwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isActive: Bool
    let isRenderingActive: Bool

    @State private var page: DesktopInspector = .lyrics

    var body: some View {
        GeometryReader { proxy in
            let layout = DesktopNowPlayingLayout(viewport: proxy.size)

            content(in: proxy, layout: layout)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(
            minWidth: DesktopMainWindowMetrics.minimumContentWidth,
            minHeight: DesktopMainWindowMetrics.minimumContentHeight
        )
        .environment(\.colorScheme, .dark)
        .task(id: player.current?.uniqueId) {
            guard let track = player.current else { return }
            await artwork.load(track: track, side: MusicArtworkMetrics.heroSide)
        }
    }

    private func content(in proxy: GeometryProxy, layout: DesktopNowPlayingLayout) -> some View {
        let panelWidth = max(proxy.size.width - layout.panelLeading - layout.trailing, 1)

        return ZStack(alignment: .topLeading) {
            DesktopNowPlayingColumn(layout: layout, tint: .white, isActive: isActive)
                .frame(width: layout.playerWidth, height: layout.contentHeight, alignment: .top)
                .offset(x: layout.leading, y: layout.chromeHeight)

            panel(width: panelWidth, layout: layout)
                .frame(width: panelWidth, height: layout.contentHeight, alignment: .top)
                .offset(x: layout.panelLeading, y: layout.chromeHeight)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: page)

            pageSwitcher
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
    }

    private func panel(width: CGFloat, layout: DesktopNowPlayingLayout) -> some View {
        Group {
            switch page {
            case .lyrics:
                DesktopLyricsPane(
                    isActive: isActive && isRenderingActive,
                    isPresented: isActive,
                    keepsPlaybackFocusSynchronized: true,
                    compact: false,
                    focusLift: DesktopNowPlayingLayout.lyricsTopPadding
                )
            case .comments:
                DesktopCommentsPane(presentation: .nowPlaying)
            case .queue:
                DesktopQueuePane(presentation: .nowPlaying)
            }
        }
        .padding(.top, DesktopNowPlayingLayout.lyricsTopPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private var pageSwitcher: some View {
        ZStack {
            switcherSurface
                .frame(width: 108, height: 36)

            HStack(spacing: -18) {
                switchButton(.lyrics, systemImage: "text.quote")
                switchButton(.comments, systemImage: "bubble.left.and.bubble.right")
                switchButton(.queue, systemImage: "list.bullet")
            }
        }
        .frame(width: 128, height: 56)
    }

    @ViewBuilder private var switcherSurface: some View {
        if #available(macOS 26.0, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(.clear.interactive(), in: .capsule)
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule().stroke(.white.opacity(0.32), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
        }
    }

    private func switchButton(_ destination: DesktopInspector, systemImage: String) -> some View {
        Button {
            page = destination
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 14.5, weight: .semibold))
                .frame(width: 52, height: 56)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(page == destination ? MusicTint.accent : Color.white)
        .help(LocalizedStringKey(destination.title))
    }
}

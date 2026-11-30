import SwiftUI
import TelegramDesignSystem

enum DesktopQueuePresentation: Hashable {
    case inspector
    case nowPlaying
}

struct DesktopQueueMetrics {
    let modeHorizontalPadding: CGFloat
    let modeSpacing: CGFloat
    let modeTopPadding: CGFloat
    let modeHeight: CGFloat
    let headerHorizontalPadding: CGFloat
    let headerHeight: CGFloat
    let rowLeadingInset: CGFloat
    let rowTrailingInset: CGFloat
    let artworkSize: CGFloat
    let rowOuterSpacing: CGFloat
    let rowContentSpacing: CGFloat
    let rowVerticalInset: CGFloat
    let rowTitleFont: Font
    let rowSubtitleFont: Font
    let menuSize: CGFloat
    let clearFont: Font
    let bottomFadeHeight: CGFloat
    let bottomInset: CGFloat

    init(presentation: DesktopQueuePresentation) {
        switch presentation {
        case .nowPlaying:
            modeHorizontalPadding = 9
            modeSpacing = 11
            modeTopPadding = 38
            modeHeight = 38
            headerHorizontalPadding = 15
            headerHeight = 44
            rowLeadingInset = 15
            rowTrailingInset = 9
            artworkSize = 34
            rowOuterSpacing = 8
            rowContentSpacing = 11
            rowVerticalInset = 7
            rowTitleFont = .system(size: 14, weight: .medium)
            rowSubtitleFont = .system(size: 12, weight: .regular)
            menuSize = 28
            clearFont = .system(size: 12.5, weight: .semibold)
            bottomFadeHeight = 72
            bottomInset = 64
        case .inspector:
            modeHorizontalPadding = 9
            modeSpacing = 9
            modeTopPadding = 7
            modeHeight = 38
            headerHorizontalPadding = 16
            headerHeight = 44
            rowLeadingInset = 16
            rowTrailingInset = 10
            artworkSize = 34
            rowOuterSpacing = 8
            rowContentSpacing = 11
            rowVerticalInset = 7
            rowTitleFont = .system(size: 14, weight: .medium)
            rowSubtitleFont = .system(size: 12, weight: .regular)
            menuSize = 28
            clearFont = .system(size: 12.5, weight: .semibold)
            bottomFadeHeight = 72
            bottomInset = 0
        }
    }
}

struct DesktopQueuePane: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var presentation: DesktopQueuePresentation = .inspector

    private var metrics: DesktopQueueMetrics {
        DesktopQueueMetrics(presentation: presentation)
    }

    private var upcoming: [(offset: Int, track: any Playable)] {
        player.upcomingIndices.map { ($0, player.queue[$0]) }
    }

    private var isOverDarkNowPlaying: Bool {
        presentation == .nowPlaying
    }

    var body: some View {
        VStack(spacing: 0) {
            modeRow
                .padding(.horizontal, metrics.modeHorizontalPadding)
                .padding(.top, metrics.modeTopPadding)

            list
                .padding(.bottom, metrics.bottomInset)
        }
    }

    private var modeRow: some View {
        PlayerLiquidGlassGroup(spacing: metrics.modeSpacing) {
            HStack(spacing: metrics.modeSpacing) {
                modeButton("随机播放", systemImage: "shuffle",
                           isSelected: player.isShuffled) {
                    player.setShuffled(!player.isShuffled)
                }
                modeButton(player.repeatMode == .one ? "单曲循环" : "列表循环",
                           systemImage: player.repeatSystemImage,
                           isSelected: player.repeatMode != .off) {
                    player.cycleRepeatMode()
                }
            }
        }
    }

    private func modeButton(_ title: String, systemImage: String, isSelected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.88))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(maxWidth: .infinity)
                .frame(height: metrics.modeHeight - 10)
        }
        .buttonStyle(
            PlayerGlassCapsuleButtonStyle(
                tint: isSelected ? MusicTint.accent : nil,
                isProminent: isSelected,
                isSelected: isSelected,
                overDarkBackdrop: isOverDarkNowPlaying,
                horizontalPadding: 12,
                verticalPadding: 5
            )
        )
        .accessibilityLabel(Text(tr(title)))
        .accessibilityValue(Text(tr(isSelected ? "已开启" : "已关闭")))
    }

    private var list: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing: 0) {
                    header

                    if upcoming.isEmpty {
                        Text(tr("待播队列为空"))
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity,
                                   minHeight: max(geometry.size.height - metrics.headerHeight, 55))
                    } else {
                        rows
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: metrics.bottomFadeHeight)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("接下来播放"))
                    .font(.system(size: 15, weight: .bold))
                if let performer = player.current?.displayPerformer, !performer.isEmpty {
                    Text(localized("来自：%@", performer))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                player.remove(at: IndexSet(upcoming.map(\.offset)))
            } label: {
                Text(tr("清空"))
                    .font(metrics.clearFont)
                    .foregroundStyle(MusicTint.accent)
            }
            .buttonStyle(
                PlayerGlassCapsuleButtonStyle(
                    tint: MusicTint.accent,
                    overDarkBackdrop: isOverDarkNowPlaying,
                    horizontalPadding: 10,
                    verticalPadding: 4
                )
            )
            .disabled(upcoming.isEmpty)
        }
        .padding(.horizontal, metrics.headerHorizontalPadding)
        .frame(height: metrics.headerHeight)
        .textCase(nil)
    }

    private var rows: some View {
        ForEach(upcoming, id: \.track.uniqueId) { entry in
            DesktopQueueRow(
                track: entry.track,
                offset: entry.offset,
                metrics: metrics,
                overDarkBackdrop: isOverDarkNowPlaying
            )
            .padding(.horizontal, 6)

            if entry.offset != upcoming.last?.offset {
                Divider()
                    .overlay(separatorColor)
                    .padding(.leading, metrics.rowLeadingInset)
            }
        }
    }

    private var separatorColor: Color {
        presentation == .nowPlaying
            ? Color.white.opacity(0.13)
            : Color.primary.opacity(0.10)
    }
}

struct DesktopQueueRow: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: any Playable
    let offset: Int
    let metrics: DesktopQueueMetrics
    var overDarkBackdrop: Bool = false

    @State private var isRowHovered = false

    var body: some View {
        HStack(spacing: metrics.rowOuterSpacing) {
            Button {
                player.play(at: offset)
            } label: {
                HStack(spacing: metrics.rowContentSpacing) {
                    DesktopArtworkView(track: track, side: metrics.artworkSize, cornerRadius: 6)
                        .frame(width: metrics.artworkSize, height: metrics.artworkSize)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(track.displayTitle)
                                .font(metrics.rowTitleFont)
                                .lineLimit(1)

                            if track.isVideoMedia {
                                Text(track.qipaoMediaType == "mv" ? "MV" : tr("视频"))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.75)
                                    }
                            }
                        }
                        Text(track.displayPerformer)
                            .font(metrics.rowSubtitleFont)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.985, hoverScale: 1.0))

            Menu {
                Button(tr("立即播放"), systemImage: "play.fill") { player.play(at: offset) }
                Button(tr("从队列移除"), systemImage: "minus.circle", role: .destructive) {
                    player.remove(at: IndexSet(integer: offset))
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary.opacity(isRowHovered ? 0.95 : 0.62))
                    .frame(width: metrics.menuSize, height: metrics.menuSize)
                    .contentShape(.circle)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .tint(.primary)
            .modifier(DesktopNowPlayingCircularGlass(isInteractive: true))
        }
        .padding(.vertical, metrics.rowVerticalInset)
        .padding(.leading, max(metrics.rowLeadingInset - 6, 8))
        .padding(.trailing, max(metrics.rowTrailingInset - 6, 4))
        .background(
            (overDarkBackdrop ? Color.white : Color.primary).opacity(isRowHovered ? 0.065 : 0.0),
            in: .rect(cornerRadius: 9, style: .continuous)
        )
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: isRowHovered)
        .onHover { isRowHovered = $0 }
    }
}

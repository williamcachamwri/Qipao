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

/// 待播队列侧栏与播放页队列面板，避免高频状态广播引起整表重算。
struct DesktopQueuePane: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var presentation: DesktopQueuePresentation = .inspector

    private var metrics: DesktopQueueMetrics {
        DesktopQueueMetrics(presentation: presentation)
    }

    private func makeUpcomingEntries() -> [(offset: Int, track: any Playable)] {
        player.upcomingIndices.map { ($0, player.queue[$0]) }
    }

    private var isOverDarkNowPlaying: Bool {
        presentation == .nowPlaying
    }

    var body: some View {
        let upcomingEntries = makeUpcomingEntries()
        VStack(spacing: 0) {
            modeRow
                .padding(.horizontal, metrics.modeHorizontalPadding)
                .padding(.top, metrics.modeTopPadding)

            list(upcomingEntries: upcomingEntries)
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
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(maxWidth: .infinity)
                .frame(height: metrics.modeHeight - 10)
        }
        .buttonStyle(
            PlayerGlassCapsuleButtonStyle(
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

    private func list(upcomingEntries: [(offset: Int, track: any Playable)]) -> some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing: 0) {
                    header(upcomingEntries: upcomingEntries)

                    if upcomingEntries.isEmpty {
                        Text(tr("待播队列为空"))
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity,
                                   minHeight: max(geometry.size.height - metrics.headerHeight, 55))
                    } else {
                        rows(upcomingEntries: upcomingEntries)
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

    private func header(upcomingEntries: [(offset: Int, track: any Playable)]) -> some View {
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
                player.remove(at: IndexSet(upcomingEntries.map(\.offset)))
            } label: {
                Text(tr("清空"))
                    .font(metrics.clearFont)
            }
            .buttonStyle(
                PlayerGlassCapsuleButtonStyle(
                    overDarkBackdrop: isOverDarkNowPlaying,
                    horizontalPadding: 11,
                    verticalPadding: 4
                )
            )
            .disabled(upcomingEntries.isEmpty)
        }
        .padding(.horizontal, metrics.headerHorizontalPadding)
        .frame(height: metrics.headerHeight)
        .textCase(nil)
    }

    private func rows(upcomingEntries: [(offset: Int, track: any Playable)]) -> some View {
        let lastOffset = upcomingEntries.last?.offset
        let heldPlayer = player
        return ForEach(upcomingEntries, id: \.track.uniqueId) { entry in
            DesktopQueueRow(
                trackID: entry.track.uniqueId,
                track: entry.track,
                offset: entry.offset,
                presentation: presentation,
                metrics: metrics,
                overDarkBackdrop: isOverDarkNowPlaying,
                onPlay: { heldPlayer.play(at: entry.offset) },
                onRemove: { heldPlayer.remove(at: IndexSet(integer: entry.offset)) }
            )
            .equatable()
            .padding(.horizontal, 6)

            if entry.offset != lastOffset {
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

/// 值等判重的待播队列单行视图，避免订阅播放器全局状态引起无效重绘。
struct DesktopQueueRow: View, Equatable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    nonisolated let trackID: String
    let track: any Playable
    nonisolated let offset: Int
    nonisolated let presentation: DesktopQueuePresentation
    let metrics: DesktopQueueMetrics
    nonisolated var overDarkBackdrop: Bool = false
    let onPlay: () -> Void
    let onRemove: () -> Void

    @State private var isRowHovered = false

    nonisolated static func == (lhs: DesktopQueueRow, rhs: DesktopQueueRow) -> Bool {
        lhs.trackID == rhs.trackID
            && lhs.offset == rhs.offset
            && lhs.presentation == rhs.presentation
            && lhs.overDarkBackdrop == rhs.overDarkBackdrop
    }

    var body: some View {
        HStack(spacing: metrics.rowOuterSpacing) {
            Button(action: onPlay) {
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
                Button(tr("立即播放"), systemImage: "play.fill", action: onPlay)
                Button(tr("从队列移除"), systemImage: "minus.circle", role: .destructive, action: onRemove)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(isRowHovered ? 0.92 : 0.45))
                    .frame(width: metrics.menuSize, height: metrics.menuSize)
                    .contentShape(.circle)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .tint(.primary)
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

import QishuiCore
import SwiftUI
import TelegramDesignSystem

enum DesktopBottomPlayerMetrics {
    static let outerWidth: CGFloat = 736
    static let outerHeight: CGFloat = 54
    static let horizontalInset: CGFloat = 9
    static let transportWidth: CGFloat = 148
    static let clusterSpacing: CGFloat = 9
    static let trailingControlSpacing: CGFloat = 1
    static let regularGlobalInsetHeight: CGFloat = 70
    static let issueGlobalInsetHeight: CGFloat = 100
    static let cornerRadius: CGFloat = 27
}

enum DesktopPlayerMotion {
    static let nowPlayingContentDelay: Duration = .milliseconds(300)
    static let playbackSymbolSpeed = 2.0
    static let artworkHover = Animation.spring(duration: 0.26, bounce: 0.12)
    static let artworkRest = Animation.smooth(duration: 0.18)
    static let progressExpand = Animation.smooth(duration: 0.13)
    static let progressCollapse = Animation.smooth(duration: 0.17)
    static let progressPress = Animation.spring(duration: 0.20, bounce: 0.12)
    static let volumeExpand = Animation.easeInOut(duration: 0.25)
    static let volumeCollapse = Animation.easeInOut(duration: 0.25)
    static let nowPlayingPresentation = Animation.spring(duration: 0.30, bounce: 0.02)

    static func progress(expanded: Bool) -> Animation {
        expanded ? progressExpand : progressCollapse
    }

    static func volume(expanded: Bool) -> Animation {
        expanded ? volumeExpand : volumeCollapse
    }
}

struct DesktopTabBottomPlayer: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player

    var body: some View {
        if player.current != nil {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                DesktopBottomPlayer()
                    .frame(width: DesktopBottomPlayerMetrics.outerWidth)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.leading, 24 + model.ui.tabLeadingInset)
            .padding(.trailing, 24 + reservedTrailingWidth)
            .padding(.bottom, 10)
        }
    }

    private var reservedTrailingWidth: CGFloat {
        model.ui.inspector == nil ? 0 : DesktopMainWindowMetrics.playerSidePanelWidth
    }
}

struct DesktopTabBottomPlayerInset: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        if player.current != nil {
            Color.clear
                .frame(height: player.playbackProblem == nil
                    ? DesktopBottomPlayerMetrics.regularGlobalInsetHeight
                    : DesktopBottomPlayerMetrics.issueGlobalInsetHeight)
                .accessibilityHidden(true)
        }
    }
}

struct DesktopBottomPlayer: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @State private var isVolumeExpanded = false

    var body: some View {
        surfacedPlayer
            .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    @ViewBuilder private var surfacedPlayer: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) {
                playerContent.glassEffect(
                    .regular,
                    in: .rect(cornerRadius: DesktopBottomPlayerMetrics.cornerRadius)
                )
            }
        } else {
            playerContent
                .background(
                    .regularMaterial,
                    in: .rect(cornerRadius: DesktopBottomPlayerMetrics.cornerRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: DesktopBottomPlayerMetrics.cornerRadius,
                        style: .continuous
                    )
                    .stroke(.white.opacity(0.42), lineWidth: 0.65)
                }
        }
    }

    private var playerContent: some View {
        VStack(spacing: 0) {
            if let problem = player.playbackProblem {
                HStack(spacing: 8) {
                    Label(problem.message, systemImage: problem.symbol)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button("Thử lại") { player.retry() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }

            HStack(spacing: 0) {
                DesktopPlaybackControls()
                    .frame(width: DesktopBottomPlayerMetrics.transportWidth)

                Color.clear.frame(width: DesktopBottomPlayerMetrics.clusterSpacing)

                if let track = player.current {
                    DesktopBottomMetadataSlot(track: track)
                        .frame(maxWidth: .infinity)
                }

                Color.clear.frame(width: DesktopBottomPlayerMetrics.clusterSpacing)

                if !isVolumeExpanded {
                    qualityMenuPill

                    Color.clear.frame(width: 4)

                    inspectorButton(.lyrics, systemImage: "text.quote", title: localized("Lời bài hát"))

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.comments, systemImage: "bubble.left.and.bubble.right", title: localized("Bình luận"))

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.queue, systemImage: "list.bullet", title: localized("Hàng đợi"))

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)
                }

                DesktopVolumeControl(isExpanded: $isVolumeExpanded)
            }
            .padding(.horizontal, DesktopBottomPlayerMetrics.horizontalInset)
            .frame(
                width: DesktopBottomPlayerMetrics.outerWidth,
                height: DesktopBottomPlayerMetrics.outerHeight
            )
        }
    }

    private var qualityMenuPill: some View {
        let badge = (player.activeQuality ?? player.preferredQuality).badgeLabel
        let isLossless = (player.activeQuality ?? player.preferredQuality) == .lossless
            || (player.activeQuality ?? player.preferredQuality) == .hiRes

        return Menu {
            Section("Chất lượng phát Qishui") {
                ForEach(QishuiAudioQuality.allCases) { tier in
                    Button {
                        player.preferredQuality = tier
                    } label: {
                        HStack {
                            Text(tier.displayTitle)
                            if player.preferredQuality == tier {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            Divider()
            Button {
                model.floatingLyrics.toggle()
            } label: {
                Label(
                    lyricsPrefs.desktopLyricsEnabled ? "Tắt lời nổi trên màn hình" : "Bật lời nổi trên màn hình",
                    systemImage: "captions.bubble"
                )
            }
        } label: {
            Text(badge)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(isLossless ? QishuiBrandTokens.sodaMint : Color.primary.opacity(0.78))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(
                    (isLossless ? QishuiBrandTokens.sodaMint : Color.primary).opacity(0.12),
                    in: .capsule
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Chọn chất lượng âm thanh & lời nổi")
    }

    private func inspectorButton(
        _ destination: DesktopInspector,
        systemImage: String,
        title: String
    ) -> some View {
        let isSelected = model.ui.inspector == destination

        return Button {
            model.ui.toggleInspector(destination)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(isSelected ? MusicTint.accent : Color.primary)
                .frame(width: 34, height: 34)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(Text(title))
    }
}

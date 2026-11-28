import QipaoCore
import SwiftUI
import TelegramDesignSystem

enum DesktopBottomPlayerMetrics {
    static let outerWidth: CGFloat = 758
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
    static let nowPlayingPresentation = Animation.spring(duration: 0.40, bounce: 0.0)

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isHiddenByNowPlaying = model.ui.isNowPlayingPresented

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
            .opacity(isHiddenByNowPlaying ? 0 : 1)
            .offset(y: isHiddenByNowPlaying ? 26 : 0)
            .scaleEffect(isHiddenByNowPlaying ? 0.96 : 1.0, anchor: .bottom)
            .allowsHitTesting(!isHiddenByNowPlaying)
            .accessibilityHidden(isHiddenByNowPlaying)
            .animation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation,
                       value: isHiddenByNowPlaying)
            .animation(reduceMotion ? nil : DesktopMainWindowMetrics.presentationAnimation,
                       value: model.ui.inspector != nil)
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
    @State private var showsEffectPopover = false
    @State private var showsQualityPopover = false
    @State private var showsListenTogetherPopover = false

    var body: some View {
        surfacedPlayer
            .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    @ViewBuilder private var surfacedPlayer: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) {
                playerContent.glassEffect(
                    .regular,
                    in: .rect(cornerRadius: DesktopBottomPlayerMetrics.cornerRadius)
                )
            }
        } else {
            fallbackPlayerSurface
        }
        #else
        fallbackPlayerSurface
        #endif
    }

    private var fallbackPlayerSurface: some View {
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

    private var playerContent: some View {
        VStack(spacing: 0) {
            if let problem = player.playbackProblem {
                HStack(spacing: 8) {
                    Label(problem.message, systemImage: problem.symbol)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button(tr("重试")) { player.retry() }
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
                    audioEffectButton

                    Color.clear.frame(width: 4)

                    qualityMenuPill

                    Color.clear.frame(width: 3)

                    listenTogetherButton

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.lyrics, systemImage: "text.quote", title: "歌词")

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.comments, systemImage: "bubble.left.and.bubble.right", title: "评论")

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.queue, systemImage: "list.bullet", title: "播放队列")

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

    private var audioEffectButton: some View {
        let isActive = player.audioEffect != .off
            || player.customEQProfile.isEnabled
            || player.isVocalSingActive
            || player.isChorusPreviewMode
        let badgeLabel: String = {
            if player.isVocalSingActive { return tr("伴奏") }
            if player.customEQProfile.isEnabled { return "EQ" }
            return player.audioEffect.shortBadge
        }()
        return Button {
            showsEffectPopover.toggle()
        } label: {
            HStack(spacing: 3.5) {
                if player.isChorusPreviewMode {
                    Circle()
                        .fill(MusicTint.accent)
                        .frame(width: 4.5, height: 4.5)
                }
                Text(badgeLabel)
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(isActive ? MusicTint.accent : Color.primary.opacity(0.76))
            .padding(.horizontal, 6.5)
            .padding(.vertical, 3)
            .background(
                (isActive ? MusicTint.accent : Color.primary).opacity(0.11),
                in: .capsule
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(tr("汽水音效与副歌巡航"))
        .popover(isPresented: $showsEffectPopover, arrowEdge: .top) {
            QipaoAudioEffectPopover()
                .environmentObject(player)
        }
    }

    private var listenTogetherButton: some View {
        let isRoomActive = model.listenTogether.isActive
        return Button {
            showsListenTogetherPopover.toggle()
        } label: {
            Image(systemName: isRoomActive ? "person.2.wave.2.fill" : "person.2.wave.2")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isRoomActive ? MusicTint.accent : Color.primary)
                .frame(width: 32, height: 34)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(tr("一起听"))
        .accessibilityLabel(Text(tr("一起听")))
        .popover(isPresented: $showsListenTogetherPopover, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(model.library)
        }
    }

    private var qualityMenuPill: some View {
        let activeTier = player.activeQuality ?? player.preferredQuality
        let badge = player.playbackRate != 1.0
            ? "\(activeTier.badgeLabel)·\(player.playbackSpeedLabel)"
            : activeTier.badgeLabel
        let isHighSpec = activeTier == .lossless || activeTier == .hiRes || activeTier == .spatial

        return Button {
            showsQualityPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isHighSpec ? QipaoBrandTokens.sodaMint : Color.primary.opacity(0.78))

                if activeTier.requiredVIPTier != .none {
                    QipaoCommentVIPBadge(tier: activeTier.requiredVIPTier)
                        .scaleEffect(0.84)
                        .frame(width: activeTier.requiredVIPTier == .svip ? 25 : 20, height: 12)
                }
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 3)
            .background(
                (isHighSpec ? QipaoBrandTokens.sodaMint : Color.primary).opacity(0.11),
                in: .capsule
            )
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(tr("音质详情、倍速与音频输出设备"))
        .popover(isPresented: $showsQualityPopover, arrowEdge: .top) {
            QipaoSoundQualityPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(lyricsPrefs)
        }
    }

    private func inspectorButton(
        _ destination: DesktopInspector,
        systemImage: String,
        title: String
    ) -> some View {
        let isSelected = model.ui.inspector == destination
        let localizedTitle = tr(title)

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
        .help(localizedTitle)
        .accessibilityLabel(Text(localizedTitle))
    }
}

import QipaoCore
import SwiftUI
import TelegramDesignSystem

enum DesktopBottomPlayerMetrics {
    static let outerWidth: CGFloat = 758
    static let outerHeight: CGFloat = 54
    static let horizontalInset: CGFloat = 9
    static let transportWidth: CGFloat = 148
    static let clusterSpacing: CGFloat = 9
    static let trailingControlSpacing: CGFloat = 2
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
            .allowsHitTesting(!isHiddenByNowPlaying)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isHiddenByNowPlaying)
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

/// 底部 758×54 悬浮液态玻璃迷你播放栏。
struct DesktopBottomPlayer: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @State private var isVolumeExpanded = false
    @State private var showsAudioStudioPopover = false
    @State private var showsListenTogetherPopover = false

    var body: some View {
        surfacedPlayer
            .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    @ViewBuilder
    private var surfacedPlayer: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            playerContent
                .background {
                    Color.clear
                        .glassEffect(
                            .regular,
                            in: .rect(cornerRadius: DesktopBottomPlayerMetrics.cornerRadius, style: .continuous)
                        )
                        .allowsHitTesting(false)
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
                .stroke(.white.opacity(0.32), lineWidth: 0.65)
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
                        .buttonStyle(QipaoGlassChipButtonStyle(isSelected: false, horizontalPadding: 10, verticalPadding: 3))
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
                    audioStudioButton

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    listenTogetherButton

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.lyrics, systemImage: "quote.bubble", activeImage: "quote.bubble.fill", title: "歌词")
                        .contextMenu {
                            Button(tr("切换悬浮桌面歌词"), systemImage: "captions.bubble") {
                                model.floatingLyrics.toggle()
                            }
                        }

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.comments, systemImage: "bubble.left.and.bubble.right", activeImage: "bubble.left.and.bubble.right.fill", title: "评论")

                    Color.clear.frame(width: DesktopBottomPlayerMetrics.trailingControlSpacing)

                    inspectorButton(.queue, systemImage: "list.bullet", activeImage: "list.bullet", title: "播放队列")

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

    private var audioStudioButton: some View {
        let isActive = player.audioEffect != .off
            || player.customEQProfile.isEnabled
            || player.isVocalSingActive
            || player.isChorusPreviewMode
        return Button {
            showsAudioStudioPopover.toggle()
        } label: {
            Image(systemName: "slider.vertical.3")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isActive ? MusicTint.onAccent : Color.primary.opacity(0.78))
                .frame(width: 30, height: 30)
                .background {
                    if isActive {
                        Circle().fill(MusicTint.accent)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.92, hoverScale: 1.05))
        .help(tr("汽水音效与均衡器"))
        .popover(isPresented: $showsAudioStudioPopover, arrowEdge: .top) {
            DesktopAudioStudioView()
                .environment(model)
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
                .foregroundStyle(isRoomActive ? MusicTint.onAccent : Color.primary.opacity(0.78))
                .frame(width: 32, height: 32)
                .background {
                    if isRoomActive {
                        Circle().fill(MusicTint.accent)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.92, hoverScale: 1.05))
        .help(tr("好友一起听"))
        .popover(isPresented: $showsListenTogetherPopover, arrowEdge: .top) {
            DesktopListenTogetherPopover()
                .environment(model)
                .environmentObject(player)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(library)
        }
    }

    private func inspectorButton(
        _ destination: DesktopInspector,
        systemImage: String,
        activeImage: String,
        title: String
    ) -> some View {
        let isSelected = model.ui.inspector == destination
        return Button {
            model.ui.toggleInspector(destination)
        } label: {
            Image(systemName: isSelected ? activeImage : systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isSelected ? MusicTint.onAccent : Color.primary.opacity(0.82))
                .frame(width: 32, height: 32)
                .background {
                    if isSelected {
                        Circle().fill(MusicTint.accent)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.92, hoverScale: 1.05))
        .help(tr(title))
        .accessibilityLabel(Text(tr(title)))
    }
}

import SwiftUI
import TelegramDesignSystem

/// 底部迷你播放栏播放传输控制按钮组。
struct DesktopPlaybackControls: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        HStack(spacing: 0) {
            shuffleButton.frame(width: 28, height: 28)
            previousButton.frame(width: 28, height: 28)
            playButton.frame(width: 36, height: 36)
            nextButton.frame(width: 28, height: 28)
            repeatButton.frame(width: 28, height: 28)
        }
        .frame(width: 148, height: 36)
        .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.90, hoverScale: 1.05))
        .foregroundStyle(.primary)
    }

    private var shuffleButton: some View {
        Button {
            player.setShuffled(!player.isShuffled)
        } label: {
            Image(systemName: "shuffle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(player.isShuffled ? Color.primary : Color.primary.opacity(0.45))
                .frame(width: 26, height: 26)
                .background {
                    if player.isShuffled {
                        Circle().fill(Color.primary.opacity(0.12))
                    }
                }
        }
        .help(tr(player.isShuffled ? "关闭随机播放" : "开启随机播放"))
    }

    private var previousButton: some View {
        Button {
            player.previous()
        } label: {
            Image(systemName: "backward.fill")
                .font(.system(size: 13, weight: .semibold))
        }
        .disabled(!player.hasPrevious)
        .help(tr("上一首"))
    }

    private var playButton: some View {
        Button {
            player.toggle()
        } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 19, weight: .semibold))
                .contentTransition(
                    .symbolEffect(.replace, options: .speed(DesktopPlayerMotion.playbackSymbolSpeed))
                )
        }
        .keyboardShortcut(DesktopPlaybackKeyboardShortcuts.togglePlayback)
        .help(tr(player.isPlaying ? "暂停（空格键）" : "播放（空格键）"))
    }

    private var nextButton: some View {
        Button {
            player.next()
        } label: {
            Image(systemName: "forward.fill")
                .font(.system(size: 13, weight: .semibold))
        }
        .disabled(!player.hasNext)
        .help(tr("下一首"))
    }

    private var repeatButton: some View {
        Button {
            player.cycleRepeatMode()
        } label: {
            Image(systemName: player.repeatSystemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(player.repeatMode == .off ? Color.primary.opacity(0.45) : Color.primary)
                .frame(width: 26, height: 26)
                .background {
                    if player.repeatMode != .off {
                        Circle().fill(Color.primary.opacity(0.12))
                    }
                }
        }
        .help(repeatHelp)
    }

    private var repeatHelp: String {
        switch player.repeatMode {
        case .off: return tr("列表循环")
        case .all: return tr("单曲循环")
        case .one: return tr("顺序播放")
        }
    }
}

struct DesktopVolumeControl: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var isExpanded: Bool
    @State private var isPillHovered = false
    @State private var isVolumeTrackHovered = false
    @State private var volumeBeforeMute: Float?

    var body: some View {
        surfacedControl
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(.capsule)
            .onHover { hovering in
                isPillHovered = hovering
                guard !hovering, isExpanded else { return }
                setExpanded(false)
            }
            .animation(
                reduceMotion ? nil : DesktopPlayerMotion.volume(expanded: isExpanded),
                value: isExpanded
            )
    }

    @ViewBuilder
    private var surfacedControl: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            controlContent.glassEffect(
                isExpanded ? .regular : .identity,
                in: .capsule
            )
        } else {
            controlContent.background {
                if isExpanded {
                    Capsule().fill(Color.primary.opacity(0.08))
                }
            }
        }
        #else
        controlContent.background {
            if isExpanded {
                Capsule().fill(Color.primary.opacity(0.08))
            }
        }
        #endif
    }

    private var controlContent: some View {
        HStack(spacing: isExpanded ? 14 : 0) {
            if isExpanded {
                volumeTrack
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            Button {
                if !isExpanded {
                    setExpanded(true)
                } else if let before = volumeBeforeMute {
                    player.volume = before
                    volumeBeforeMute = nil
                } else {
                    volumeBeforeMute = player.volume
                    player.volume = 0
                }
            } label: {
                Image(systemName: volumeSymbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(PlayerSpringInteractiveButtonStyle(pressScale: 0.92, hoverScale: 1.05))
            .help(tr(isExpanded ? "静音" : "调节音量"))
        }
        .padding(.leading, isExpanded ? 10 : 9)
        .padding(.trailing, 9)
        .frame(height: 36)
        .contentShape(.capsule)
    }

    @ViewBuilder
    private var volumeTrack: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            volumeSlider
                .sliderThumbVisibility(isVolumeTrackHovered ? .visible : .hidden)
                .onHover { isVolumeTrackHovered = $0 }
        } else {
            volumeSlider
        }
        #else
        volumeSlider
        #endif
    }

    private var volumeSlider: some View {
        Slider(
            value: Binding(
                get: { Double(player.volume) },
                set: { player.volume = Float($0) }
            ),
            in: 0...1
        )
        .tint(MusicTint.accent)
        .controlSize(.small)
        .frame(width: 64, height: 18)
        .accessibilityLabel(Text(tr("音量")))
        .help(tr("音量"))
    }

    private var volumeSymbol: String {
        switch player.volume {
        case ...0.001: "speaker.slash.fill"
        case ..<0.35: "speaker.wave.1.fill"
        case ..<0.7: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.volume(expanded: expanded)) {
            isExpanded = expanded
        }
    }
}

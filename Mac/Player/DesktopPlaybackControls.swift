import SwiftUI
import TelegramDesignSystem

/// Coda × Apple Music Liquid Glass transport cluster (`backward.fill`, `play.fill`/`pause.fill`, `forward.fill`),
/// with right-click quick access to Shuffle & Repeat modes.
struct DesktopPlaybackControls: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PlayerLiquidGlassGroup(spacing: 4) {
            HStack(spacing: 4) {
                previousButton
                playButton
                nextButton
            }
        }
        .frame(height: 38)
        .foregroundStyle(.primary)
        .contextMenu {
            Button {
                player.setShuffled(!player.isShuffled)
            } label: {
                Label(
                    tr(player.isShuffled ? "关闭随机播放" : "开启随机播放"),
                    systemImage: "shuffle"
                )
            }
            Button {
                player.cycleRepeatMode()
            } label: {
                Label(repeatHelp, systemImage: player.repeatSystemImage)
            }
        }
    }

    private var previousButton: some View {
        Button {
            player.previous()
        } label: {
            Image(systemName: "backward.fill")
                .font(.system(size: 14.5, weight: .semibold))
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 32))
        .disabled(!player.hasPrevious)
        .help(tr("上一首"))
    }

    private var playButton: some View {
        Button {
            player.toggle()
        } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 17.5, weight: .bold))
                .contentTransition(
                    reduceMotion
                        ? .identity
                        : .symbolEffect(.replace, options: .speed(DesktopPlayerMotion.playbackSymbolSpeed))
                )
        }
        .buttonStyle(
            PlayerGlassCircleButtonStyle(
                size: 38,
                tint: player.isPlaying ? MusicTint.accent : nil,
                isSelected: player.isPlaying
            )
        )
        .keyboardShortcut(DesktopPlaybackKeyboardShortcuts.togglePlayback)
        .help(tr(player.isPlaying ? "暂停（空格键）" : "播放（空格键）"))
    }

    private var nextButton: some View {
        Button {
            player.next()
        } label: {
            Image(systemName: "forward.fill")
                .font(.system(size: 14.5, weight: .semibold))
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 32))
        .disabled(!player.hasNext)
        .help(tr("下一首"))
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
    @State private var isVolumeTrackHovered = false
    @State private var volumeBeforeMute: Float?

    var body: some View {
        Group {
            if isExpanded {
                expandedControl
            } else {
                collapsedButton
            }
        }
        .onHover { hovering in
            guard !hovering, isExpanded else { return }
            setExpanded(false)
        }
        .animation(
            reduceMotion ? nil : DesktopPlayerMotion.volume(expanded: isExpanded),
            value: isExpanded
        )
    }

    private var collapsedButton: some View {
        Button {
            setExpanded(true)
        } label: {
            Image(systemName: volumeSymbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(player.volume <= 0.001 ? MusicTint.accent : .primary)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .buttonStyle(PlayerGlassCircleButtonStyle(size: 32))
        .help(tr("调节音量（右键静音）"))
        .contextMenu {
            Button(tr(player.volume > 0.001 ? "静音" : "取消静音"), systemImage: "speaker.slash") {
                toggleMute()
            }
        }
    }

    @ViewBuilder
    private var expandedControl: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            expandedBody
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            expandedFallback
        }
        #else
        expandedFallback
        #endif
    }

    private var expandedFallback: some View {
        expandedBody
            .background(.ultraThinMaterial, in: .capsule)
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.75)
            }
    }

    private var expandedBody: some View {
        HStack(spacing: 8) {
            volumeTrack
                .transition(.move(edge: .trailing).combined(with: .opacity))

            Button {
                toggleMute()
            } label: {
                Image(systemName: volumeSymbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(player.volume <= 0.001 ? MusicTint.accent : .primary)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(PlayerSpringTransportButtonStyle(haloSize: 24))
            .help(tr(player.volume > 0.001 ? "静音" : "取消静音"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 7)
        .frame(height: 32)
        .contentShape(.capsule)
    }

    @ViewBuilder private var volumeTrack: some View {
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
        .frame(width: 72, height: 18)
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

    private func toggleMute() {
        if let before = volumeBeforeMute {
            player.volume = before
            volumeBeforeMute = nil
        } else {
            volumeBeforeMute = max(player.volume, 0.2)
            player.volume = 0
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.volume(expanded: expanded)) {
            isExpanded = expanded
        }
    }
}

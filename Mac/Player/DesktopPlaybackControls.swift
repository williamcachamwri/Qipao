import SwiftUI
import TelegramDesignSystem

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
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    private var shuffleButton: some View {
        Button {
            player.setShuffled(!player.isShuffled)
        } label: {
            Image(systemName: "shuffle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(player.isShuffled ? MusicTint.accent : .primary.opacity(0.58))
        }
        .help(player.isShuffled ? "Tắt phát ngẫu nhiên" : "Phát ngẫu nhiên")
    }

    private var previousButton: some View {
        Button {
            player.previous()
        } label: {
            Image(systemName: "backward.fill")
                .font(.system(size: 13, weight: .semibold))
        }
        .disabled(!player.hasPrevious)
        .help("Bài trước")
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
        .help(player.isPlaying ? "Tạm dừng (phím cách)" : "Phát (phím cách)")
    }

    private var nextButton: some View {
        Button {
            player.next()
        } label: {
            Image(systemName: "forward.fill")
                .font(.system(size: 13, weight: .semibold))
        }
        .disabled(!player.hasNext)
        .help("Bài tiếp theo")
    }

    private var repeatButton: some View {
        Button {
            player.cycleRepeatMode()
        } label: {
            Image(systemName: player.repeatSystemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(player.repeatMode == .off ? .primary.opacity(0.58) : MusicTint.accent)
        }
        .help(repeatHelp)
    }

    private var repeatHelp: String {
        switch player.repeatMode {
        case .off: return "Lặp lại toàn bộ"
        case .all: return "Lặp lại một bài"
        case .one: return "Không lặp lại"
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
        surfacedControl
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(.capsule)
            .onHover { hovering in
                guard !hovering, isExpanded else { return }
                setExpanded(false)
            }
            .animation(
                reduceMotion ? nil : DesktopPlayerMotion.volume(expanded: isExpanded),
                value: isExpanded
            )
    }

    @ViewBuilder private var surfacedControl: some View {
        if #available(macOS 26.0, *) {
            controlContent.glassEffect(
                isExpanded ? .regular.interactive() : .identity,
                in: .capsule
            )
        } else {
            controlContent.background {
                if isExpanded {
                    Capsule().fill(Color.primary.opacity(0.08))
                }
            }
        }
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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Tắt tiếng" : "Hiện âm lượng")
        }
        .padding(.leading, isExpanded ? 10 : 9)
        .padding(.trailing, 9)
        .frame(height: 36)
        .contentShape(.capsule)
    }

    @ViewBuilder private var volumeTrack: some View {
        if #available(macOS 26.0, *) {
            volumeSlider
                .sliderThumbVisibility(isVolumeTrackHovered ? .visible : .hidden)
                .onHover { isVolumeTrackHovered = $0 }
        } else {
            volumeSlider
        }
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
        .accessibilityLabel("Âm lượng")
        .help("Âm lượng")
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

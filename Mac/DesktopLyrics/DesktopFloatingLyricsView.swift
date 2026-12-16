import QipaoLyrics
import Support
import SwiftUI
import QipaoDesignSystem

/// 逐字卡拉渐变桌面悬浮歌词视图，支持液态玻璃悬停工具栏、多色预设、字号缩放与双语注音。
struct DesktopFloatingLyricsView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var prefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var visibilityState: FloatingLyricsVisibilityState? = nil
    let onClose: () -> Void
    let onToggleLock: () -> Void

    @State private var isHovered = false

    private var isPanelVisible: Bool {
        visibilityState?.isVisible ?? true
    }

    private var palette: QipaoDesktopLyricsTokens.PalettePreset {
        QipaoDesktopLyricsTokens.PalettePreset(rawValue: prefs.desktopLyricsPaletteRaw)
            ?? .classicCrimson
    }

    var body: some View {
        let shouldPauseTimeline = !isPanelVisible
            || !player.isPlaying
            || player.current == nil
            || lyrics.lines.isEmpty

        VStack(spacing: 6) {
            if isHovered && !prefs.desktopLyricsLocked {
                hoverToolbar
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98))
                    )
            } else {
                Spacer().frame(height: QipaoDesktopLyricsTokens.controlBarHeight)
            }

            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: shouldPauseTimeline)) { context in
                let smoothTime = player.smoothPlaybackTime(at: context.date)
                let snap = lyrics.activeSnapshot(at: smoothTime)
                lyricStage(active: snap.active, next: snap.next, now: snap.adjustedTime)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.0), value: snap.active?.id)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background {
            if isHovered && !prefs.desktopLyricsLocked {
                floatingGlassPanelSurface
            }
        }
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.0)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private var floatingGlassPanelSurface: some View {
        let shape = RoundedRectangle(
            cornerRadius: QipaoDesktopLyricsTokens.cornerRadius,
            style: .continuous
        )
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            shape
                .fill(.black.opacity(0.46))
                .glassEffect(.regular, in: .rect(cornerRadius: QipaoDesktopLyricsTokens.cornerRadius))
        } else {
            fallbackPanelSurface(shape)
        }
        #else
        fallbackPanelSurface(shape)
        #endif
    }

    private func fallbackPanelSurface(_ shape: RoundedRectangle) -> some View {
        shape
            .fill(.ultraThinMaterial)
            .overlay {
                shape.fill(.black.opacity(0.48))
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.28), .white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
            }
            .shadow(color: .black.opacity(0.32), radius: 14, y: 5)
    }

    private var hoverToolbar: some View {
        SurfaceGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                Text(player.current?.displayTitle ?? tr("汽水音乐"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(1)
                    .frame(maxWidth: 168, alignment: .leading)

                Spacer(minLength: 6)

                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .disabled(!player.hasPrevious)
                .help(tr("上一首"))

                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp.byLayer))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 27, prominent: true, onDarkBackdrop: true))
                .help(tr(player.isPlaying ? "暂停" : "播放"))

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .disabled(!player.hasNext)
                .help(tr("下一首"))

                Rectangle()
                    .fill(.white.opacity(0.16))
                    .frame(width: 0.5, height: 14)
                    .padding(.horizontal, 2)

                Button {
                    prefs.desktopLyricsFontSize = max(20, prefs.desktopLyricsFontSize - 2)
                } label: {
                    Text("A−")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .help(tr("缩小歌词字号"))

                Button {
                    prefs.desktopLyricsFontSize = min(44, prefs.desktopLyricsFontSize + 2)
                } label: {
                    Text("A+")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .help(tr("放大歌词字号"))

                HStack(spacing: 4) {
                    ForEach(QipaoDesktopLyricsTokens.PalettePreset.allCases) { preset in
                        Button {
                            prefs.desktopLyricsPaletteRaw = preset.rawValue
                        } label: {
                            Circle()
                                .fill(preset.activeGradient)
                                .frame(width: 13, height: 13)
                                .overlay {
                                    Circle()
                                        .strokeBorder(.white, lineWidth: palette == preset ? 1.6 : 0.4)
                                }
                        }
                        .buttonStyle(SurfaceGlassCircleButtonStyle(size: 21, onDarkBackdrop: true))
                        .help(tr(preset.title))
                    }
                }
                .padding(.horizontal, 2)

                Button {
                    prefs.desktopLyricsRomanization.toggle()
                } label: {
                    Text(tr("音"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(prefs.desktopLyricsRomanization ? QipaoBrandTokens.sodaMint : .white.opacity(0.68))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .help(tr("显示 / 隐藏拼音与罗马音注音"))

                Button {
                    prefs.desktopLyricsBilingual.toggle()
                } label: {
                    Text(tr("译"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(prefs.desktopLyricsBilingual ? QipaoBrandTokens.sodaMint : .white.opacity(0.68))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .help(tr("显示 / 隐藏双语歌词"))

                Button(action: onToggleLock) {
                    Image(systemName: prefs.desktopLyricsLocked ? "lock.fill" : "lock.open")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .help(tr("锁定桌面歌词（可通过 ⌘⌥L 或程序坞菜单解锁）"))

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .buttonStyle(SurfaceGlassCircleButtonStyle(size: 25, onDarkBackdrop: true))
                .help(tr("关闭桌面歌词（⌘⇧D）"))
            }
        }
        .frame(height: QipaoDesktopLyricsTokens.controlBarHeight)
    }

    @ViewBuilder
    private func lyricStage(active: LyricLine?, next: LyricLine?, now: TimeInterval) -> some View {
        let _ = AppLocalization.shared.language
        if let active {
            VStack(spacing: 3) {
                if prefs.desktopLyricsRomanization,
                   let roma = active.romanization,
                   !roma.isEmpty {
                    let progress = syllableProgressFraction(for: active, at: now)
                    let romaFont = Font.system(size: max(12.5, prefs.desktopLyricsFontSize * 0.48), weight: .semibold, design: .rounded)
                    ZStack {
                        Text(roma)
                            .font(romaFont)
                            .foregroundStyle(.white.opacity(0.76))
                            .shadow(color: .black.opacity(0.88), radius: 3, y: 1)

                        Text(roma)
                            .font(romaFont)
                            .foregroundStyle(palette.activeGradient)
                            .mask {
                                Self.featheredKaraokeMask(progress: progress)
                            }
                    }
                    .lineLimit(1)
                }

                karaokeLine(active, now: now)

                if prefs.desktopLyricsBilingual,
                   let trans = active.translation,
                   !trans.isEmpty {
                    Text(trans)
                        .font(.system(size: max(14, prefs.desktopLyricsFontSize * 0.56), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                        .lineLimit(1)
                } else if let next {
                    Text(next.text)
                        .font(.system(size: max(14, prefs.desktopLyricsFontSize * 0.54), weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .shadow(color: .black.opacity(0.82), radius: 3, y: 1)
                        .lineLimit(1)
                }
            }
        } else if player.current != nil {
            VStack(spacing: 3) {
                Text(lyrics.isLoading ? tr("正在加载歌词…") : tr(lyrics.errorMessage ?? "暂无歌词"))
                    .font(.system(size: prefs.desktopLyricsFontSize * 0.82, weight: .bold))
                    .foregroundStyle(palette.activeGradient)
                    .shadow(color: .black.opacity(0.88), radius: 4, y: 1.5)
                    .lineLimit(1)

                if let title = player.current?.displayTitle, !title.isEmpty {
                    Text(title)
                        .font(.system(size: max(12.5, prefs.desktopLyricsFontSize * 0.46), weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .shadow(color: .black.opacity(0.82), radius: 3, y: 1)
                        .lineLimit(1)
                }
            }
        } else {
            Text(tr("汽水音乐"))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .shadow(color: .black.opacity(0.85), radius: 4, y: 1.5)
        }
    }

    private func karaokeLine(_ line: LyricLine, now: TimeInterval) -> some View {
        let progress = syllableProgressFraction(for: line, at: now)
        let font = Font.system(size: prefs.desktopLyricsFontSize, weight: .heavy, design: .rounded)

        return ZStack {
            Text(line.text)
                .font(font)
                .foregroundStyle(.white.opacity(0.88))
                .shadow(color: .black.opacity(0.92), radius: 4, y: 1.5)

            Text(line.text)
                .font(font)
                .foregroundStyle(palette.activeGradient)
                .mask {
                    Self.featheredKaraokeMask(progress: progress)
                }
        }
        .lineLimit(1)
    }

    private static func featheredKaraokeMask(progress: CGFloat) -> some View {
        let p = min(max(progress, 0), 1)
        let feather: CGFloat = 0.055
        let lead = min(max(p * (1 + feather) - feather, 0), 1)
        let tail = min(max(p * (1 + feather), 0), 1)
        return LinearGradient(
            stops: [
                .init(color: .white, location: 0),
                .init(color: .white, location: lead),
                .init(color: .clear, location: max(lead + 0.0001, tail)),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func syllableProgressFraction(for line: LyricLine, at now: TimeInterval) -> CGFloat {
        if !line.syllables.isEmpty {
            let count = line.syllables.count
            var totalWeight: Double = 0
            var weights: [Double] = []
            weights.reserveCapacity(count)
            for syl in line.syllables {
                let w = Self.opticalSyllableWeight(syl.text)
                weights.append(w)
                totalWeight += w
            }
            guard totalWeight > 0 else { return 1 }

            var sungWeight: Double = 0
            for idx in 0..<count {
                let syl = line.syllables[idx]
                let weight = weights[idx]
                var effectiveEnd = syl.endTime
                if idx + 1 < count {
                    let nextStart = line.syllables[idx + 1].startTime
                    let gap = nextStart - effectiveEnd
                    if gap > 0, gap <= 0.16 {
                        effectiveEnd = nextStart
                    }
                }
                if now >= effectiveEnd {
                    sungWeight += weight
                } else if now > syl.startTime {
                    let span = max(effectiveEnd - syl.startTime, 0.008)
                    sungWeight += weight * ((now - syl.startTime) / span)
                    break
                } else {
                    break
                }
            }
            return CGFloat(min(max(sungWeight / totalWeight, 0), 1))
        }
        guard let dur = line.duration, dur > 0 else { return 1 }
        return CGFloat(min(max((now - line.time) / dur, 0), 1))
    }

    private static func opticalSyllableWeight(_ text: String) -> Double {
        guard !text.isEmpty else { return 0.5 }
        var sum: Double = 0
        for ch in text {
            if ch.isWhitespace {
                sum += 0.28
            } else if let sc = ch.unicodeScalars.first {
                if sc.value >= 0x2E80 {
                    sum += 1.32
                } else {
                    switch sc {
                    case "i", "l", "j", "I", "'", ".", ",", "!":
                        sum += 0.62
                    case "f", "t", "r", "1":
                        sum += 0.78
                    case "m", "w", "M", "W":
                        sum += 1.42
                    case "A"..."Z":
                        sum += 1.16
                    default:
                        sum += 1.0
                    }
                }
            } else {
                sum += 1.0
            }
        }
        return max(sum, 0.25)
    }
}

import QipaoLyrics
import Support
import SwiftUI
import TelegramDesignSystem

/// Karaoke word-by-word desktop overlay view with hover chrome, palette presets, font scaling, and bilingual subtitle.
struct DesktopFloatingLyricsView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var prefs: LyricsPreferences

    let onClose: () -> Void
    let onToggleLock: () -> Void

    @State private var isHovered = false

    private var palette: QipaoDesktopLyricsTokens.PalettePreset {
        QipaoDesktopLyricsTokens.PalettePreset(rawValue: prefs.desktopLyricsPaletteRaw)
            ?? .classicCrimson
    }

    var body: some View {
        VStack(spacing: 6) {
            if isHovered && !prefs.desktopLyricsLocked {
                hoverToolbar
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                Spacer().frame(height: QipaoDesktopLyricsTokens.controlBarHeight)
            }

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !player.isPlaying)) { context in
                let smoothTime = player.smoothPlaybackTime(at: context.date)
                let snap = lyrics.activeSnapshot(at: smoothTime)
                lyricStage(active: snap.active, next: snap.next, now: snap.adjustedTime)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.spring(duration: 0.28, bounce: 0.0), value: snap.active?.id)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background {
            if isHovered && !prefs.desktopLyricsLocked {
                RoundedRectangle(
                    cornerRadius: QipaoDesktopLyricsTokens.cornerRadius,
                    style: .continuous
                )
                .fill(.black.opacity(0.62))
                .overlay {
                    RoundedRectangle(
                        cornerRadius: QipaoDesktopLyricsTokens.cornerRadius,
                        style: .continuous
                    )
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.7)
                }
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.16)) {
                isHovered = hovering
            }
        }
    }

    private var hoverToolbar: some View {
        HStack(spacing: 10) {
            Text(player.current?.displayTitle ?? tr("汽水音乐"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .frame(maxWidth: 180, alignment: .leading)

            Spacer()

            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
            }
            .disabled(!player.hasPrevious)

            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
            }

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
            }
            .disabled(!player.hasNext)

            Divider().frame(height: 14)

            Button {
                prefs.desktopLyricsFontSize = max(20, prefs.desktopLyricsFontSize - 2)
            } label: {
                Text("A−").font(.system(size: 11, weight: .bold))
            }

            Button {
                prefs.desktopLyricsFontSize = min(44, prefs.desktopLyricsFontSize + 2)
            } label: {
                Text("A+").font(.system(size: 11, weight: .bold))
            }

            ForEach(QipaoDesktopLyricsTokens.PalettePreset.allCases) { preset in
                Button {
                    prefs.desktopLyricsPaletteRaw = preset.rawValue
                } label: {
                    Circle()
                        .fill(preset.activeGradient)
                        .frame(width: 13, height: 13)
                        .overlay {
                            Circle()
                                .strokeBorder(.white, lineWidth: palette == preset ? 1.6 : 0)
                        }
                }
                .help(tr(preset.title))
            }

            Button {
                prefs.desktopLyricsRomanization.toggle()
            } label: {
                Text(tr("音"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(prefs.desktopLyricsRomanization ? QipaoBrandTokens.sodaMint : .white.opacity(0.55))
            }
            .help(tr("显示 / 隐藏拼音与罗马音注音"))

            Button {
                prefs.desktopLyricsBilingual.toggle()
            } label: {
                Text(tr("译"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(prefs.desktopLyricsBilingual ? QipaoBrandTokens.sodaMint : .white.opacity(0.55))
            }
            .help(tr("显示 / 隐藏双语歌词"))

            Button(action: onToggleLock) {
                Image(systemName: prefs.desktopLyricsLocked ? "lock.fill" : "lock.open")
            }
            .help(tr("锁定桌面歌词（可通过 ⌘⌥L 或程序坞菜单解锁）"))

            Button(action: onClose) {
                Image(systemName: "xmark")
            }
            .help(tr("关闭桌面歌词（⌘⇧D）"))
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(0.92))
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
                            .mask(alignment: .leading) {
                                Rectangle()
                                    .scaleEffect(x: max(0.0001, progress), y: 1, anchor: .leading)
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
                .mask(alignment: .leading) {
                    Rectangle()
                        .scaleEffect(x: max(0.0001, progress), y: 1, anchor: .leading)
                }
        }
        .lineLimit(1)
    }

    private func syllableProgressFraction(for line: LyricLine, at now: TimeInterval) -> CGFloat {
        if !line.syllables.isEmpty {
            let totalChars = max(line.syllables.reduce(0) { $0 + max($1.text.count, 1) }, 1)
            var sungChars: Double = 0
            for syl in line.syllables {
                let weight = Double(max(syl.text.count, 1))
                if now >= syl.endTime {
                    sungChars += weight
                } else if now > syl.startTime {
                    let span = max(syl.endTime - syl.startTime, 0.01)
                    sungChars += weight * ((now - syl.startTime) / span)
                    break
                } else {
                    break
                }
            }
            return CGFloat(min(max(sungChars / Double(totalChars), 0), 1))
        }
        guard let dur = line.duration, dur > 0 else { return 1 }
        return CGFloat(min(max((now - line.time) / dur, 0), 1))
    }
}

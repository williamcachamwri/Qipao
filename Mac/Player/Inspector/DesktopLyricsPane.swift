import Combine
import DoniLyrics
import DoniLyricsDesktop
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopLyricsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var player: Player
    @State private var isPaneHovered = false

    let isActive: Bool
    var isPresented: Bool = true
    var keepsPlaybackFocusSynchronized: Bool = false
    var compact = true
    var allowsLyricBlur = true
    var focusLift: CGFloat = 0

    var body: some View {
        @Bindable var lyricSettings = Lyrics.settings
        let currentSize = Int(lyricSettings.lyricsFontSize.rounded())

        // Pass plain references (NOT `@ObservedObject`) so `Player.elapsed` 5Hz ticks
        // never invalidate `DesktopLyricsPaneIsolator.body` or interrupt 120Hz lyric cascades!
        ZStack(alignment: .topTrailing) {
            DesktopLyricsPaneIsolator(
                player: player,
                lyrics: lyrics,
                isActive: isActive,
                isPresented: isPresented,
                keepsPlaybackFocusSynchronized: keepsPlaybackFocusSynchronized,
                compact: compact,
                allowsLyricBlur: allowsLyricBlur,
                focusLift: focusLift
            )

            HStack(spacing: 6) {
                // Live Lyrics Font Size Control (`A−  26  A+`)
                HStack(spacing: 0) {
                    Button {
                        lyricSettings.lyricsFontSize = max(16, (lyricSettings.lyricsFontSize - 2).rounded())
                    } label: {
                        Text("A−")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(currentSize <= 16)
                    .help(tr("缩小歌词字号"))

                    Button {
                        lyricSettings.lyricsFontSize = 26
                    } label: {
                        Text("\(currentSize)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .opacity(0.76)
                            .frame(minWidth: 22, minHeight: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(tr("点击重置默认字号（26pt）"))

                    Button {
                        lyricSettings.lyricsFontSize = min(44, (lyricSettings.lyricsFontSize + 2).rounded())
                    } label: {
                        Text("A+")
                            .font(.system(size: 11.5, weight: .semibold))
                            .frame(width: 26, height: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(currentSize >= 44)
                    .help(tr("放大歌词字号"))
                }
                .foregroundStyle(compact ? Color.secondary : Color.white.opacity(0.86))
                .padding(.horizontal, 4)
                .background(
                    compact ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.black.opacity(0.34)),
                    in: .capsule
                )
                .overlay {
                    Capsule().strokeBorder(
                        compact ? Color.primary.opacity(0.08) : Color.white.opacity(0.16),
                        lineWidth: 0.5
                    )
                }

                if compact, let track = player.current {
                    Button {
                        model.ui.openLyricPoster(for: track)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.artframe")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(tr("歌词海报"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(.regularMaterial, in: .capsule)
                        .overlay {
                            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(tr("打开歌词海报工坊"))
                }
            }
            .padding(.top, compact ? 10 : 6)
            .padding(.trailing, compact ? 12 : 4)
            .opacity(isPaneHovered ? 1.0 : 0.0)
            .animation(.easeOut(duration: 0.16), value: isPaneHovered)
        }
        .onHover { isPaneHovered = $0 }
    }
}

private struct DesktopLyricsPaneIsolator: View {
    let player: Player
    let lyrics: Lyrics

    let isActive: Bool
    let isPresented: Bool
    let keepsPlaybackFocusSynchronized: Bool
    let compact: Bool
    let allowsLyricBlur: Bool
    let focusLift: CGFloat

    @State private var store: PlayerStore
    @State private var words: DesktopLyricsModel
    @State private var initialFocusID: LyricLine.ID?

    @MainActor
    init(
        player: Player,
        lyrics: Lyrics,
        isActive: Bool,
        isPresented: Bool,
        keepsPlaybackFocusSynchronized: Bool,
        compact: Bool,
        allowsLyricBlur: Bool,
        focusLift: CGFloat
    ) {
        self.player = player
        self.lyrics = lyrics
        self.isActive = isActive
        self.isPresented = isPresented
        self.keepsPlaybackFocusSynchronized = keepsPlaybackFocusSynchronized
        self.compact = compact
        self.allowsLyricBlur = allowsLyricBlur
        self.focusLift = focusLift

        if let track = player.current {
            lyrics.load(track)
        }

        let seededStore = PlayerStore()
        let seededWords = DesktopLyricsModel()
        Self.synchronizeAll(store: seededStore, words: seededWords, player: player, lyrics: lyrics, forceProgress: true)
        let seededFocusID = Self.resolveFocusID(lines: seededWords.lyrics, store: seededStore)

        _store = State(initialValue: seededStore)
        _words = State(initialValue: seededWords)
        _initialFocusID = State(initialValue: seededFocusID)
    }

    var body: some View {
        DesktopLyricsColumn(
            compact: compact,
            allowsLyricBlur: allowsLyricBlur,
            isActive: isActive,
            isPresented: isPresented,
            keepsPlaybackFocusSynchronized: keepsPlaybackFocusSynchronized,
            focusLift: focusLift,
            initialFocusID: initialFocusID,
            player: store,
            lyrics: words,
            settings: Lyrics.settings
        )
        .onAppear {
            publishAll(forceProgress: true)
        }
        .onChange(of: isPresented) { _, presented in
            if presented { publishAll(forceProgress: true) }
        }
        .onChange(of: isActive) { _, active in
            if active { publishAll(forceProgress: true) }
        }
        .onReceive(player.elapsedSubject) { seconds in
            guard isPresented || isActive else { return }
            let target = seconds + LyricsPreferences.shared.offset
            let estimated = store.estimatedProgress()
            let drift = abs(target - estimated)
            // During normal 1.0x playback, `store.estimatedProgress()` extrapolates smoothly at 120Hz.
            // Re-anchor `store.progress` when drift exceeds 45ms (seek, stall, or audio startup)
            // so lyrics lock immediately to actual audio output without resetting `sampledAt` 5x/sec.
            if !store.isPlaying || drift > 0.045 {
                store.progress = target
                if drift > 0.28 {
                    store.seekRevision += 1
                }
            }
        }
        .onReceive(player.$isPlaying) { _ in
            syncPlaybackClockFromEngine(bumpSeekRevision: false)
        }
        .onReceive(player.$playbackRate) { _ in
            syncPlaybackClockFromEngine(bumpSeekRevision: false)
        }
        .onReceive(player.$isFetchingFile) { fetching in
            syncPlaybackClockFromEngine(bumpSeekRevision: !fetching)
        }
        .onReceive(player.$isBuffering) { buffering in
            syncPlaybackClockFromEngine(bumpSeekRevision: !buffering)
        }
        .onReceive(player.$current) { track in
            if let track {
                lyrics.load(track)
            }
            publishAll(forceProgress: true)
        }
        .onReceive(lyrics.$lines) { lines in
            words.lyrics = lines
            syncPlaybackClockFromEngine(bumpSeekRevision: true)
            initialFocusID = Self.resolveFocusID(lines: lines, store: store)
        }
        .onReceive(lyrics.$isLoading) { loading in
            words.isLoading = loading
        }
        .onReceive(lyrics.$errorMessage) { err in
            words.errorMessage = err.map { tr($0) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .qishuiLanguageDidChange)) { _ in
            words.errorMessage = lyrics.errorMessage.map { tr($0) }
        }
    }

    @MainActor
    private func syncPlaybackClockFromEngine(bumpSeekRevision: Bool) {
        let actuallyPlaying = player.isPlaying && !player.isFetchingFile && !player.isBuffering
        store.progress = player.smoothPlaybackTime() + LyricsPreferences.shared.offset
        if store.isPlaying != actuallyPlaying {
            store.isPlaying = actuallyPlaying
        }
        let targetRate: Double = actuallyPlaying ? Double(player.playbackRate) : 0
        if store.rate != targetRate {
            store.rate = targetRate
        }
        if bumpSeekRevision {
            store.seekRevision += 1
        }
    }

    @MainActor
    private func publishAll(forceProgress: Bool) {
        Self.synchronizeAll(store: store, words: words, player: player, lyrics: lyrics, forceProgress: forceProgress)
        initialFocusID = Self.resolveFocusID(lines: words.lyrics, store: store)
    }

    @MainActor
    private static func synchronizeAll(
        store: PlayerStore,
        words: DesktopLyricsModel,
        player: Player,
        lyrics: Lyrics,
        forceProgress: Bool
    ) {
        let nextSong = player.current.map {
            Song(
                id: $0.uniqueId,
                name: $0.displayTitle,
                artistText: $0.displayPerformer,
                album: Album(artworkURL: $0.coverUniqueId.flatMap(URL.init(string:))),
                shareURL: URL(string: "https://music.douyin.com/qishui/share/track?track_id=\($0.uniqueId)")
                    ?? URL(string: "https://www.qishui.com/")!
            )
        }
        if store.currentSong != nextSong {
            store.currentSong = nextSong
        }

        let actuallyPlaying = player.isPlaying && !player.isFetchingFile && !player.isBuffering
        let targetProgress = player.smoothPlaybackTime() + LyricsPreferences.shared.offset
        if forceProgress || !actuallyPlaying || abs(targetProgress - store.estimatedProgress()) > 0.045 {
            store.progress = targetProgress
        }
        if store.isPlaying != actuallyPlaying {
            store.isPlaying = actuallyPlaying
        }
        let targetRate: Double = actuallyPlaying ? Double(player.playbackRate) : 0
        if store.rate != targetRate {
            store.rate = targetRate
        }
        store.onSeek = { [weak store, player] seconds in
            player.seek(to: max(0, seconds - LyricsPreferences.shared.offset))
            store?.seekRevision += 1
        }
        if words.lyrics != lyrics.lines {
            words.lyrics = lyrics.lines
        }
        if words.isLoading != lyrics.isLoading {
            words.isLoading = lyrics.isLoading
        }
        let localizedErr = lyrics.errorMessage.map { tr($0) }
        if words.errorMessage != localizedErr {
            words.errorMessage = localizedErr
        }
        if words.songID != player.current?.uniqueId {
            words.songID = player.current?.uniqueId
        }
    }

    @MainActor
    private static func resolveFocusID(lines: [LyricLine], store: PlayerStore) -> LyricLine.ID? {
        guard !lines.isEmpty else { return nil }
        let hasSyllable = lines.contains(where: \.isSyllableSynced)
        let advance = Lyrics.settings.effectiveLyricsAdvanceTime(hasSyllableSyncedLyrics: hasSyllable)
        let playbackTime = store.estimatedProgress() + advance
        return LyricPlaybackTimeline.position(at: playbackTime, in: lines).highlightedLyricID
            ?? lines.first?.id
    }
}

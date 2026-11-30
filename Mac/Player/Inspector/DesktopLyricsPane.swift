import Combine
import QipaoLyrics
import QipaoLyricsDesktop
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopLyricsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        let effectiveActive = isActive && !model.ui.isMainWindowOccluded
        let effectivePresented = isPresented && !model.ui.isMainWindowOccluded
        // Pass plain references (NOT `@ObservedObject`) so `Player.elapsed` 5Hz ticks
        // never invalidate `DesktopLyricsPaneIsolator.body` or interrupt lyric cascades!
        ZStack(alignment: .topTrailing) {
            DesktopLyricsPaneIsolator(
                player: player,
                lyrics: lyrics,
                isActive: effectiveActive,
                isPresented: effectivePresented,
                keepsPlaybackFocusSynchronized: keepsPlaybackFocusSynchronized,
                compact: compact,
                allowsLyricBlur: allowsLyricBlur && !reduceMotion,
                focusLift: focusLift
            )
            .environment(\.lyricsRenderingIsActive, effectiveActive)

            if compact, let track = player.current {
                let isRomaOn = Lyrics.settings.lyricsRomanizationEnabled
                PlayerLiquidGlassGroup(spacing: 6) {
                    HStack(spacing: 6) {
                        Button {
                            Lyrics.settings.lyricsRomanizationEnabled.toggle()
                        } label: {
                            Text(tr("音"))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(isRomaOn ? MusicTint.accent : .primary)
                        }
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                tint: isRomaOn ? MusicTint.accent : nil,
                                isSelected: isRomaOn,
                                horizontalPadding: 9,
                                verticalPadding: 4.5
                            )
                        )
                        .help(tr(isRomaOn ? "关闭歌词注音（右键选择显示范围）" : "开启歌词注音（拼音 / 罗马音）"))

                        Button {
                            model.ui.openLyricPoster(for: track)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "photo.artframe")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(tr("歌词海报"))
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                horizontalPadding: 10,
                                verticalPadding: 4.5
                            )
                        )
                        .help(tr("打开歌词海报工坊"))
                    }
                }
                .padding(.top, 10)
                .padding(.trailing, 12)
                .opacity(isPaneHovered ? 1.0 : 0.0)
                .scaleEffect(isPaneHovered || reduceMotion ? 1.0 : 0.96, anchor: .topTrailing)
                .allowsHitTesting(isPaneHovered)
                .animation(
                    reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.80),
                    value: isPaneHovered
                )
            }
        }
        .onHover { isPaneHovered = $0 }
        .onAppear {
            configureAppleMusicLyricsExperience()
        }
    }

    @MainActor
    private func configureAppleMusicLyricsExperience() {
        let settings = Lyrics.settings
        if !settings.lyricsTapToSeek {
            settings.lyricsTapToSeek = true
        }
        if !settings.lyricsGlowEnabled {
            settings.lyricsGlowEnabled = true
        }
        if settings.lyricsCurrentLineScale < 1.03 {
            settings.lyricsCurrentLineScale = 1.04
        }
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
        .onReceive(NotificationCenter.default.publisher(for: .qipaoLanguageDidChange)) { _ in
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
            let audioTarget = max(0, seconds - LyricsPreferences.shared.offset)
            player.seek(to: audioTarget)
            if !player.isPlaying {
                player.resume()
            }
            if let store {
                store.progress = seconds + 0.015
                store.isPlaying = true
                store.rate = Double(player.playbackRate)
                store.seekRevision += 1
            }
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

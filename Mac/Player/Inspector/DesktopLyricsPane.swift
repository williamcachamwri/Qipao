import DoniLyrics
import DoniLyricsDesktop
import SwiftUI
import TelegramDesignSystem

struct DesktopLyricsPane: View {
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var player: Player

    let isActive: Bool
    var isPresented: Bool = true
    var keepsPlaybackFocusSynchronized: Bool = false
    var compact = true
    var allowsLyricBlur = true
    var focusLift: CGFloat = 0

    var body: some View {
        DesktopLyricsPaneBody(
            player: player,
            lyrics: lyrics,
            isActive: isActive,
            isPresented: isPresented,
            keepsPlaybackFocusSynchronized: keepsPlaybackFocusSynchronized,
            compact: compact,
            allowsLyricBlur: allowsLyricBlur,
            focusLift: focusLift
        )
    }
}

private struct DesktopLyricsPaneBody: View {
    @ObservedObject var player: Player
    @ObservedObject var lyrics: Lyrics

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
        Self.synchronize(store: seededStore, words: seededWords, player: player, lyrics: lyrics)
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
        .onAppear(perform: publish)
        .onChange(of: isPresented) { _, presented in
            if presented { publish() }
        }
        .onChange(of: isActive) { _, active in
            if active { publish() }
        }
        .onChange(of: player.elapsed) { _, seconds in
            store.progress = seconds + LyricsPreferences.shared.offset
        }
        .onChange(of: player.isPlaying) { _, playing in
            store.isPlaying = playing
            store.rate = playing ? 1 : 0
        }
        .onChange(of: player.current?.uniqueId) { _, _ in publish() }
        .onChange(of: lyrics.lines.count) { _, _ in publish() }
        .onChange(of: lyrics.errorMessage) { _, _ in publish() }
        .task(id: player.current?.uniqueId) {
            guard let track = player.current else { return }
            lyrics.load(track)
            publish()
        }
    }

    @MainActor
    private func publish() {
        Self.synchronize(store: store, words: words, player: player, lyrics: lyrics)
        initialFocusID = Self.resolveFocusID(lines: words.lyrics, store: store)
    }

    @MainActor
    private static func synchronize(
        store: PlayerStore,
        words: DesktopLyricsModel,
        player: Player,
        lyrics: Lyrics
    ) {
        store.currentSong = player.current.map {
            Song(
                id: $0.uniqueId,
                name: $0.displayTitle,
                artistText: $0.displayPerformer,
                album: Album(artworkURL: $0.coverUniqueId.flatMap(URL.init(string:))),
                shareURL: URL(string: "https://music.douyin.com/qishui/share/track?track_id=\($0.uniqueId)")
                    ?? URL(string: "https://www.qishui.com/")!
            )
        }
        store.progress = player.elapsed + LyricsPreferences.shared.offset
        store.isPlaying = player.isPlaying
        store.rate = player.isPlaying ? 1 : 0
        store.onSeek = { [weak store, player] seconds in
            player.seek(to: max(0, seconds - LyricsPreferences.shared.offset))
            store?.seekRevision += 1
        }
        words.lyrics = lyrics.lines
        words.isLoading = lyrics.isLoading
        words.errorMessage = lyrics.errorMessage
        words.songID = player.current?.uniqueId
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

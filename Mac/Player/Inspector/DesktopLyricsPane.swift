import DoniLyrics
import DoniLyricsDesktop
import SwiftUI
import TelegramDesignSystem

struct DesktopLyricsPane: View {
    @EnvironmentObject private var lyrics: Lyrics
    @EnvironmentObject private var player: Player
    let isActive: Bool
    var compact = true
    var allowsLyricBlur = true
    var focusLift: CGFloat = 0

    @State private var store: PlayerStore
    @State private var words: DesktopLyricsModel

    init(
        isActive: Bool,
        compact: Bool = true,
        allowsLyricBlur: Bool = true,
        focusLift: CGFloat = 0
    ) {
        self.isActive = isActive
        self.compact = compact
        self.allowsLyricBlur = allowsLyricBlur
        self.focusLift = focusLift
        _store = State(initialValue: PlayerStore())
        _words = State(initialValue: DesktopLyricsModel())
    }

    var body: some View {
        DesktopLyricsColumn(
            compact: compact,
            allowsLyricBlur: allowsLyricBlur,
            isActive: isActive,
            focusLift: focusLift,
            player: store,
            lyrics: words,
            settings: Lyrics.settings
        )
        .onAppear(perform: publish)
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
        }
    }

    private func publish() {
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
}

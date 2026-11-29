import Foundation
import Observation

/// Desktop root state owner shared across scenes, menu commands, Dock menu, and floating `NSPanel` lyrics.
@MainActor
@Observable
final class DesktopAppModel {
    let session = QipaoSession()
    let catalog = QipaoCatalogController()
    let library = Library.shared
    let artwork = CoverArtwork.shared
    let player = Player(library: .shared)
    let lyrics = Lyrics.shared
    let lyricsPrefs = LyricsPreferences.shared
    let ui = DesktopUIState()
    let floatingLyrics = DesktopFloatingLyricsController()
    let menuBar = DesktopMenuBarController()
    let menuBarPrefs = DesktopMenuBarPreferences.shared
    let dockPlayer = DesktopDockMiniPlayerController()
    let dockPlayerPrefs = DesktopDockMiniPlayerPreferences.shared
    let listenTogether = ListenTogetherController()
    let updater = SparkleUpdaterController()

    @ObservationIgnored private var hasBootstrapped = false

    init() {
        catalog.bindFavoriteSync(library: library)
        player.onTrackStarted = { [weak self] track in
            guard let self else { return }
            self.catalog.noteMediaExposed(track)
            if self.listenTogether.isActive {
                self.listenTogether.noteTrackChanged(player: self.player)
            }
        }
        player.onRequestAutoplayTracks = { [weak self] seed in
            guard let self else { return [] }
            return await self.catalog.fetchAutoplayContinuation(
                after: seed,
                existingQueue: self.player.queue,
                library: self.library
            )
        }
        floatingLyrics.bind(player: player, lyrics: lyrics, prefs: lyricsPrefs)
        menuBar.bind(model: self)
        dockPlayer.bind(model: self)
    }

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        player.restore()
        floatingLyrics.syncVisibility()
    }

    func sessionDidBecomeAuthorized() {
        catalog.syncAll(
            into: library,
            player: player,
            authorName: session.profile?.displayName ?? "汽水 AI 创作"
        )
        floatingLyrics.syncVisibility()
    }

    private func endSession() async -> Bool {
        catalog.reset()
        player.stop()
        floatingLyrics.hide()
        let wiped = await library.wipe()
        _ = artwork.clearCache()
        return wiped
    }

    func installTeardown() {
        session.onSessionEnded = { [weak self] in
            guard let self else { return }
            _ = await self.endSession()
        }
    }

    func signOut() async {
        _ = await endSession()
        session.logOut()
    }
}

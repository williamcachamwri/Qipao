import AVFoundation
import Foundation
import Support

/// Audio playback engine abstraction over `AVAudioPlayer` (exact zero-latency seeks on decrypted `.m4a` files).
@MainActor
protocol SongEngine: AnyObject {
    var duration: TimeInterval { get }
    var durationIsExact: Bool { get }
    var currentTime: TimeInterval { get set }
    var volume: Float { get set }
    var onEnd: (@MainActor () -> Void)? { get set }
    var isProducingSound: Bool { get }
    var isWaitingForData: Bool { get }
    var transportFailure: AudioStreamError? { get }
    var isReadyToPlay: Bool { get }
    func play()
    func pause()
    func stop()
    func prime()
}

@MainActor
final class FileSongEngine: NSObject, SongEngine, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    var onEnd: (@MainActor () -> Void)?

    private init(player: AVAudioPlayer) {
        self.player = player
        super.init()
    }

    static func load(path: String) async -> FileSongEngine? {
        let url = URL(fileURLWithPath: path)
        let handoff = await Task.detached(priority: .userInitiated) {
            FileSongHandoff(player: try? AVAudioPlayer(contentsOf: url))
        }.value
        guard let player = handoff.player else { return nil }
        let engine = FileSongEngine(player: player)
        player.delegate = engine
        return engine
    }

    var duration: TimeInterval { player.duration }
    var durationIsExact: Bool { true }
    var currentTime: TimeInterval {
        get { player.currentTime }
        set { player.currentTime = newValue }
    }
    var volume: Float {
        get { player.volume }
        set { player.volume = newValue }
    }

    func play() { player.play() }
    func pause() { player.pause() }
    func stop() { player.stop() }
    func prime() { player.prepareToPlay() }

    var isProducingSound: Bool { player.isPlaying }
    var isWaitingForData: Bool { false }
    var transportFailure: AudioStreamError? { nil }
    var isReadyToPlay: Bool { true }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.onEnd?()
        }
    }
}

private struct FileSongHandoff: @unchecked Sendable {
    let player: AVAudioPlayer?
}

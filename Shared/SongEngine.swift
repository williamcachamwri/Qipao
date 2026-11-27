import AVFoundation
import Foundation
import Support

/// Audio and video playback engine abstraction over `AVAudioPlayer` (low-overhead audio files)
/// and `AVPlayer` (video-muxed `.mp4` MVs, Douyin `ugc_video`s, `ugc_clip`s, and fallback containers).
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
    var videoPlayer: AVPlayer? { get }
    func play()
    func pause()
    func stop()
    func prime()
}

@MainActor
enum LocalMediaEngineLoader {
    static func load(path: String, preferAVPlayer: Bool) async -> (any SongEngine)? {
        if preferAVPlayer || path.lowercased().hasSuffix(".mp4") {
            if let avEngine = await AVPlayerSongEngine.load(path: path) {
                return avEngine
            }
        }
        if let audioEngine = await FileSongEngine.load(path: path) {
            return audioEngine
        }
        return await AVPlayerSongEngine.load(path: path)
    }
}

@MainActor
final class FileSongEngine: NSObject, SongEngine, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    var onEnd: (@MainActor () -> Void)?
    var videoPlayer: AVPlayer? { nil }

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

@MainActor
final class AVPlayerSongEngine: SongEngine {
    private let avPlayer: AVPlayer
    private let hasVisualTrack: Bool
    private let resolvedDuration: TimeInterval
    private var endObserver: NSObjectProtocol?
    var onEnd: (@MainActor () -> Void)?

    var videoPlayer: AVPlayer? {
        hasVisualTrack ? avPlayer : nil
    }

    private init(avPlayer: AVPlayer, item: AVPlayerItem, hasVisualTrack: Bool, resolvedDuration: TimeInterval) {
        self.avPlayer = avPlayer
        self.hasVisualTrack = hasVisualTrack
        self.resolvedDuration = resolvedDuration
        self.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onEnd?()
            }
        }
    }

    static func load(path: String) async -> AVPlayerSongEngine? {
        let url = URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        do {
            let isPlayable = try await asset.load(.isPlayable)
            guard isPlayable else { return nil }
            let cmDuration = try await asset.load(.duration)
            let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
            let durSeconds = cmDuration.isNumeric ? max(0, CMTimeGetSeconds(cmDuration)) : 0
            let item = AVPlayerItem(asset: asset)
            let player = AVPlayer(playerItem: item)
            player.actionAtItemEnd = .pause
            return AVPlayerSongEngine(
                avPlayer: player,
                item: item,
                hasVisualTrack: !videoTracks.isEmpty,
                resolvedDuration: durSeconds
            )
        } catch {
            return nil
        }
    }

    var duration: TimeInterval {
        if let itemDur = avPlayer.currentItem?.duration, itemDur.isNumeric {
            let s = CMTimeGetSeconds(itemDur)
            if s > 0 { return s }
        }
        return resolvedDuration
    }

    var durationIsExact: Bool { true }

    var currentTime: TimeInterval {
        get {
            let t = avPlayer.currentTime()
            return t.isNumeric ? max(0, CMTimeGetSeconds(t)) : 0
        }
        set {
            let target = CMTime(seconds: max(0, newValue), preferredTimescale: 600)
            avPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    var volume: Float {
        get { avPlayer.volume }
        set { avPlayer.volume = newValue }
    }

    func play() { avPlayer.play() }
    func pause() { avPlayer.pause() }
    func stop() {
        avPlayer.pause()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        avPlayer.replaceCurrentItem(with: nil)
    }
    func prime() {}

    var isProducingSound: Bool { avPlayer.timeControlStatus == .playing }
    var isWaitingForData: Bool { avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate }
    var transportFailure: AudioStreamError? { nil }
    var isReadyToPlay: Bool { avPlayer.status != .failed }
}

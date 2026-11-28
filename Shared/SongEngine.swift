import AVFoundation
import Darwin
import Foundation
import QishuiCore
import Support

/// Audio and video playback engine abstraction over `TunedAudioSongEngine` (`AVAudioEngine` + real-time 6-band EQ + Reverb)
/// and `AVPlayerSongEngine` (video-muxed `.mp4` MVs, Douyin `ugc_video`s, and fallback containers).
@MainActor
protocol SongEngine: AnyObject {
    var duration: TimeInterval { get }
    var durationIsExact: Bool { get }
    var currentTime: TimeInterval { get set }
    var volume: Float { get set }
    var fadeMultiplier: Float { get set }
    var playbackRate: Float { get set }
    var onEnd: (@MainActor () -> Void)? { get set }
    var isProducingSound: Bool { get }
    var isWaitingForData: Bool { get }
    var transportFailure: AudioStreamError? { get }
    var isReadyToPlay: Bool { get }
    var videoPlayer: AVPlayer? { get }
    var videoAspectRatio: CGFloat? { get }
    func applyAudioEffect(_ effect: QishuiAudioEffect)
    func setLoudnessNormalizationEnabled(_ enabled: Bool)
    func play()
    func pause()
    func stop()
    func prime()
}

@MainActor
enum LocalMediaEngineLoader {
    static func load(
        path: String,
        preferAVPlayer: Bool,
        initialEffect: QishuiAudioEffect
    ) async -> (any SongEngine)? {
        if preferAVPlayer || path.lowercased().hasSuffix(".mp4") {
            if let avEngine = await AVPlayerSongEngine.load(path: path) {
                return avEngine
            }
        }
        if let tuned = await TunedAudioSongEngine.load(path: path, initialEffect: initialEffect) {
            return tuned
        }
        if let audioEngine = await FileSongEngine.load(path: path) {
            return audioEngine
        }
        return await AVPlayerSongEngine.load(path: path)
    }
}

/// Real-time DSP audio engine powered by `AVAudioEngine` (`AVAudioPlayerNode` -> `AVAudioUnitEQ` -> `AVAudioUnitReverb` -> Output).
/// Supports zero-latency `QishuiAudioEffect` switching without restarting or glitching playback.
@MainActor
final class TunedAudioSongEngine: SongEngine {
    private static let bandFrequencies: [Float] = [60, 150, 400, 1_600, 4_500, 11_000]

    private let audioFile: AVAudioFile
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitchNode = AVAudioUnitTimePitch()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 6)
    private let reverbNode = AVAudioUnitReverb()

    private let sampleRate: Double
    private let totalFrames: AVAudioFramePosition
    private let fileDuration: TimeInterval

    private var anchorSeconds: TimeInterval = 0
    private var scheduleGeneration: UInt64 = 0
    private var isPlayingDesired = false
    private var baseVolume: Float = 1.0
    private var currentFadeMultiplier: Float = 1.0
    private let measuredLoudnessGainDB: Float
    private var isLoudnessEnabled = false

    var onEnd: (@MainActor () -> Void)?
    var videoPlayer: AVPlayer? { nil }
    var videoAspectRatio: CGFloat? { nil }

    private init?(audioFile: AVAudioFile, initialEffect: QishuiAudioEffect, measuredLoudnessGainDB: Float) {
        let format = audioFile.processingFormat
        let sr = format.sampleRate
        let len = audioFile.length
        guard sr > 0, len > 0 else { return nil }

        self.audioFile = audioFile
        self.sampleRate = sr
        self.totalFrames = len
        self.fileDuration = Double(len) / sr
        self.measuredLoudnessGainDB = measuredLoudnessGainDB

        configureEQBands()
        reverbNode.loadFactoryPreset(.largeHall2)
        reverbNode.wetDryMix = 0

        engine.attach(playerNode)
        engine.attach(timePitchNode)
        engine.attach(eqNode)
        engine.attach(reverbNode)

        engine.connect(playerNode, to: timePitchNode, format: format)
        engine.connect(timePitchNode, to: eqNode, format: format)
        engine.connect(eqNode, to: reverbNode, format: format)
        engine.connect(reverbNode, to: engine.mainMixerNode, format: format)

        applyAudioEffect(initialEffect)

        do {
            engine.prepare()
            try engine.start()
            scheduleFrom(seconds: 0)
        } catch {
            return nil
        }
    }

    static func load(path: String, initialEffect: QishuiAudioEffect) async -> TunedAudioSongEngine? {
        let url = URL(fileURLWithPath: path)
        let box = await Task.detached(priority: .userInitiated) {
            guard let file = try? AVAudioFile(forReading: url) else {
                return AudioFileHandoff(file: nil, loudnessGainDB: 0)
            }
            let gainDB = Self.estimateLoudnessGainDB(for: file)
            file.framePosition = 0
            return AudioFileHandoff(file: file, loudnessGainDB: gainDB)
        }.value
        guard let file = box.file else { return nil }
        return TunedAudioSongEngine(
            audioFile: file,
            initialEffect: initialEffect,
            measuredLoudnessGainDB: box.loudnessGainDB
        )
    }

    nonisolated private static func estimateLoudnessGainDB(for file: AVAudioFile) -> Float {
        let total = file.length
        let format = file.processingFormat
        guard total > 4_096, format.channelCount > 0 else { return 0 }
        let sampleFrames: AVAudioFrameCount = 16_384
        let probeStart = min(max(0, AVAudioFramePosition(Double(total) * 0.34)), max(0, total - AVAudioFramePosition(sampleFrames)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: sampleFrames) else { return 0 }
        file.framePosition = probeStart
        do {
            try file.read(into: buffer, frameCount: sampleFrames)
        } catch {
            return 0
        }
        let framesRead = Int(buffer.frameLength)
        guard framesRead > 512, let channelData = buffer.floatChannelData else { return 0 }
        let channels = Int(format.channelCount)
        var sumSquares: Double = 0
        for ch in 0..<channels {
            let ptr = channelData[ch]
            var chSum: Double = 0
            for idx in 0..<framesRead {
                let s = Double(ptr[idx])
                chSum += s * s
            }
            sumSquares += chSum / Double(framesRead)
        }
        let meanSquare = sumSquares / Double(channels)
        guard meanSquare > 1e-9 else { return 0 }
        let rmsDBFS = Float(10.0 * log10(meanSquare))
        guard rmsDBFS > -46.0 else { return 0 }
        let targetDBFS: Float = -14.5
        let delta = targetDBFS - rmsDBFS
        return min(max(delta * 0.75, -5.5), 4.0)
    }

    private func configureEQBands() {
        for (idx, freq) in Self.bandFrequencies.enumerated() where idx < eqNode.bands.count {
            let band = eqNode.bands[idx]
            if idx == 0 {
                band.filterType = .lowShelf
            } else if idx == Self.bandFrequencies.count - 1 {
                band.filterType = .highShelf
            } else {
                band.filterType = .parametric
                band.bandwidth = 1.0
            }
            band.frequency = freq
            band.gain = 0
            band.bypass = false
        }
    }

    func applyAudioEffect(_ effect: QishuiAudioEffect) {
        let gains = effect.eqGainsDB
        for idx in 0..<min(gains.count, eqNode.bands.count) {
            eqNode.bands[idx].gain = gains[idx]
        }
        switch effect {
        case .off:
            reverbNode.wetDryMix = 0
        case .intelligent:
            reverbNode.loadFactoryPreset(.smallRoom)
            reverbNode.wetDryMix = effect.reverbWetDryMix
        case .spatial:
            reverbNode.loadFactoryPreset(.largeHall2)
            reverbNode.wetDryMix = effect.reverbWetDryMix
        case .superBass:
            reverbNode.loadFactoryPreset(.mediumRoom)
            reverbNode.wetDryMix = effect.reverbWetDryMix
        case .pureVocal:
            reverbNode.loadFactoryPreset(.mediumChamber)
            reverbNode.wetDryMix = effect.reverbWetDryMix
        case .vinylRetro:
            reverbNode.loadFactoryPreset(.plate)
            reverbNode.wetDryMix = effect.reverbWetDryMix
        }
    }

    var duration: TimeInterval { fileDuration }
    var durationIsExact: Bool { true }

    var currentTime: TimeInterval {
        get {
            if let nodeTime = playerNode.lastRenderTime,
               nodeTime.isSampleTimeValid,
               let playerTime = playerNode.playerTime(forNodeTime: nodeTime) {
                var played = Double(playerTime.sampleTime) / sampleRate
                if isPlayingDesired, nodeTime.isHostTimeValid {
                    let nowHostSec = AVAudioTime.seconds(forHostTime: mach_absolute_time())
                    let renderHostSec = AVAudioTime.seconds(forHostTime: nodeTime.hostTime)
                    let hostDelta = nowHostSec - renderHostSec
                    if hostDelta > 0, hostDelta < 0.25 {
                        played += hostDelta * Double(timePitchNode.rate)
                    }
                }
                return min(max(0, anchorSeconds + max(0, played)), fileDuration)
            }
            return min(max(0, anchorSeconds), fileDuration)
        }
        set {
            let clamped = min(max(0, newValue), max(0, fileDuration - 0.05))
            let wasPlaying = isPlayingDesired
            scheduleFrom(seconds: clamped)
            if wasPlaying {
                ensureEngineRunning()
                playerNode.play()
            }
        }
    }

    func setLoudnessNormalizationEnabled(_ enabled: Bool) {
        isLoudnessEnabled = enabled
        eqNode.globalGain = enabled ? measuredLoudnessGainDB : 0
    }

    var volume: Float {
        get { baseVolume }
        set {
            baseVolume = min(max(newValue, 0), 1)
            engine.mainMixerNode.outputVolume = min(max(baseVolume * currentFadeMultiplier, 0), 1)
        }
    }

    var fadeMultiplier: Float {
        get { currentFadeMultiplier }
        set {
            currentFadeMultiplier = min(max(newValue, 0), 1)
            engine.mainMixerNode.outputVolume = min(max(baseVolume * currentFadeMultiplier, 0), 1)
        }
    }

    var playbackRate: Float {
        get { timePitchNode.rate }
        set {
            let clamped = min(max(newValue, 0.5), 2.5)
            timePitchNode.rate = clamped
            timePitchNode.pitch = 0
        }
    }

    func play() {
        isPlayingDesired = true
        ensureEngineRunning()
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    func pause() {
        anchorSeconds = currentTime
        isPlayingDesired = false
        playerNode.pause()
    }

    func stop() {
        isPlayingDesired = false
        scheduleGeneration &+= 1
        playerNode.stop()
        engine.stop()
    }

    func prime() {
        ensureEngineRunning()
    }

    var isProducingSound: Bool { playerNode.isPlaying }
    var isWaitingForData: Bool { false }
    var transportFailure: AudioStreamError? { nil }
    var isReadyToPlay: Bool { true }

    private func ensureEngineRunning() {
        if !engine.isRunning {
            try? engine.start()
        }
    }

    private func scheduleFrom(seconds: TimeInterval) {
        scheduleGeneration &+= 1
        let gen = scheduleGeneration
        playerNode.stop()
        anchorSeconds = seconds

        let startFrame = min(max(0, AVAudioFramePosition(seconds * sampleRate)), totalFrames)
        let remaining = totalFrames - startFrame
        guard remaining > 0 else { return }

        playerNode.scheduleSegment(
            audioFile,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(min(remaining, AVAudioFramePosition(UInt32.max))),
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.scheduleGeneration == gen, self.isPlayingDesired else { return }
                self.isPlayingDesired = false
                self.onEnd?()
            }
        }
    }
}

private struct AudioFileHandoff: @unchecked Sendable {
    let file: AVAudioFile?
    let loudnessGainDB: Float
}

@MainActor
final class FileSongEngine: NSObject, SongEngine, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    private var baseVolume: Float = 1.0
    private var currentFadeMultiplier: Float = 1.0
    var onEnd: (@MainActor () -> Void)?
    var videoPlayer: AVPlayer? { nil }
    var videoAspectRatio: CGFloat? { nil }

    private init(player: AVAudioPlayer) {
        player.enableRate = true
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

    func applyAudioEffect(_ effect: QishuiAudioEffect) {}
    func setLoudnessNormalizationEnabled(_ enabled: Bool) {}

    var duration: TimeInterval { player.duration }
    var durationIsExact: Bool { true }
    var currentTime: TimeInterval {
        get { player.currentTime }
        set { player.currentTime = newValue }
    }
    var volume: Float {
        get { baseVolume }
        set {
            baseVolume = min(max(newValue, 0), 1)
            player.volume = min(max(baseVolume * currentFadeMultiplier, 0), 1)
        }
    }
    var fadeMultiplier: Float {
        get { currentFadeMultiplier }
        set {
            currentFadeMultiplier = min(max(newValue, 0), 1)
            player.volume = min(max(baseVolume * currentFadeMultiplier, 0), 1)
        }
    }
    var playbackRate: Float {
        get { player.rate }
        set { player.rate = min(max(newValue, 0.5), 2.5) }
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
    private let detectedVideoAspect: CGFloat?
    private let resolvedDuration: TimeInterval
    private let cencLoader: QishuiCencVideoStreamLoader?
    private var desiredRate: Float = 1.0
    private var baseVolume: Float = 1.0
    private var currentFadeMultiplier: Float = 1.0
    private var endObserver: NSObjectProtocol?
    var onEnd: (@MainActor () -> Void)?

    var videoPlayer: AVPlayer? {
        hasVisualTrack ? avPlayer : nil
    }

    var videoAspectRatio: CGFloat? {
        guard hasVisualTrack else { return nil }
        if let ps = avPlayer.currentItem?.presentationSize, ps.width > 1, ps.height > 1 {
            return min(max(ps.width / ps.height, 0.45), 2.6)
        }
        return detectedVideoAspect
    }

    private init(
        avPlayer: AVPlayer,
        item: AVPlayerItem,
        hasVisualTrack: Bool,
        detectedVideoAspect: CGFloat?,
        resolvedDuration: TimeInterval,
        cencLoader: QishuiCencVideoStreamLoader? = nil
    ) {
        self.avPlayer = avPlayer
        self.hasVisualTrack = hasVisualTrack
        self.detectedVideoAspect = detectedVideoAspect
        self.resolvedDuration = resolvedDuration
        self.cencLoader = cencLoader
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

    /// Streams a remote Qishui MV / Douyin video instantly via HTTP `206` Byte Ranges (and on-the-fly CENC decryption if encrypted).
    static func loadStreamingVideo(
        trackID: String,
        candidateURLs: [URL],
        cencKeyBytes: Data?,
        fallbackAspect: CGFloat?,
        fallbackDuration: TimeInterval
    ) async -> AVPlayerSongEngine? {
        guard let firstURL = candidateURLs.first else { return nil }

        // 1. Unencrypted MP4: direct native `AVURLAsset` HTTP Range streaming (`~150ms` start)
        if cencKeyBytes == nil {
            let headers: [String: String] = [
                "User-Agent": QishuiConstants.userAgent,
                "Referer": "https://api.qishui.com/"
            ]
            for url in candidateURLs {
                let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                if let playable = try? await asset.load(.isPlayable), playable {
                    let item = AVPlayerItem(asset: asset)
                    item.preferredForwardBufferDuration = 8.0
                    item.audioTimePitchAlgorithm = .timeDomain
                    let player = AVPlayer(playerItem: item)
                    player.automaticallyWaitsToMinimizeStalling = true
                    player.actionAtItemEnd = .pause
                    return AVPlayerSongEngine(
                        avPlayer: player,
                        item: item,
                        hasVisualTrack: true,
                        detectedVideoAspect: fallbackAspect,
                        resolvedDuration: fallbackDuration
                    )
                }
            }
        }

        // 2. CENC-encrypted MP4 (or custom header mirror): `QishuiCencVideoStreamLoader` 1 MiB sliding range decryptor
        let loader = QishuiCencVideoStreamLoader(candidateURLs: candidateURLs, keyBytes: cencKeyBytes)
        let customURL = QishuiCencVideoStreamLoader.makeStreamingAssetURL(trackID: trackID.isEmpty ? firstURL.lastPathComponent : trackID)
        let asset = AVURLAsset(url: customURL)
        asset.resourceLoader.setDelegate(loader, queue: loader.delegateQueue)
        do {
            let playable = try await asset.load(.isPlayable)
            guard playable else {
                loader.stop()
                return nil
            }
            let cmDur = try? await asset.load(.duration)
            let durSecs = (cmDur?.isNumeric == true) ? max(0, CMTimeGetSeconds(cmDur!)) : fallbackDuration
            var aspect = fallbackAspect
            if let vTracks = try? await asset.loadTracks(withMediaType: .video),
               let firstVT = vTracks.first,
               let (natSize, prefTransform) = try? await firstVT.load(.naturalSize, .preferredTransform) {
                let transformed = natSize.applying(prefTransform)
                let w = abs(transformed.width)
                let h = abs(transformed.height)
                if w > 1, h > 1 {
                    aspect = min(max(w / h, 0.45), 2.6)
                }
            }
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 6.0
            item.audioTimePitchAlgorithm = .timeDomain
            let player = AVPlayer(playerItem: item)
            player.automaticallyWaitsToMinimizeStalling = true
            player.actionAtItemEnd = .pause
            return AVPlayerSongEngine(
                avPlayer: player,
                item: item,
                hasVisualTrack: true,
                detectedVideoAspect: aspect,
                resolvedDuration: durSecs,
                cencLoader: loader
            )
        } catch {
            loader.stop()
            return nil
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
            var aspect: CGFloat?
            if let firstVT = videoTracks.first,
               let (natSize, prefTransform) = try? await firstVT.load(.naturalSize, .preferredTransform) {
                let transformed = natSize.applying(prefTransform)
                let w = abs(transformed.width)
                let h = abs(transformed.height)
                if w > 1, h > 1 {
                    aspect = min(max(w / h, 0.45), 2.6)
                }
            }
            let durSeconds = cmDuration.isNumeric ? max(0, CMTimeGetSeconds(cmDuration)) : 0
            let item = AVPlayerItem(asset: asset)
            item.audioTimePitchAlgorithm = .timeDomain
            let player = AVPlayer(playerItem: item)
            player.actionAtItemEnd = .pause
            return AVPlayerSongEngine(
                avPlayer: player,
                item: item,
                hasVisualTrack: !videoTracks.isEmpty,
                detectedVideoAspect: aspect,
                resolvedDuration: durSeconds
            )
        } catch {
            return nil
        }
    }

    func applyAudioEffect(_ effect: QishuiAudioEffect) {}
    func setLoudnessNormalizationEnabled(_ enabled: Bool) {}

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
        get { baseVolume }
        set {
            baseVolume = min(max(newValue, 0), 1)
            avPlayer.volume = min(max(baseVolume * currentFadeMultiplier, 0), 1)
        }
    }

    var fadeMultiplier: Float {
        get { currentFadeMultiplier }
        set {
            currentFadeMultiplier = min(max(newValue, 0), 1)
            avPlayer.volume = min(max(baseVolume * currentFadeMultiplier, 0), 1)
        }
    }

    var playbackRate: Float {
        get { desiredRate }
        set {
            desiredRate = min(max(newValue, 0.5), 2.5)
            if avPlayer.timeControlStatus == .playing {
                avPlayer.rate = desiredRate
            }
        }
    }

    func play() { avPlayer.playImmediately(atRate: desiredRate) }
    func pause() { avPlayer.pause() }
    func stop() {
        avPlayer.pause()
        cencLoader?.stop()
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

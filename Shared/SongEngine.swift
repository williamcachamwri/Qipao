import AVFoundation
import Darwin
import Foundation
import QipaoCore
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
    var sourceSampleRateHz: Double { get }
    var sourceBitDepth: Int { get }
    func applyAudioEffect(_ effect: QipaoAudioEffect)
    func applyCustomEQProfile(_ profile: QipaoCustomEQProfile, fallbackEffect: QipaoAudioEffect)
    func setVocalAttenuation(_ attenuation: Float)
    func setLoudnessNormalizationEnabled(_ enabled: Bool)
    func play()
    func pause()
    func stop()
    func prime()
}

extension SongEngine {
    var sourceSampleRateHz: Double { 0 }
    var sourceBitDepth: Int { 0 }
}

@MainActor
enum LocalMediaEngineLoader {
    /// Lightweight container header probe (`< 0.5ms`) executed before `AVAudioEngine` mounts
    /// so `OutputDeviceMonitor` can lock the hardware DAC sample rate ahead of graph start.
    static func probeAudioFormat(path: String) async -> (sampleRateHz: Double, bitDepth: Int) {
        let url = URL(fileURLWithPath: path)
        return await Task.detached(priority: .userInitiated) {
            guard let file = try? AVAudioFile(forReading: url) else {
                return (0, 0)
            }
            return Self.extractFormatSpecs(from: file)
        }.value
    }

    nonisolated static func extractFormatSpecs(from file: AVAudioFile) -> (sampleRateHz: Double, bitDepth: Int) {
        let srcDesc = file.fileFormat.streamDescription.pointee
        let sr = srcDesc.mSampleRate > 0 ? srcDesc.mSampleRate : file.processingFormat.sampleRate
        var bits = Int(srcDesc.mBitsPerChannel)
        if bits == 0,
           srcDesc.mFormatID == kAudioFormatFLAC || srcDesc.mFormatID == kAudioFormatAppleLossless {
            switch srcDesc.mFormatFlags {
            case 1: bits = 16
            case 2: bits = 20
            case 3: bits = 24
            case 4: bits = 32
            default: break
            }
        }
        if bits < 8 || bits > 64 {
            bits = 0
        }
        return (sr, bits)
    }

    static func load(
        path: String,
        preferAVPlayer: Bool,
        initialEffect: QipaoAudioEffect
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

/// Thread-safe streaming PCM chunk feeder (`4,096` frames x `3` buffers in flight = `~92ms` response)
/// that reads `AVAudioFile` off the main thread and runs `QipaoVocalKaraokeDSP` (real-time vocal removal + stereo width).
private final class TunedAudioDSPFeeder: @unchecked Sendable {
    private static let chunkFrames: AVAudioFrameCount = 4_096
    private static let buffersInFlight = 3

    private let queue = DispatchQueue(label: "local.qipao.audioDSPFeeder", qos: .userInteractive)
    private let paramLock = NSLock()
    private let audioFile: AVAudioFile
    private let format: AVAudioFormat
    private let totalFrames: AVAudioFramePosition
    private weak var playerNode: AVAudioPlayerNode?

    private var vocalDSP: QipaoVocalKaraokeDSP
    private var generation: UInt64 = 0
    private var cursorFrame: AVAudioFramePosition = 0
    private var _vocalAttenuation: Float = 0
    private var _spatialWidth: Float = 0

    var onReachedEnd: (@Sendable (UInt64) -> Void)?

    init(audioFile: AVAudioFile, playerNode: AVAudioPlayerNode) {
        self.audioFile = audioFile
        self.format = audioFile.processingFormat
        self.totalFrames = audioFile.length
        self.playerNode = playerNode
        self.vocalDSP = QipaoVocalKaraokeDSP(sampleRate: format.sampleRate)
    }

    func setParameters(vocalAttenuation: Float, spatialWidth: Float) {
        paramLock.lock()
        _vocalAttenuation = min(max(vocalAttenuation, 0), 1)
        _spatialWidth = min(max(spatialWidth, 0), 1)
        paramLock.unlock()
    }

    private func currentParameters() -> (Float, Float) {
        paramLock.lock()
        let v = _vocalAttenuation
        let w = _spatialWidth
        paramLock.unlock()
        return (v, w)
    }

    func resetAndPrime(fromFrame startFrame: AVAudioFramePosition, generation newGen: UInt64) {
        queue.async { [weak self] in
            guard let self else { return }
            self.generation = newGen
            self.cursorFrame = min(max(0, startFrame), self.totalFrames)
            self.audioFile.framePosition = self.cursorFrame
            self.vocalDSP.reset()
            for _ in 0..<Self.buffersInFlight {
                if !self.scheduleNextChunk(expectedGen: newGen) {
                    break
                }
            }
        }
    }

    func invalidate() {
        queue.async { [weak self] in
            self?.generation &+= 1
        }
    }

    private func scheduleNextChunk(expectedGen: UInt64) -> Bool {
        guard generation == expectedGen, let playerNode else { return false }
        let remaining = totalFrames - cursorFrame
        guard remaining > 0 else { return false }

        let toRead = AVAudioFrameCount(min(AVAudioFramePosition(Self.chunkFrames), remaining))
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: toRead) else {
            return false
        }
        do {
            try audioFile.read(into: pcmBuffer, frameCount: toRead)
        } catch {
            return false
        }
        let actualFrames = Int(pcmBuffer.frameLength)
        guard actualFrames > 0 else { return false }

        cursorFrame += AVAudioFramePosition(actualFrames)
        let isFinalChunk = cursorFrame >= totalFrames

        let (vocalAtten, spatialW) = currentParameters()
        if (vocalAtten > 0.002 || spatialW > 0.002),
           format.channelCount >= 2,
           let ch = pcmBuffer.floatChannelData {
            vocalDSP.processStereo(
                left: ch[0],
                right: ch[1],
                frameCount: actualFrames,
                vocalAttenuation: vocalAtten,
                spatialWidth: spatialW
            )
        }

        playerNode.scheduleBuffer(pcmBuffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            self.queue.async { [weak self] in
                guard let self, self.generation == expectedGen else { return }
                if isFinalChunk {
                    self.onReachedEnd?(expectedGen)
                } else {
                    _ = self.scheduleNextChunk(expectedGen: expectedGen)
                }
            }
        }
        return true
    }
}

/// Real-time DSP audio engine powered by `AVAudioEngine` (`AVAudioPlayerNode` -> `AVAudioUnitTimePitch` -> `10-Band AVAudioUnitEQ` -> `AVAudioUnitReverb` -> Output).
/// Supports zero-latency 10-band parametric EQ, `QipaoAudioEffect` presets, and real-time Vocal Sing cancellation.
@MainActor
final class TunedAudioSongEngine: SongEngine {
    private static let bandFrequencies: [Float] = QipaoCustomEQProfile.frequencies

    private let audioFile: AVAudioFile
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitchNode = AVAudioUnitTimePitch()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 10)
    private let reverbNode = AVAudioUnitReverb()
    private var dspFeeder: TunedAudioDSPFeeder?

    private let sampleRate: Double
    private let detectedBitDepth: Int
    private let totalFrames: AVAudioFramePosition
    private let fileDuration: TimeInterval

    private var playbackClock: AudioNodePlaybackClock
    private var scheduleGeneration: UInt64 = 0
    nonisolated(unsafe) private var configChangeObserver: NSObjectProtocol?
    private var baseVolume: Float = 1.0
    private var currentFadeMultiplier: Float = 1.0
    private let measuredLoudnessGainDB: Float
    private var isLoudnessEnabled = false
    private var activeCustomEQ: QipaoCustomEQProfile = .flat
    private var activeEffect: QipaoAudioEffect = .off
    private var currentVocalAttenuation: Float = 0

    var onEnd: (@MainActor () -> Void)?
    var videoPlayer: AVPlayer? { nil }
    var videoAspectRatio: CGFloat? { nil }
    var sourceSampleRateHz: Double { sampleRate }
    var sourceBitDepth: Int { detectedBitDepth }

    private init?(audioFile: AVAudioFile, initialEffect: QipaoAudioEffect, measuredLoudnessGainDB: Float) {
        let format = audioFile.processingFormat
        let specs = LocalMediaEngineLoader.extractFormatSpecs(from: audioFile)
        let sr = format.sampleRate
        let len = audioFile.length
        guard sr > 0, len > 0 else { return nil }

        self.audioFile = audioFile
        self.sampleRate = specs.sampleRateHz > 0 ? specs.sampleRateHz : sr
        self.detectedBitDepth = specs.bitDepth
        self.totalFrames = len
        let computedDuration = Double(len) / sr
        self.fileDuration = computedDuration
        self.playbackClock = AudioNodePlaybackClock(fileDuration: computedDuration, sampleRate: sr)
        self.measuredLoudnessGainDB = measuredLoudnessGainDB
        self.activeEffect = initialEffect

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

        let feeder = TunedAudioDSPFeeder(audioFile: audioFile, playerNode: playerNode)
        feeder.onReachedEnd = { [weak self] completedGen in
            Task { @MainActor [weak self] in
                guard let self, self.scheduleGeneration == completedGen, self.playbackClock.isPlayingDesired else { return }
                self.playbackClock.stop()
                self.onEnd?()
            }
        }
        self.dspFeeder = feeder

        applyAudioEffect(initialEffect)

        do {
            engine.prepare()
            try engine.start()
            scheduleFrom(seconds: 0)
        } catch {
            return nil
        }

        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let resumeAt = self.playbackClock.noteConfigurationChanged() {
                    self.ensureEngineRunning()
                    self.scheduleFrom(seconds: resumeAt)
                    self.playerNode.play()
                }
            }
        }
    }

    deinit {
        if let configChangeObserver {
            NotificationCenter.default.removeObserver(configChangeObserver)
        }
    }

    static func load(path: String, initialEffect: QipaoAudioEffect) async -> TunedAudioSongEngine? {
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

    func applyAudioEffect(_ effect: QipaoAudioEffect) {
        activeEffect = effect
        refreshEQAndReverb()
    }

    func applyCustomEQProfile(_ profile: QipaoCustomEQProfile, fallbackEffect: QipaoAudioEffect) {
        activeCustomEQ = profile
        activeEffect = fallbackEffect
        dspFeeder?.setParameters(vocalAttenuation: currentVocalAttenuation, spatialWidth: profile.spatialWidth)
        refreshEQAndReverb()
    }

    func setVocalAttenuation(_ attenuation: Float) {
        currentVocalAttenuation = min(max(attenuation, 0), 1)
        dspFeeder?.setParameters(vocalAttenuation: currentVocalAttenuation, spatialWidth: activeCustomEQ.spatialWidth)
    }

    private func refreshEQAndReverb() {
        let tenBands = activeCustomEQ.resolvedTenBandGains(fallbackEffect: activeEffect)
        for idx in 0..<min(tenBands.count, eqNode.bands.count) {
            eqNode.bands[idx].gain = tenBands[idx]
        }
        updateGlobalEQGain()

        let extraSpatialWet = activeCustomEQ.spatialWidth * 20.0
        switch activeEffect {
        case .off:
            if extraSpatialWet > 0.5 {
                reverbNode.loadFactoryPreset(.mediumHall)
                reverbNode.wetDryMix = min(45, extraSpatialWet)
            } else {
                reverbNode.wetDryMix = 0
            }
        case .intelligent:
            reverbNode.loadFactoryPreset(.smallRoom)
            reverbNode.wetDryMix = min(55, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .spatial:
            reverbNode.loadFactoryPreset(.largeHall2)
            reverbNode.wetDryMix = min(65, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .superBass:
            reverbNode.loadFactoryPreset(.mediumRoom)
            reverbNode.wetDryMix = min(45, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .pureVocal:
            reverbNode.loadFactoryPreset(.mediumChamber)
            reverbNode.wetDryMix = min(45, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .vinylRetro:
            reverbNode.loadFactoryPreset(.plate)
            reverbNode.wetDryMix = min(50, activeEffect.reverbWetDryMix + extraSpatialWet)
        }
    }

    private func updateGlobalEQGain() {
        let loudness = isLoudnessEnabled ? measuredLoudnessGainDB : 0
        let preamp = activeCustomEQ.isEnabled ? activeCustomEQ.preampDB : 0
        eqNode.globalGain = min(max(loudness + preamp, -15), 15)
    }

    var duration: TimeInterval { fileDuration }
    var durationIsExact: Bool { true }

    var currentTime: TimeInterval {
        get {
            let obs = currentRenderObservation()
            return playbackClock.currentTime(
                sampleTime: obs.sampleTime,
                isNodePlaying: playerNode.isPlaying,
                hostDeltaSeconds: obs.hostDelta,
                playbackRate: timePitchNode.rate
            )
        }
        set {
            let clamped = min(max(0, newValue), max(0, fileDuration - 0.05))
            let wasPlaying = playbackClock.isPlayingDesired
            scheduleFrom(seconds: clamped)
            if wasPlaying {
                ensureEngineRunning()
                playerNode.play()
            }
        }
    }

    private func currentRenderObservation() -> (sampleTime: Int64?, hostDelta: TimeInterval?) {
        guard let nodeTime = playerNode.lastRenderTime,
              nodeTime.isSampleTimeValid,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return (nil, nil)
        }
        var hostDelta: TimeInterval?
        if nodeTime.isHostTimeValid {
            let nowSec = AVAudioTime.seconds(forHostTime: mach_absolute_time())
            let renderSec = AVAudioTime.seconds(forHostTime: nodeTime.hostTime)
            hostDelta = nowSec - renderSec
        }
        return (Int64(playerTime.sampleTime), hostDelta)
    }

    func setLoudnessNormalizationEnabled(_ enabled: Bool) {
        isLoudnessEnabled = enabled
        updateGlobalEQGain()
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
        if let rescheduleTarget = playbackClock.beginPlay(engineIsRunning: engine.isRunning) {
            ensureEngineRunning()
            scheduleFrom(seconds: rescheduleTarget)
        } else {
            ensureEngineRunning()
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    func pause() {
        let obs = currentRenderObservation()
        playbackClock.pause(
            sampleTime: obs.sampleTime,
            isNodePlaying: playerNode.isPlaying,
            hostDeltaSeconds: obs.hostDelta,
            playbackRate: timePitchNode.rate
        )
        playerNode.pause()
    }

    func stop() {
        playbackClock.stop()
        if let configChangeObserver {
            NotificationCenter.default.removeObserver(configChangeObserver)
            self.configChangeObserver = nil
        }
        scheduleGeneration &+= 1
        dspFeeder?.invalidate()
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
        let clamped = min(max(0, seconds), fileDuration)
        playbackClock.recordSchedule(from: clamped)

        let startFrame = min(max(0, AVAudioFramePosition(clamped * sampleRate)), totalFrames)
        guard totalFrames - startFrame > 0 else { return }
        dspFeeder?.resetAndPrime(fromFrame: startFrame, generation: gen)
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
    var sourceSampleRateHz: Double { player.format.sampleRate }
    var sourceBitDepth: Int { Int(player.format.streamDescription.pointee.mBitsPerChannel) }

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

    func applyAudioEffect(_ effect: QipaoAudioEffect) {}
    func applyCustomEQProfile(_ profile: QipaoCustomEQProfile, fallbackEffect: QipaoAudioEffect) {}
    func setVocalAttenuation(_ attenuation: Float) {}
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
    private let cencLoader: QipaoCencVideoStreamLoader?
    private var desiredRate: Float = 1.0
    private var baseVolume: Float = 1.0
    private var currentFadeMultiplier: Float = 1.0
    private var isPlayingDesired = false
    private var pausedPositionSeconds: TimeInterval? = 0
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
        cencLoader: QipaoCencVideoStreamLoader? = nil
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

    /// Streams a remote Qipao MV / Douyin video instantly via HTTP `206` Byte Ranges (and on-the-fly CENC decryption if encrypted).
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
                "User-Agent": QipaoConstants.userAgent,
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

        // 2. CENC-encrypted MP4 (or custom header mirror): `QipaoCencVideoStreamLoader` 1 MiB sliding range decryptor
        let loader = QipaoCencVideoStreamLoader(candidateURLs: candidateURLs, keyBytes: cencKeyBytes)
        let customURL = QipaoCencVideoStreamLoader.makeStreamingAssetURL(trackID: trackID.isEmpty ? firstURL.lastPathComponent : trackID)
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

    func applyAudioEffect(_ effect: QipaoAudioEffect) {}
    func applyCustomEQProfile(_ profile: QipaoCustomEQProfile, fallbackEffect: QipaoAudioEffect) {}
    func setVocalAttenuation(_ attenuation: Float) {}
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
            if !isPlayingDesired, let paused = pausedPositionSeconds {
                return max(0, paused)
            }
            let t = avPlayer.currentTime()
            return t.isNumeric ? max(0, CMTimeGetSeconds(t)) : (pausedPositionSeconds ?? 0)
        }
        set {
            let clamped = max(0, newValue)
            if !isPlayingDesired {
                pausedPositionSeconds = clamped
            }
            let target = CMTime(seconds: clamped, preferredTimescale: 600)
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

    func play() {
        isPlayingDesired = true
        pausedPositionSeconds = nil
        avPlayer.playImmediately(atRate: desiredRate)
    }

    func pause() {
        if isPlayingDesired {
            let t = avPlayer.currentTime()
            if t.isNumeric {
                pausedPositionSeconds = max(0, CMTimeGetSeconds(t))
            }
            isPlayingDesired = false
        }
        avPlayer.pause()
    }

    func stop() {
        isPlayingDesired = false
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

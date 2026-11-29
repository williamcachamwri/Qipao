import Accelerate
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
struct OpenedAudioFileBox: @unchecked Sendable {
    let file: AVAudioFile?
    let sampleRateHz: Double
    let bitDepth: Int
}

@MainActor
enum LocalMediaEngineLoader {
    /// Opens `AVAudioFile` once off the main thread and extracts native container format specs (`< 0.5ms`)
    /// so `OutputDeviceMonitor` can lock the hardware DAC sample rate and hand the open `AVAudioFile` directly to `TunedAudioSongEngine` without double container parsing.
    static func openAndProbeAudioFile(path: String) async -> OpenedAudioFileBox {
        let url = URL(fileURLWithPath: path)
        return await Task.detached(priority: .userInitiated) {
            guard let file = try? AVAudioFile(forReading: url) else {
                return OpenedAudioFileBox(file: nil, sampleRateHz: 0, bitDepth: 0)
            }
            let specs = Self.extractFormatSpecs(from: file)
            return OpenedAudioFileBox(file: file, sampleRateHz: specs.sampleRateHz, bitDepth: specs.bitDepth)
        }.value
    }

    static func probeAudioFormat(path: String) async -> (sampleRateHz: Double, bitDepth: Int) {
        let box = await openAndProbeAudioFile(path: path)
        return (box.sampleRateHz, box.bitDepth)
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
        enableStereoSpatialization: Bool = false,
        preopenedFile: AVAudioFile? = nil,
        initialEffect: QipaoAudioEffect,
        initialPosition: TimeInterval = 0
    ) async -> (any SongEngine)? {
        if preferAVPlayer || path.lowercased().hasSuffix(".mp4") {
            if let avEngine = await AVPlayerSongEngine.load(
                path: path,
                enableStereoSpatialization: enableStereoSpatialization
            ) {
                return avEngine
            }
        }
        if let tuned = await TunedAudioSongEngine.load(
            path: path,
            preopenedFile: preopenedFile,
            initialEffect: initialEffect,
            initialPosition: initialPosition
        ) {
            return tuned
        }
        if let audioEngine = await FileSongEngine.load(path: path) {
            return audioEngine
        }
        return await AVPlayerSongEngine.load(
            path: path,
            enableStereoSpatialization: enableStereoSpatialization
        )
    }
}

/// Thread-safe streaming PCM chunk feeder that reads `AVAudioFile` off the main thread
/// and runs `QipaoVocalKaraokeDSP` (real-time vocal removal + stereo width).
/// Scales passive chunk sizes proportionally with sample rate (`32,768` at 44.1/48kHz, `65,536` at 88.2/96kHz,
/// `131,072` at 176.4/192kHz) on `.userInitiated` QoS so 24-bit Hi-Res FLAC decode bursts never preempt UI frames.
private final class TunedAudioDSPFeeder: @unchecked Sendable {
    private static let buffersInFlight = 3

    private let queue = DispatchQueue(label: "local.qipao.audioDSPFeeder", qos: .userInitiated)
    private let paramLock = NSLock()
    private let audioFile: AVAudioFile
    private let format: AVAudioFormat
    private let totalFrames: AVAudioFramePosition
    private let dspActiveChunkFrames: AVAudioFrameCount
    private let passiveChunkFrames: AVAudioFrameCount
    private weak var playerNode: AVAudioPlayerNode?

    private var vocalDSP: QipaoVocalKaraokeDSP
    private var generation: UInt64 = 0
    private var cursorFrame: AVAudioFramePosition = 0
    private var _vocalAttenuation: Float = 0
    private var _spatialWidth: Float = 0

    var onReachedEnd: (@Sendable (UInt64) -> Void)?

    init(audioFile: AVAudioFile, playerNode: AVAudioPlayerNode) {
        let fmt = audioFile.processingFormat
        self.audioFile = audioFile
        self.format = fmt
        self.totalFrames = audioFile.length
        self.playerNode = playerNode
        self.vocalDSP = QipaoVocalKaraokeDSP(sampleRate: fmt.sampleRate)
        if fmt.sampleRate > 120_000 {
            self.dspActiveChunkFrames = 16_384
            self.passiveChunkFrames = 131_072
        } else if fmt.sampleRate > 64_000 {
            self.dspActiveChunkFrames = 16_384
            self.passiveChunkFrames = 65_536
        } else {
            self.dspActiveChunkFrames = 8_192
            self.passiveChunkFrames = 32_768
        }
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

        let (vocalAtten, spatialW) = currentParameters()
        let dspActive = (vocalAtten > 0.002 || spatialW > 0.002)
        let preferredFrames = dspActive ? dspActiveChunkFrames : passiveChunkFrames
        let toRead = AVAudioFrameCount(min(AVAudioFramePosition(preferredFrames), remaining))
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

        if dspActive,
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
    private var scalarGainMultiplier: Float = 1.0
    private let measuredLoudnessGainDB: Float
    private var isLoudnessEnabled = false
    private var activeCustomEQ: QipaoCustomEQProfile = .flat
    private var activeEffect: QipaoAudioEffect = .off
    private var currentVocalAttenuation: Float = 0
    private var loadedReverbPreset: AVAudioUnitReverbPreset?

    var onEnd: (@MainActor () -> Void)?
    var videoPlayer: AVPlayer? { nil }
    var videoAspectRatio: CGFloat? { nil }
    var sourceSampleRateHz: Double { sampleRate }
    var sourceBitDepth: Int { detectedBitDepth }

    private init?(
        audioFile: AVAudioFile,
        initialEffect: QipaoAudioEffect,
        measuredLoudnessGainDB: Float,
        initialPosition: TimeInterval
    ) {
        let format = audioFile.processingFormat
        // Multi-channel (>2ch) Spatial / Dolby Atmos / E-AC-3 streams belong on `AVPlayerSongEngine`
        // so CoreAudio's native hardware spatializer handles them without stereo `AVAudioUnitReverb` thrashing.
        guard format.channelCount > 0, format.channelCount <= 2 else { return nil }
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
        // Bypass spectral FFT time-pitch vocoder when rate == 1.0 (0% CPU & bit-transparent transients)
        timePitchNode.bypass = true
        reverbNode.wetDryMix = 0
        reverbNode.bypass = true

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
            let startSec = (initialPosition > 0 && initialPosition < computedDuration) ? initialPosition : 0
            scheduleFrom(seconds: startSec)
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

    static func load(
        path: String,
        preopenedFile: AVAudioFile? = nil,
        initialEffect: QipaoAudioEffect,
        initialPosition: TimeInterval = 0
    ) async -> TunedAudioSongEngine? {
        let url = URL(fileURLWithPath: path)
        let handoffIn = AudioFileHandoff(file: preopenedFile, loudnessGainDB: 0)
        let box = await Task.detached(priority: .userInitiated) {
            guard let file = handoffIn.file ?? (try? AVAudioFile(forReading: url)) else {
                return AudioFileHandoff(file: nil, loudnessGainDB: 0)
            }
            let ch = file.processingFormat.channelCount
            if ch == 0 || ch > 2 {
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
            measuredLoudnessGainDB: box.loudnessGainDB,
            initialPosition: initialPosition
        )
    }

    nonisolated private static func estimateLoudnessGainDB(for file: AVAudioFile) -> Float {
        let total = file.length
        let format = file.processingFormat
        guard total > 4_096, format.channelCount > 0, format.channelCount <= 2 else { return 0 }
        let sampleFrames: AVAudioFrameCount = 8_192
        // Probe ~1.2s into the track so compressed 24-bit/192kHz FLAC files start instantaneously without linear pre-decode
        let maxOffset = AVAudioFramePosition(min(Double(total) * 0.08, format.sampleRate * 1.2))
        let probeStart = min(max(0, maxOffset), max(0, total - AVAudioFramePosition(sampleFrames)))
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
        var sumMeanSquares: Float = 0
        for ch in 0..<channels {
            var ms: Float = 0
            vDSP_measqv(channelData[ch], 1, &ms, vDSP_Length(framesRead))
            sumMeanSquares += ms
        }
        let meanSquare = Double(sumMeanSquares) / Double(channels)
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
            band.bypass = true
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

    private func applyReverbPresetIfNeeded(_ preset: AVAudioUnitReverbPreset) {
        guard loadedReverbPreset != preset else { return }
        reverbNode.loadFactoryPreset(preset)
        loadedReverbPreset = preset
    }

    private func refreshEQAndReverb() {
        let tenBands = activeCustomEQ.resolvedTenBandGains(fallbackEffect: activeEffect)
        var anyBandActive = false
        for idx in 0..<min(tenBands.count, eqNode.bands.count) {
            let gain = tenBands[idx]
            let isActive = abs(gain) > 0.04
            eqNode.bands[idx].gain = gain
            eqNode.bands[idx].bypass = !isActive
            if isActive {
                anyBandActive = true
            }
        }
        updateGlobalEQGain(anyBandActive: anyBandActive)

        let extraSpatialWet = activeCustomEQ.spatialWidth * 20.0
        let targetWet: Float
        let targetPreset: AVAudioUnitReverbPreset?
        switch activeEffect {
        case .off:
            if extraSpatialWet > 0.5 {
                targetPreset = .mediumHall
                targetWet = min(45, extraSpatialWet)
            } else {
                targetPreset = nil
                targetWet = 0
            }
        case .intelligent:
            targetPreset = .smallRoom
            targetWet = min(55, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .spatial:
            targetPreset = .largeHall2
            targetWet = min(65, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .superBass:
            targetPreset = .mediumRoom
            targetWet = min(45, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .pureVocal:
            targetPreset = .mediumChamber
            targetWet = min(45, activeEffect.reverbWetDryMix + extraSpatialWet)
        case .vinylRetro:
            targetPreset = .plate
            targetWet = min(50, activeEffect.reverbWetDryMix + extraSpatialWet)
        }

        if let targetPreset, targetWet > 0.1 {
            applyReverbPresetIfNeeded(targetPreset)
            reverbNode.wetDryMix = targetWet
            reverbNode.bypass = false
        } else {
            reverbNode.wetDryMix = 0
            reverbNode.bypass = true
        }
    }

    private func updateGlobalEQGain(anyBandActive: Bool? = nil) {
        let loudness = isLoudnessEnabled ? measuredLoudnessGainDB : 0
        let preamp = activeCustomEQ.isEnabled ? activeCustomEQ.preampDB : 0
        let totalGain = min(max(loudness + preamp, -15), 15)
        let bandsActive = anyBandActive ?? eqNode.bands.contains(where: { !$0.bypass && abs($0.gain) > 0.04 })

        // When all 10 EQ bands are flat and `totalGain <= 0.04 dB`, apply exact IEEE-754 linear gain (`10^(dB/20)`)
        // on `mainMixerNode.outputVolume` so `eqNode.bypass = true` (0% biquad DSP CPU, 100% bit-exact scaling)!
        if !bandsActive && totalGain <= 0.04 {
            eqNode.globalGain = 0
            eqNode.bypass = true
            scalarGainMultiplier = abs(totalGain) < 0.01 ? 1.0 : powf(10.0, totalGain / 20.0)
        } else {
            scalarGainMultiplier = 1.0
            eqNode.globalGain = totalGain
            eqNode.bypass = false
        }
        applyMixerVolume()
    }

    private func applyMixerVolume() {
        engine.mainMixerNode.outputVolume = min(max(baseVolume * currentFadeMultiplier * scalarGainMultiplier, 0), 1)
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
            applyMixerVolume()
        }
    }

    var fadeMultiplier: Float {
        get { currentFadeMultiplier }
        set {
            currentFadeMultiplier = min(max(newValue, 0), 1)
            applyMixerVolume()
        }
    }

    var playbackRate: Float {
        get { timePitchNode.rate }
        set {
            let clamped = min(max(newValue, 0.5), 2.5)
            timePitchNode.rate = clamped
            timePitchNode.pitch = 0
            timePitchNode.bypass = abs(clamped - 1.0) < 0.001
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
    private var cachedVideoAspect: CGFloat?
    private var cachedDurationSeconds: TimeInterval
    private var observedTimeSeconds: TimeInterval = 0
    private var observedTimeHostDate: Date = .now
    private let cencLoader: QipaoCencVideoStreamLoader?
    private var desiredRate: Float = 1.0
    private var baseVolume: Float = 1.0
    private var currentFadeMultiplier: Float = 1.0
    private var isPlayingDesired = false
    private var pausedPositionSeconds: TimeInterval? = 0
    private var isSeekInFlight = false
    private var pendingSeekSeconds: TimeInterval?
    private var endObserver: NSObjectProtocol?
    private var periodicTimeObserver: Any?
    var onEnd: (@MainActor () -> Void)?

    var videoPlayer: AVPlayer? {
        hasVisualTrack ? avPlayer : nil
    }

    var videoAspectRatio: CGFloat? {
        hasVisualTrack ? cachedVideoAspect : nil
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
        self.cachedVideoAspect = detectedVideoAspect
        self.cachedDurationSeconds = resolvedDuration
        self.cencLoader = cencLoader

        // Push-based CoreMedia periodic time observer (`0.20s`) so `Player.tick()` never synchronously blocks
        // `@MainActor` on `avPlayer.currentTime()`, `currentItem.duration`, or `presentationSize` mutexes!
        self.periodicTimeObserver = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.20, preferredTimescale: 600),
            queue: .main
        ) { [weak self] cmTime in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.isSeekInFlight, self.pendingSeekSeconds == nil, cmTime.isNumeric {
                    self.observedTimeSeconds = max(0, CMTimeGetSeconds(cmTime))
                    self.observedTimeHostDate = .now
                }
                if self.cachedDurationSeconds <= 0.1,
                   let itemDur = self.avPlayer.currentItem?.duration,
                   itemDur.isNumeric {
                    let s = CMTimeGetSeconds(itemDur)
                    if s > 0 { self.cachedDurationSeconds = s }
                }
                if self.hasVisualTrack, self.cachedVideoAspect == nil,
                   let ps = self.avPlayer.currentItem?.presentationSize,
                   ps.width > 1, ps.height > 1 {
                    self.cachedVideoAspect = min(max(ps.width / ps.height, 0.45), 2.6)
                }
            }
        }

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
        enableStereoSpatialization: Bool = false,
        fallbackAspect: CGFloat?,
        fallbackDuration: TimeInterval
    ) async -> AVPlayerSongEngine? {
        guard let firstURL = candidateURLs.first else { return nil }
        let spatialFormats: AVAudioSpatializationFormats = enableStereoSpatialization
            ? .monoStereoAndMultichannel
            : .multichannel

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
                    item.allowedAudioSpatializationFormats = spatialFormats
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
            item.allowedAudioSpatializationFormats = spatialFormats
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

    static func load(
        path: String,
        enableStereoSpatialization: Bool = true
    ) async -> AVPlayerSongEngine? {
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
            item.preferredForwardBufferDuration = 6.0
            item.allowedAudioSpatializationFormats = enableStereoSpatialization
                ? .monoStereoAndMultichannel
                : .multichannel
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

    var duration: TimeInterval { cachedDurationSeconds }

    var durationIsExact: Bool { true }

    var currentTime: TimeInterval {
        get {
            if let pending = pendingSeekSeconds {
                return max(0, pending)
            }
            if !isPlayingDesired, let paused = pausedPositionSeconds {
                return max(0, paused)
            }
            if avPlayer.timeControlStatus == .playing, !isSeekInFlight {
                let delta = max(0, Date.now.timeIntervalSince(observedTimeHostDate)) * Double(desiredRate)
                let extrapolated = observedTimeSeconds + min(delta, 0.35)
                return cachedDurationSeconds > 0 ? min(extrapolated, cachedDurationSeconds) : extrapolated
            }
            return max(0, observedTimeSeconds)
        }
        set {
            let clamped = max(0, newValue)
            observedTimeSeconds = clamped
            observedTimeHostDate = .now
            if !isPlayingDesired {
                pausedPositionSeconds = clamped
            }
            enqueueCoalescedSeek(to: clamped)
        }
    }

    private func enqueueCoalescedSeek(to seconds: TimeInterval) {
        pendingSeekSeconds = seconds
        guard !isSeekInFlight else { return }
        dispatchNextSeekIfNeeded()
    }

    private func dispatchNextSeekIfNeeded() {
        guard let targetSec = pendingSeekSeconds else {
            isSeekInFlight = false
            return
        }
        pendingSeekSeconds = nil
        isSeekInFlight = true
        let target = CMTime(seconds: targetSec, preferredTimescale: 600)
        let tolerance = hasVisualTrack ? CMTime(seconds: 0.06, preferredTimescale: 600) : .zero
        avPlayer.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observedTimeSeconds = targetSec
                self.observedTimeHostDate = .now
                if self.pendingSeekSeconds != nil {
                    self.dispatchNextSeekIfNeeded()
                } else {
                    self.isSeekInFlight = false
                    if finished, self.isPlayingDesired, self.avPlayer.timeControlStatus != .playing {
                        self.avPlayer.playImmediately(atRate: self.desiredRate)
                    }
                }
            }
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
            // Only engage AudioToolbox time-pitch converter when rate != 1.0!
            if abs(desiredRate - 1.0) > 0.005 {
                avPlayer.currentItem?.audioTimePitchAlgorithm = .timeDomain
            }
            if avPlayer.timeControlStatus == .playing {
                avPlayer.rate = desiredRate
            }
        }
    }

    func play() {
        isPlayingDesired = true
        pausedPositionSeconds = nil
        observedTimeHostDate = .now
        avPlayer.playImmediately(atRate: desiredRate)
    }

    func pause() {
        if isPlayingDesired {
            pausedPositionSeconds = currentTime
            observedTimeSeconds = pausedPositionSeconds ?? observedTimeSeconds
            isPlayingDesired = false
        }
        avPlayer.pause()
    }

    func stop() {
        isPlayingDesired = false
        pendingSeekSeconds = nil
        isSeekInFlight = false
        avPlayer.pause()
        if let periodicTimeObserver {
            avPlayer.removeTimeObserver(periodicTimeObserver)
            self.periodicTimeObserver = nil
        }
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

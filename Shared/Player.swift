import AppKit
import AVFoundation
import Combine
import CoreAudio
import QipaoLyrics
import MediaPlayer
import Observation
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Isolated `@Observable` progress clock so 5Hz `elapsed` updates ONLY refresh leaf seek-bar views
/// without firing `Player.objectWillChange` across 200+ track rows, sidebars, and titlebar controllers.
@MainActor
@Observable
final class PlayerProgressClock {
    var elapsed: TimeInterval = 0
    var elapsedSecond: Int = 0

    func update(_ newElapsed: TimeInterval) {
        if abs(elapsed - newElapsed) > 0.025 {
            elapsed = newElapsed
        }
        let whole = max(0, Int(newElapsed))
        if elapsedSecond != whole {
            elapsedSecond = whole
        }
    }
}

struct PlaybackProblem: Equatable, Sendable {
    let message: String
    let symbol: String
}

enum QipaoPlaybackSpeed: Float, CaseIterable, Identifiable, Sendable {
    case x0_75 = 0.75
    case x1_0 = 1.0
    case x1_25 = 1.25
    case x1_5 = 1.5
    case x2_0 = 2.0

    var id: Float { rawValue }

    var label: String {
        switch self {
        case .x0_75: "0.75x"
        case .x1_0: "1.0x"
        case .x1_25: "1.25x"
        case .x1_5: "1.5x"
        case .x2_0: "2.0x"
        }
    }

    var menuTitle: String {
        switch self {
        case .x0_75: tr("0.75x（慢速细品）")
        case .x1_0: tr("1.0x（原速）")
        case .x1_25: tr("1.25x（轻快）")
        case .x1_5: tr("1.5x（加速）")
        case .x2_0: tr("2.0x（倍速）")
        }
    }
}

enum QipaoSleepTimerOption: String, CaseIterable, Identifiable, Sendable {
    case off
    case afterCurrentTrack
    case minutes15
    case minutes30
    case minutes45
    case minutes60
    case minutes90

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .off: tr("关闭定时")
        case .afterCurrentTrack: tr("播完当前歌曲后暂停")
        case .minutes15: tr("15 分钟后")
        case .minutes30: tr("30 分钟后")
        case .minutes45: tr("45 分钟后")
        case .minutes60: tr("60 分钟后")
        case .minutes90: tr("90 分钟后")
        }
    }

    var durationSeconds: Int? {
        switch self {
        case .off, .afterCurrentTrack: nil
        case .minutes15: 15 * 60
        case .minutes30: 30 * 60
        case .minutes45: 45 * 60
        case .minutes60: 60 * 60
        case .minutes90: 90 * 60
        }
    }
}

/// Native macOS audio player driving Qipao CENC-decrypted AAC / Lossless FLAC streams via `AVAudioPlayer`,
/// publishing macOS Now Playing Center metadata, media keys, CoreAudio output device monitoring, and queue persistence.
@MainActor
final class Player: ObservableObject {
    enum RepeatMode: String, Equatable, Sendable, Codable {
        case off, all, one
    }

    @Published private(set) var current: (any Playable)?
    @Published private(set) var isPlaying = false
    let clock = PlayerProgressClock()
    let elapsedSubject = PassthroughSubject<TimeInterval, Never>()
    /// Set by `DesktopRootView` via `NSWindow.didChangeOcclusionStateNotification` so background/minimized windows
    /// do not trigger unnecessary 5Hz `@Observable` SwiftUI progress updates when no external bar needs them.
    var suppressesMainWindowProgressUpdates = false
    /// Set by `DesktopDockMiniPlayerController` when Standard/Wide Dock pill is visible and needs progress/clock updates.
    var hasExternalProgressObserver = false
    private(set) var elapsed: TimeInterval = 0 {
        didSet {
            if !suppressesMainWindowProgressUpdates || hasExternalProgressObserver {
                clock.update(elapsed)
            } else {
                let whole = max(0, Int(elapsed))
                if clock.elapsedSecond != whole {
                    clock.elapsedSecond = whole
                }
            }
            elapsedSubject.send(elapsed)
        }
    }
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isFetchingFile = false
    @Published private(set) var isBuffering = false
    @Published private(set) var queue: [any Playable] = []
    @Published private(set) var index = 0
    @Published private(set) var isShuffled = false
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var playbackProblem: PlaybackProblem?

    /// Active & user-preferred Qipao audio quality tier (`medium`, `higher`, `highest`, `lossless`, `hi_res`, `spatial`).
    @Published var preferredQuality: QipaoAudioQuality {
        didSet {
            UserDefaults.standard.set(preferredQuality.rawValue, forKey: Self.qualityDefaultsKey)
            if current != nil {
                reloadCurrentForQualityChange()
            }
        }
    }
    @Published private(set) var activeQuality: QipaoAudioQuality?
    @Published private(set) var activeBitrateKbps: Int = 0
    @Published private(set) var activeCodecName: String = ""
    @Published private(set) var activeStreamBytes: Int64 = 0
    @Published private(set) var activeSourceSampleRateHz: Double = 0
    @Published private(set) var activeSourceBitDepth: Int = 0
    @Published private(set) var activeHardwareSampleRateHz: Double = OutputDeviceMonitor.currentNominalSampleRate() ?? 0
    @Published private(set) var isCurrentOutputBluetooth: Bool = OutputDeviceMonitor.isBluetoothOutputDevice()
    @Published private(set) var availableQualities: [QipaoAudioQuality] = QipaoAudioQuality.allCases
    @Published private(set) var activeVideoPlayer: AVPlayer?
    @Published private(set) var activeVideoAspectRatio: CGFloat?
    @Published var prefersVideoDisplay = true
    /// Persistent `闭屏纯听` ("Audio-Only") toggle for `听抖音` so advancing across videos preserves audio-only mode.
    @Published var isPureAudioVideoMode = false {
        didSet {
            prefersVideoDisplay = !isPureAudioVideoMode
        }
    }

    /// Pitch-preserving playback rate (`0.75x` – `2.0x` via `AVAudioUnitTimePitch`).
    @Published var playbackRate: Float = 1.0 {
        didSet {
            let clamped = min(max(playbackRate, 0.5), 2.5)
            if abs(playbackRate - clamped) > 0.001 {
                playbackRate = clamped
                return
            }
            if let engine {
                if isPlaying {
                    elapsed = engine.currentTime
                }
                lastSampledElapsed = elapsed
                lastSampledDate = .now
                engine.playbackRate = clamped
            }
            publishNowPlaying(elapsed: elapsed)
        }
    }

    var playbackSpeedLabel: String {
        QipaoPlaybackSpeed(rawValue: playbackRate)?.label ?? String(format: "%.2gx", playbackRate)
    }

    @Published private(set) var activeOutputDeviceID: AudioDeviceID? = OutputDeviceMonitor.current()

    func selectAudioOutputDevice(_ deviceID: AudioDeviceID) {
        if OutputDeviceMonitor.selectDefaultOutputDevice(deviceID) {
            heldOutputDevice = deviceID
            activeOutputDeviceID = deviceID
            handleSystemOutputDeviceChanged(
                deviceKey: OutputDeviceMonitor.currentDeviceStorageKey(),
                deviceName: OutputDeviceMonitor.currentDeviceName()
            )
        }
    }

    func refreshAudioOutputDeviceState() {
        let curID = OutputDeviceMonitor.current()
        if activeOutputDeviceID != curID { activeOutputDeviceID = curID }
        let curName = OutputDeviceMonitor.currentDeviceName()
        if activeOutputDeviceName != curName { activeOutputDeviceName = curName }
        let curHz = OutputDeviceMonitor.currentNominalSampleRate() ?? 0
        if abs(activeHardwareSampleRateHz - curHz) > 0.5 { activeHardwareSampleRateHz = curHz }
        let curBT = OutputDeviceMonitor.isBluetoothOutputDevice()
        if isCurrentOutputBluetooth != curBT { isCurrentOutputBluetooth = curBT }
    }

    private func persistCustomEQForCurrentDevice() {
        guard !isSwitchingDeviceEQ else { return }
        if let globalData = try? JSONEncoder().encode(customEQProfile) {
            UserDefaults.standard.set(globalData, forKey: Self.globalEQDefaultsKey)
        }
        guard rememberEQPerDevice else { return }
        let devKey = OutputDeviceMonitor.currentDeviceStorageKey()
        perDeviceEQProfiles[devKey] = customEQProfile
        if let dictData = try? JSONEncoder().encode(perDeviceEQProfiles) {
            UserDefaults.standard.set(dictData, forKey: Self.perDeviceEQDefaultsKey)
        }
    }

    private func handleSystemOutputDeviceChanged(deviceKey: String, deviceName: String) {
        activeOutputDeviceID = OutputDeviceMonitor.current()
        activeOutputDeviceName = deviceName
        activeHardwareSampleRateHz = OutputDeviceMonitor.currentNominalSampleRate() ?? 0
        isCurrentOutputBluetooth = OutputDeviceMonitor.isBluetoothOutputDevice()
        if isBitPerfectSampleRateEnabled, activeSourceSampleRateHz >= 8_000 {
            let targetSourceHz = activeSourceSampleRateHz
            Task { [weak self] in
                let outcome = await OutputDeviceMonitor.applyBitPerfectSampleRate(sourceHz: targetSourceHz)
                if outcome.deviceHz > 0 {
                    self?.activeHardwareSampleRateHz = outcome.deviceHz
                }
            }
        }
        guard rememberEQPerDevice else { return }
        isSwitchingDeviceEQ = true
        defer { isSwitchingDeviceEQ = false }
        if let savedForDevice = perDeviceEQProfiles[deviceKey] {
            customEQProfile = savedForDevice
        }
    }

    /// Real-time `AVAudioEngine` DSP preset (`汽水音效`).
    @Published var audioEffect: QipaoAudioEffect {
        didSet {
            UserDefaults.standard.set(audioEffect.rawValue, forKey: Self.audioEffectDefaultsKey)
            engine?.applyCustomEQProfile(customEQProfile, fallbackEffect: audioEffect)
        }
    }

    /// Real-time Karaoke Vocal Attenuation (`0.0` = 100% Original Vocal, `1.0` = Maximum Accompaniment / Vocal Cut).
    @Published var vocalAttenuation: Float = 0 {
        didSet {
            let clamped = min(max(vocalAttenuation, 0), 1)
            if abs(vocalAttenuation - clamped) > 0.001 {
                vocalAttenuation = clamped
                return
            }
            engine?.setVocalAttenuation(clamped)
        }
    }

    var isVocalSingActive: Bool {
        vocalAttenuation > 0.05
    }

    func toggleVocalSingMode() {
        vocalAttenuation = isVocalSingActive ? 0.0 : 0.88
    }

    /// 10-band custom parametric EQ profile (`31Hz .. 16kHz` + Preamp + Bass Boost + Spatial Width).
    @Published var customEQProfile: QipaoCustomEQProfile {
        didSet {
            engine?.applyCustomEQProfile(customEQProfile, fallbackEffect: audioEffect)
            persistCustomEQForCurrentDevice()
        }
    }

    /// Automatically remembers and switches 10-band EQ curves for each CoreAudio output device (`AirPods`, `Speakers`, `DAC`).
    @Published var rememberEQPerDevice: Bool {
        didSet {
            UserDefaults.standard.set(rememberEQPerDevice, forKey: Self.rememberEQPerDeviceKey)
            if rememberEQPerDevice {
                persistCustomEQForCurrentDevice()
            }
        }
    }

    @Published private(set) var activeOutputDeviceName: String = OutputDeviceMonitor.currentDeviceName()

    /// Chorus / highlight segment `(start, duration)` in seconds for the active song.
    @Published private(set) var activeChorus: (start: TimeInterval, duration: TimeInterval)?
    /// Returns the server chorus segment if available, or a synthesized climax window (`28% .. +30s`) for tracks >= 36s so Chorus Mode & Jump to Chorus always work.
    var effectiveChorus: (start: TimeInterval, duration: TimeInterval)? {
        if let chorus = activeChorus, chorus.duration >= 4 {
            return chorus
        }
        let d = duration > 0 ? duration : Double(current?.duration ?? 0)
        guard d >= 36 else { return nil }
        let start = (d * 0.28).rounded()
        let len = min(30.0, max(12.0, d - start - 1.5))
        return (start: start, duration: len)
    }
    /// When `true` (`副歌巡航`), newly started tracks jump directly into their chorus and advance when the chorus ends.
    @Published var isChorusPreviewMode = false {
        didSet {
            if isChorusPreviewMode {
                auditionTrackID = nil
                auditionWindow = nil
                auditionRemainingSeconds = 0
                if let chorus = effectiveChorus {
                    if elapsed < chorus.start || elapsed >= chorus.start + chorus.duration - 0.8 {
                        seek(to: chorus.start)
                    }
                    if !isPlaying, current != nil {
                        resume()
                    }
                }
            }
        }
    }

    /// 30-second chorus hook quick audition (`30s 副歌试听`) state for track list rows.
    @Published private(set) var auditionTrackID: String?
    @Published private(set) var auditionWindow: (start: TimeInterval, duration: TimeInterval)?
    @Published private(set) var auditionRemainingSeconds: Int = 0

    /// Endless taste-based autoplay (`无限漫游`) when reaching the end of a queue.
    @Published var isAutoplayEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAutoplayEnabled, forKey: Self.autoplayDefaultsKey)
            if isAutoplayEnabled {
                requestAutoplayExtensionIfNeeded()
            }
        }
    }

    /// Physical 33⅓ RPM Vinyl Turntable & Tonearm artwork mode (`黑胶唱机模式`).
    @Published var isVinylTurntableMode: Bool {
        didSet {
            UserDefaults.standard.set(isVinylTurntableMode, forKey: Self.vinylTurntableDefaultsKey)
        }
    }

    /// Subtle floating hot-comment atmosphere overlay (`气氛弹幕`) on Now Playing.
    @Published var isDanmakuEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isDanmakuEnabled, forKey: Self.danmakuDefaultsKey)
        }
    }

    /// Equal-power dual-engine crossfade duration in seconds (`0` = off, `2..12`s).
    @Published var crossfadeSeconds: Double {
        didSet {
            let clamped = min(max(crossfadeSeconds, 0), 12)
            if abs(crossfadeSeconds - clamped) > 0.001 {
                crossfadeSeconds = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.crossfadeDefaultsKey)
            if clamped < 0.5 {
                cancelActiveCrossfade()
            }
        }
    }

    /// Real-time RMS loudness normalization (`音量均衡` / `AVAudioEffectGraphLoudness`).
    @Published var isLoudnessNormalizationEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isLoudnessNormalizationEnabled, forKey: Self.loudnessNormDefaultsKey)
            engine?.setLoudnessNormalizationEnabled(isLoudnessNormalizationEnabled)
        }
    }

    /// Native CoreAudio Bit-Perfect hardware sample-rate switching (`原生采样率直通`).
    /// Automatically locks wired / USB DAC nominal sample rate (`44.1`–`384 kHz`) to the active track's native sample rate.
    @Published var isBitPerfectSampleRateEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isBitPerfectSampleRateEnabled, forKey: Self.bitPerfectSampleRateDefaultsKey)
            if isBitPerfectSampleRateEnabled {
                if activeSourceSampleRateHz >= 8_000 {
                    let targetHz = activeSourceSampleRateHz
                    Task { [weak self] in
                        let outcome = await OutputDeviceMonitor.applyBitPerfectSampleRate(sourceHz: targetHz)
                        if outcome.deviceHz > 0 {
                            self?.activeHardwareSampleRateHz = outcome.deviceHz
                        }
                    }
                }
            } else {
                OutputDeviceMonitor.restoreBaselineSampleRates()
                activeHardwareSampleRateHz = OutputDeviceMonitor.currentNominalSampleRate() ?? 0
            }
        }
    }

    /// Sleep Timer (`睡眠定时`) state & live countdown.
    @Published private(set) var sleepTimerOption: QipaoSleepTimerOption = .off
    @Published private(set) var sleepTimerRemainingSeconds: Int?

    var sleepTimerStatusLabel: String? {
        switch sleepTimerOption {
        case .off:
            return nil
        case .afterCurrentTrack:
            return tr("本首后停")
        default:
            guard let secs = sleepTimerRemainingSeconds, secs > 0 else { return nil }
            return String(format: "%d:%02d", secs / 60, secs % 60)
        }
    }

    /// Hook invoked when `isAutoplayEnabled` needs personalized continuation tracks.
    var onRequestAutoplayTracks: (@MainActor (_ seed: any Playable) async -> [any Playable])?
    /// Hook invoked whenever a track starts so the recommendation controller can record `played_media`.
    var onTrackStarted: ((_ track: any Playable) -> Void)?

    @Published var volume: Float = 1 {
        didSet {
            engine?.volume = volume
            publishNowPlaying(elapsed: elapsed)
            persist()
        }
    }

    private static let qualityDefaultsKey = "qipao.preferredQuality"
    private static let audioEffectDefaultsKey = "qipao.audioEffect"
    private static let autoplayDefaultsKey = "qipao.autoplay.enabled"
    private static let vinylTurntableDefaultsKey = "qipao.vinylTurntable.enabled"
    private static let danmakuDefaultsKey = "qipao.danmaku.enabled"
    private static let crossfadeDefaultsKey = "qipao.crossfade.seconds"
    private static let loudnessNormDefaultsKey = "qipao.loudnessNorm.enabled"
    private static let bitPerfectSampleRateDefaultsKey = "qipao.audio.bitPerfectSampleRate"
    private static let globalEQDefaultsKey = "qipao.eq.globalProfile"
    private static let perDeviceEQDefaultsKey = "qipao.eq.perDeviceProfiles"
    private static let rememberEQPerDeviceKey = "qipao.eq.rememberPerDevice"

    private var perDeviceEQProfiles: [String: QipaoCustomEQProfile] = [:]
    private var isSwitchingDeviceEQ = false

    private var source: [any Playable] = []
    private let commands = MPRemoteCommandCenter.shared()
    private var engine: (any SongEngine)?
    private var fadingOutEngine: (any SongEngine)?
    private var crossfadeTimer: Timer?
    private var isCrossfadingIn = false
    private var crossfadeTriggeredTrackID: String?
    private var ticker: Timer?
    private var sleepTimerTicker: Timer?
    private var sleepTimerDeadline: Date?
    private var autoplayTask: Task<Void, Never>?
    private var isFetchingAutoplay = false
    private var loading: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var prefetchingID: String?
    private var heldOutputDevice: AudioDeviceID?
    private var lastPersistedSecond = -1
    private var lastSampledElapsed: TimeInterval = 0
    private var lastSampledDate: Date = .now
    private var pendingSeekDuringLoad: TimeInterval?
    private var hasRestoredPlayback = false
    private var cachedNowPlayingArtwork: (trackID: String, pixelWidth: Int, artwork: MPMediaItemArtwork)?
    private var sessionObservers: [Task<Void, Never>] = []
    private let network = Network.shared
    private let library: Library

    var hasNext: Bool {
        !queue.isEmpty && (index + 1 < queue.count || repeatMode != .off || isAutoplayEnabled)
    }
    var hasPrevious: Bool { !queue.isEmpty && (index > 0 || repeatMode != .off) }

    var upcomingIndices: [Int] {
        guard !queue.isEmpty else { return [] }
        return Array(queue.indices.dropFirst(min(index + 1, queue.count)))
    }

    var upcomingContainsVideoMedia: Bool {
        upcomingIndices.contains { queue[$0].isVideoMedia }
    }

    var repeatSystemImage: String {
        repeatMode == .one ? "repeat.1" : "repeat"
    }

    private var nextUp: (any Playable)? {
        guard hasNext, repeatMode != .one else { return nil }
        return queue[index + 1 < queue.count ? index + 1 : 0]
    }

    init(library: Library = .shared) {
        self.library = library
        if let rawQ = UserDefaults.standard.string(forKey: Self.qualityDefaultsKey),
           let parsedQ = QipaoAudioQuality(rawValue: rawQ) {
            self.preferredQuality = parsedQ
        } else {
            self.preferredQuality = .highest
        }
        if let rawE = UserDefaults.standard.string(forKey: Self.audioEffectDefaultsKey),
           let parsedE = QipaoAudioEffect(rawValue: rawE) {
            self.audioEffect = parsedE
        } else {
            self.audioEffect = .off
        }
        self.isAutoplayEnabled = UserDefaults.standard.object(forKey: Self.autoplayDefaultsKey) as? Bool ?? true
        self.isVinylTurntableMode = UserDefaults.standard.object(forKey: Self.vinylTurntableDefaultsKey) as? Bool ?? false
        self.isDanmakuEnabled = UserDefaults.standard.object(forKey: Self.danmakuDefaultsKey) as? Bool ?? false
        self.crossfadeSeconds = min(max(UserDefaults.standard.object(forKey: Self.crossfadeDefaultsKey) as? Double ?? 0, 0), 12)
        self.isLoudnessNormalizationEnabled = UserDefaults.standard.object(forKey: Self.loudnessNormDefaultsKey) as? Bool ?? true
        self.isBitPerfectSampleRateEnabled = UserDefaults.standard.object(forKey: Self.bitPerfectSampleRateDefaultsKey) as? Bool ?? false
        let rememberPerDev = UserDefaults.standard.object(forKey: Self.rememberEQPerDeviceKey) as? Bool ?? true
        self.rememberEQPerDevice = rememberPerDev

        let loadedPerDev: [String: QipaoCustomEQProfile] = {
            guard let data = UserDefaults.standard.data(forKey: Self.perDeviceEQDefaultsKey),
                  let dict = try? JSONDecoder().decode([String: QipaoCustomEQProfile].self, from: data) else {
                return [:]
            }
            return dict
        }()
        self.perDeviceEQProfiles = loadedPerDev

        let currentDevKey = OutputDeviceMonitor.currentDeviceStorageKey()
        if rememberPerDev, let devProfile = loadedPerDev[currentDevKey] {
            self.customEQProfile = devProfile
        } else if let data = UserDefaults.standard.data(forKey: Self.globalEQDefaultsKey),
                  let globalProf = try? JSONDecoder().decode(QipaoCustomEQProfile.self, from: data) {
            self.customEQProfile = globalProf
        } else {
            self.customEQProfile = .flat
        }

        Self.installRemoteCommandTargets(center: commands, box: WeakPlayerBox(self))

        OutputDeviceMonitor.onDefaultDeviceChanged = { [weak self] devKey, devName in
            self?.handleSystemOutputDeviceChanged(deviceKey: devKey, deviceName: devName)
        }
        OutputDeviceMonitor.onSampleRateChanged = { [weak self] deviceHz in
            self?.activeHardwareSampleRateHz = deviceHz
        }

        sessionObservers = [
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(
                    named: NSApplication.didBecomeActiveNotification
                ) {
                    self?.rewarmTicker()
                }
            }
        ]
        network.start()
    }

    // MARK: - Playback Entry Points

    func play(_ track: any Playable, in list: [any Playable]) {
        auditionTrackID = nil
        auditionWindow = nil
        auditionRemainingSeconds = 0
        let effectiveList = list.isEmpty ? [track] : list
        source = effectiveList
        queue = effectiveList
        index = effectiveList.firstIndex { $0.uniqueId == track.uniqueId } ?? 0
        if isShuffled { shuffleAhead() }
        startCurrent(autoPlay: true)
    }

    /// Starts or stops a 30-second chorus highlight audition (`试听副歌`) on a specific track row.
    func toggleChorusAudition(_ track: any Playable, in list: [any Playable]) {
        if auditionTrackID == track.uniqueId {
            if isPlaying {
                auditionTrackID = nil
                auditionWindow = nil
                auditionRemainingSeconds = 0
                pause()
            } else {
                resume()
            }
            return
        }

        let guessedChorus: (start: TimeInterval, duration: TimeInterval) = {
            if let seg = track.chorusSegment, seg.duration >= 4 {
                return (start: seg.start, duration: min(30.0, seg.duration))
            }
            let total = Double(track.duration ?? 180)
            if total >= 36 {
                let s = (total * 0.28).rounded()
                return (start: s, duration: min(30.0, max(12.0, total - s - 1.5)))
            }
            return (start: 0, duration: min(30.0, max(10.0, total)))
        }()

        auditionTrackID = track.uniqueId
        auditionWindow = guessedChorus
        auditionRemainingSeconds = max(1, Int(ceil(guessedChorus.duration)))

        let effectiveList = list.isEmpty ? [track] : list
        source = effectiveList
        queue = effectiveList
        index = effectiveList.firstIndex { $0.uniqueId == track.uniqueId } ?? 0
        startCurrent(autoPlay: true, initialPosition: guessedChorus.start)
    }

    func promoteAuditionToFullPlay() {
        auditionTrackID = nil
        auditionWindow = nil
        auditionRemainingSeconds = 0
    }

    func play(at position: Int) {
        guard queue.indices.contains(position), position != index else { return }
        index = position
        startCurrent(autoPlay: true)
    }

    func playNext(_ track: any Playable) {
        if queue.isEmpty {
            play(track, in: [track])
            return
        }
        var target = queue
        if let already = target.firstIndex(where: { $0.uniqueId == track.uniqueId }) {
            target.remove(at: already)
        }
        let place = min(index + 1, target.count)
        target.insert(track, at: place)
        set(order: target, pinAsSource: true)
    }

    func move(from offsets: IndexSet, to destination: Int) {
        guard !offsets.isEmpty else { return }
        var target = queue
        target.move(fromOffsets: offsets, toOffset: destination)
        set(order: target, pinAsSource: true)
    }

    func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        let ahead = min(index + 1, queue.count)
        move(from: IndexSet(offsets.map { $0 + ahead }), to: destination + ahead)
    }

    func remove(at offsets: IndexSet) {
        guard !offsets.isEmpty else { return }
        let leaving = Set(offsets.map { queue[$0].uniqueId })
        source.removeAll { leaving.contains($0.uniqueId) }
        var target = queue
        target.remove(atOffsets: offsets)
        set(order: target)
    }

    func setShuffled(_ on: Bool) {
        guard on != isShuffled else { return }
        isShuffled = on
        if on {
            shuffleAhead()
        } else {
            let held = current?.uniqueId
            queue = source
            if let held { index = queue.firstIndex { $0.uniqueId == held } ?? index }
        }
        persist()
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        persist()
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        cancelActiveCrossfade()
        let wasPlaying = isPlaying
        if wasPlaying, let engine {
            engine.pause()
            elapsed = engine.currentTime
        } else {
            engine?.pause()
        }
        lastSampledElapsed = elapsed
        lastSampledDate = .now
        isPlaying = false
        isBuffering = false
        heldOutputDevice = nil
        ticker?.invalidate()
        ticker = nil
        publishNowPlaying(elapsed: elapsed)
        if wasPlaying {
            persist()
        }
    }

    func resume() {
        if engine == nil {
            if current != nil, !isFetchingFile {
                startCurrent(autoPlay: true, initialPosition: elapsed)
            }
            return
        }
        guard !isPlaying else { return }
        playbackProblem = nil
        heldOutputDevice = OutputDeviceMonitor.current()
        engine?.volume = volume
        engine?.play()
        elapsed = engine?.currentTime ?? elapsed
        lastSampledElapsed = elapsed
        lastSampledDate = .now
        isPlaying = true
        armTicker()
        publishNowPlaying(elapsed: elapsed)
    }

    func retry() {
        playbackProblem = nil
        startCurrent(autoPlay: true, initialPosition: elapsed)
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
            startCurrent(autoPlay: true)
        } else if repeatMode != .off {
            index = 0
            startCurrent(autoPlay: true)
        } else if isAutoplayEnabled, let seed = current ?? queue.last, let provider = onRequestAutoplayTracks {
            guard !isFetchingAutoplay else { return }
            isFetchingAutoplay = true
            autoplayTask?.cancel()
            autoplayTask = Task { [weak self] in
                guard let self else { return }
                defer { self.isFetchingAutoplay = false }
                let fetched = await provider(seed)
                guard !Task.isCancelled else { return }
                let priorCount = self.queue.count
                self.appendTracksToQueue(fetched)
                if self.queue.count > priorCount {
                    self.index = priorCount
                    self.startCurrent(autoPlay: true)
                } else {
                    self.pause()
                    self.seek(to: 0)
                }
            }
        } else {
            pause()
            seek(to: 0)
        }
    }

    func appendTracksToQueue(_ newTracks: [any Playable]) {
        guard !newTracks.isEmpty else { return }
        var seen = Set(queue.map(\.uniqueId))
        let unique = newTracks.filter { seen.insert($0.uniqueId).inserted }
        guard !unique.isEmpty else { return }
        queue.append(contentsOf: unique)
        var sourceSeen = Set(source.map(\.uniqueId))
        source.append(contentsOf: unique.filter { sourceSeen.insert($0.uniqueId).inserted })
        persist()
        prefetchNextTrackIfNeeded()
    }

    /// Replaces upcoming items (`queue[(index + 1)...]`) seamlessly without interrupting the active track,
    /// or seeds `queue[0]` when nothing is currently loaded.
    func replaceUpcomingQueue(with newTracks: [any Playable]) {
        guard !newTracks.isEmpty else { return }
        guard let active = current, queue.indices.contains(index) else {
            source = newTracks
            queue = newTracks
            index = 0
            startCurrent(autoPlay: isPlaying)
            return
        }
        let prefix = Array(queue[0...index])
        var seen = Set<String>([active.uniqueId])
        var tail: [any Playable] = []
        for candidate in newTracks where !candidate.uniqueId.isEmpty && seen.insert(candidate.uniqueId).inserted {
            tail.append(candidate)
        }
        guard !tail.isEmpty else { return }
        let updated = prefix + tail
        queue = updated
        source = updated
        if isShuffled {
            shuffleAhead()
        }
        persist()
        prefetchNextTrackIfNeeded()
    }

    func setSleepTimer(_ option: QipaoSleepTimerOption) {
        sleepTimerTicker?.invalidate()
        sleepTimerTicker = nil
        sleepTimerOption = option

        guard let durationSecs = option.durationSeconds else {
            sleepTimerDeadline = nil
            sleepTimerRemainingSeconds = nil
            return
        }

        let deadline = Date().addingTimeInterval(TimeInterval(durationSecs))
        sleepTimerDeadline = deadline
        sleepTimerRemainingSeconds = durationSecs

        sleepTimerTicker = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tickSleepTimer()
            }
        }
    }

    private func tickSleepTimer() {
        guard let deadline = sleepTimerDeadline else {
            setSleepTimer(.off)
            return
        }
        let remaining = Int(ceil(deadline.timeIntervalSinceNow))
        if remaining <= 0 {
            setSleepTimer(.off)
            pause()
        } else {
            sleepTimerRemainingSeconds = remaining
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if elapsed > 3.5 {
            seek(to: 0)
            return
        }
        if index > 0 {
            index -= 1
            startCurrent(autoPlay: true)
        } else if repeatMode != .off {
            index = max(queue.count - 1, 0)
            startCurrent(autoPlay: true)
        } else {
            seek(to: 0)
        }
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, max(duration, time)))
        elapsed = clamped
        lastSampledElapsed = clamped
        lastSampledDate = .now
        if let engine {
            pendingSeekDuringLoad = nil
            engine.currentTime = clamped
        } else {
            pendingSeekDuringLoad = clamped
        }
        publishNowPlaying(elapsed: clamped)
        persist()
    }

    /// Sub-millisecond extrapolated playback time for 60/120Hz karaoke & floating desktop lyrics.
    func smoothPlaybackTime(at date: Date = .now) -> TimeInterval {
        guard isPlaying, engine != nil else { return elapsed }
        let extrapolated = lastSampledElapsed + max(0, date.timeIntervalSince(lastSampledDate)) * Double(playbackRate)
        return duration > 0 ? min(extrapolated, duration) : extrapolated
    }

    func seekToChorus() {
        guard let chorus = effectiveChorus else { return }
        seek(to: chorus.start)
        if !isPlaying {
            resume()
        }
    }

    func download(_ track: any Playable) async {
        guard !track.uniqueId.hasPrefix("local:") else { return }
        do {
            let resolved = try await QipaoAudioResolverService.shared.resolvePlayback(
                trackID: track.uniqueId,
                mediaType: track.qipaoMediaType,
                preferredQuality: preferredQuality,
                persistToDownloads: true
            )
            library.markOfflineFile(path: resolved.localFileURL.path, for: track)
        } catch {
            playbackProblem = PlaybackProblem(
                message: error.localizedDescription,
                symbol: "exclamationmark.triangle.fill"
            )
        }
    }

    func restore() {
        guard !hasRestoredPlayback else { return }
        hasRestoredPlayback = true
        guard let snap = PlaybackPersistence.load(), !snap.queue.isEmpty else { return }

        let byID = Dictionary(uniqueKeysWithValues: library.storedTracks.map { ($0.uniqueId, $0) })
        let restoredQueue = snap.queue.compactMap { byID[$0] }
        guard !restoredQueue.isEmpty else { return }

        let restoredSource = snap.source.compactMap { byID[$0] }
        source = restoredSource.isEmpty ? restoredQueue : restoredSource
        queue = restoredQueue
        index = min(max(snap.currentIndex, 0), restoredQueue.count - 1)
        isShuffled = snap.isShuffled
        repeatMode = snap.repeatMode
        volume = snap.volume
        let targetProgress = snap.progress
        startCurrent(autoPlay: false, initialPosition: targetProgress)
    }

    func stop() {
        cancelActiveCrossfade()
        loading?.cancel()
        loading = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchingID = nil
        ticker?.invalidate()
        ticker = nil
        engine?.stop()
        engine = nil
        activeVideoPlayer = nil
        activeVideoAspectRatio = nil
        activeSourceSampleRateHz = 0
        activeSourceBitDepth = 0
        activeChorus = nil
        current = nil
        queue = []
        source = []
        index = 0
        isPlaying = false
        isFetchingFile = false
        isBuffering = false
        elapsed = 0
        duration = 0
        activeQuality = nil
        activeBitrateKbps = 0
        activeCodecName = ""
        activeStreamBytes = 0
        heldOutputDevice = nil
        PlaybackPersistence.clear()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Internal Resolution & Lifecycle

    private func reloadCurrentForQualityChange() {
        guard current != nil else { return }
        let wasPlaying = isPlaying
        let savedTime = elapsed
        startCurrent(autoPlay: wasPlaying, initialPosition: savedTime)
    }

    private func startCurrent(autoPlay: Bool, initialPosition: TimeInterval = 0) {
        guard queue.indices.contains(index) else { return }
        let track = queue[index]

        if !isCrossfadingIn || track.isVideoMedia {
            cancelActiveCrossfade()
        }
        loading?.cancel()
        ticker?.invalidate()
        ticker = nil
        engine?.stop()
        engine = nil
        activeVideoPlayer = nil
        activeVideoAspectRatio = track.metadataVideoAspect ?? (track.isVideoMedia ? (16.0 / 9.0) : nil)
        activeChorus = track.chorusSegment
        crossfadeTriggeredTrackID = nil

        let isTrackTransition = (current?.uniqueId != track.uniqueId)
        if isTrackTransition, track.isVideoMedia {
            prefersVideoDisplay = !isPureAudioVideoMode
        }
        current = track
        pendingSeekDuringLoad = initialPosition > 0 ? initialPosition : nil
        elapsed = initialPosition
        lastSampledElapsed = initialPosition
        lastSampledDate = .now
        duration = Double(track.duration ?? 0)
        playbackProblem = nil
        isFetchingFile = true
        isBuffering = autoPlay
        isPlaying = autoPlay

        onTrackStarted?(track)
        requestAutoplayExtensionIfNeeded()
        Lyrics.shared.load(track)
        // Proactively pre-warm high-resolution (`768px`) covers for the upcoming 3 tracks in the queue
        // so track transitions render the new song's artwork on Frame 0 with 0ms wait!
        if index + 1 < queue.count {
            let upcoming = Array(queue[(index + 1)..<min(index + 4, queue.count)])
            CoverArtwork.shared.prefetch(upcoming, side: 300)
        }
        Task { [weak self] in
            await CoverArtwork.shared.load(track: track, side: 300)
            guard let self, self.current?.uniqueId == track.uniqueId else { return }
            self.publishNowPlaying(elapsed: self.elapsed)
        }
        publishNowPlaying(elapsed: initialPosition)

        loading = Task { [weak self] in
            guard let self else { return }
            let targetID = track.uniqueId
            let targetMediaType = track.qipaoMediaType

            // 1. Check offline local file first when quality matches or file is local import
            if let localPath = track.localPath,
               FileManager.default.fileExists(atPath: localPath),
               track.uniqueId.hasPrefix("local:") {
                await self.mountLocalEngine(
                    path: localPath,
                    for: track,
                    preferAVPlayer: track.isVideoMedia,
                    autoPlay: autoPlay,
                    initialPosition: initialPosition
                )
                return
            }

            // 2. Resolve & decrypt Qipao CENC audio/video stream (`track_v2` or `video_v2`)
            do {
                let resolved = try await QipaoAudioResolverService.shared.resolvePlayback(
                    trackID: targetID,
                    mediaType: targetMediaType,
                    preferredQuality: self.preferredQuality,
                    persistToDownloads: false
                )
                guard !Task.isCancelled, self.current?.uniqueId == targetID else { return }

                if self.activeQuality != resolved.activeQuality {
                    self.activeQuality = resolved.activeQuality
                }
                let nextBitrate = resolved.bitrate > 1_000 ? (resolved.bitrate / 1_000) : resolved.bitrate
                if self.activeBitrateKbps != nextBitrate {
                    self.activeBitrateKbps = nextBitrate
                }
                let nextCodec = resolved.codec.isEmpty
                    ? (resolved.activeQuality == .lossless || resolved.activeQuality == .hiRes ? "FLAC" : "AAC")
                    : resolved.codec.uppercased()
                if self.activeCodecName != nextCodec {
                    self.activeCodecName = nextCodec
                }
                let nextBytes = (try? FileManager.default.attributesOfItem(atPath: resolved.localFileURL.path)[.size] as? Int64) ?? 0
                if self.activeStreamBytes != nextBytes {
                    self.activeStreamBytes = nextBytes
                }
                if !resolved.availableQualities.isEmpty && self.availableQualities != resolved.availableQualities {
                    self.availableQualities = resolved.availableQualities
                }
                Lyrics.shared.acceptQipaoLyrics(
                    trackID: targetID,
                    lines: resolved.lyricLines,
                    isPureMusic: resolved.isPureMusic
                )
                var resolvedInitialPosition = self.pendingSeekDuringLoad ?? initialPosition
                self.pendingSeekDuringLoad = nil
                if let updatedTrack = resolved.trackMetadata {
                    if let updatedAspect = updatedTrack.metadataVideoAspect {
                        self.activeVideoAspectRatio = updatedAspect
                    }
                    if let updatedChorus = updatedTrack.chorusSegment {
                        self.activeChorus = updatedChorus
                        if self.auditionTrackID == targetID {
                            let audLen = min(30.0, max(8.0, updatedChorus.duration))
                            self.auditionWindow = (start: updatedChorus.start, duration: audLen)
                            self.auditionRemainingSeconds = Int(ceil(audLen))
                            resolvedInitialPosition = updatedChorus.start
                        }
                    }
                    self.library.upsertQipaoTracks([updatedTrack])
                    if (self.current?.coverUniqueId?.isEmpty ?? true),
                       let newCover = updatedTrack.coverUniqueId,
                       !newCover.isEmpty {
                        self.current = updatedTrack
                        Task { [weak self] in
                            await CoverArtwork.shared.load(track: updatedTrack, side: 300)
                            guard let self, self.current?.uniqueId == targetID else { return }
                            self.publishNowPlaying(elapsed: self.elapsed)
                        }
                    }
                }

                let shouldAutoPlay = autoPlay && self.isPlaying
                if !resolved.streamingCandidateURLs.isEmpty {
                    await self.mountStreamingVideoEngine(
                        resolved: resolved,
                        for: track,
                        autoPlay: shouldAutoPlay,
                        initialPosition: resolvedInitialPosition
                    )
                } else {
                    await self.mountLocalEngine(
                        path: resolved.localFileURL.path,
                        for: track,
                        preferAVPlayer: resolved.isVideoStream || track.isVideoMedia || resolved.activeQuality == .spatial,
                        enableStereoSpatialization: resolved.activeQuality == .spatial,
                        autoPlay: shouldAutoPlay,
                        initialPosition: resolvedInitialPosition
                    )
                }

                // Cloud recently played report (fire-and-forget)
                Task.detached(priority: .utility) {
                    try? await QipaoAccountService().appendRecentlyPlayed(
                        trackID: targetID,
                        mediaType: targetMediaType
                    )
                }
            } catch {
                guard !Task.isCancelled, self.current?.uniqueId == targetID else { return }
                // Fallback to offline copy if available
                if let localPath = track.localPath, FileManager.default.fileExists(atPath: localPath) {
                    await self.mountLocalEngine(
                        path: localPath,
                        for: track,
                        preferAVPlayer: track.isVideoMedia,
                        autoPlay: autoPlay,
                        initialPosition: initialPosition
                    )
                    return
                }
                self.isFetchingFile = false
                self.isBuffering = false
                self.isPlaying = false
                self.playbackProblem = PlaybackProblem(
                    message: error.localizedDescription,
                    symbol: "wifi.exclamationmark"
                )
            }
        }
    }

    private func mountStreamingVideoEngine(
        resolved: ResolvedQipaoPlayback,
        for track: any Playable,
        autoPlay: Bool,
        initialPosition: TimeInterval
    ) async {
        let fallbackDur = Double(track.duration ?? 0)
        if let streamEngine = await AVPlayerSongEngine.loadStreamingVideo(
            trackID: track.uniqueId,
            candidateURLs: resolved.streamingCandidateURLs,
            cencKeyBytes: resolved.streamingCencKeyBytes,
            enableStereoSpatialization: resolved.activeQuality == .spatial,
            fallbackAspect: activeVideoAspectRatio,
            fallbackDuration: fallbackDur
        ) {
            guard !Task.isCancelled, current?.uniqueId == track.uniqueId else {
                streamEngine.stop()
                return
            }
            cancelActiveCrossfade()
            streamEngine.volume = volume
            streamEngine.fadeMultiplier = 1.0
            streamEngine.playbackRate = playbackRate
            streamEngine.onEnd = { [weak self] in
                self?.handleSongEnded()
            }
            let loadedDur = streamEngine.duration > 0 ? streamEngine.duration : fallbackDur
            duration = loadedDur
            if initialPosition > 0, (loadedDur <= 0 || initialPosition < loadedDur) {
                streamEngine.currentTime = initialPosition
            }
            engine = streamEngine
            activeVideoPlayer = streamEngine.videoPlayer
            if let exactAspect = streamEngine.videoAspectRatio {
                activeVideoAspectRatio = exactAspect
            }
            if autoPlay {
                heldOutputDevice = OutputDeviceMonitor.current()
                streamEngine.play()
                elapsed = initialPosition > 0 ? initialPosition : streamEngine.currentTime
                lastSampledElapsed = elapsed
                lastSampledDate = .now
                isFetchingFile = false
                isBuffering = false
                isPlaying = true
                library.notePlayed(track)
                armTicker()
            } else {
                elapsed = initialPosition > 0 ? initialPosition : streamEngine.currentTime
                lastSampledElapsed = elapsed
                lastSampledDate = .now
                isFetchingFile = false
                isBuffering = false
                isPlaying = false
            }
            publishNowPlaying(elapsed: elapsed)
            persist()
            prefetchNextTrackIfNeeded()
            return
        }

        // Automatic fallback: if Range streaming was rejected by all CDN mirrors, download locally and play
        if let downloaded = try? await QipaoAudioResolverService.shared.resolvePlayback(
            trackID: track.uniqueId,
            mediaType: track.qipaoMediaType,
            preferredQuality: preferredQuality,
            persistToDownloads: true
        ), !Task.isCancelled, current?.uniqueId == track.uniqueId {
            await mountLocalEngine(
                path: downloaded.localFileURL.path,
                for: track,
                preferAVPlayer: true,
                autoPlay: autoPlay,
                initialPosition: initialPosition
            )
            return
        }

        guard !Task.isCancelled, current?.uniqueId == track.uniqueId else { return }
        isFetchingFile = false
        isBuffering = false
        isPlaying = false
        playbackProblem = PlaybackProblem(
            message: tr("无法打开视频媒体流"),
            symbol: "film.stack"
        )
    }

    private func mountLocalEngine(
        path: String,
        for track: any Playable,
        preferAVPlayer: Bool,
        enableStereoSpatialization: Bool = false,
        autoPlay: Bool,
        initialPosition: TimeInterval
    ) async {
        // Open `AVAudioFile` ONCE off the main thread and pre-lock external DAC clock BEFORE AVAudioEngine mounts,
        // preventing double container parsing, mid-stream reconfiguration clicks, and fractional resampling.
        let openedBox: OpenedAudioFileBox
        if !preferAVPlayer && !path.lowercased().hasSuffix(".mp4") {
            openedBox = await LocalMediaEngineLoader.openAndProbeAudioFile(path: path)
            if isBitPerfectSampleRateEnabled, openedBox.sampleRateHz >= 8_000 {
                let outcome = await OutputDeviceMonitor.applyBitPerfectSampleRate(sourceHz: openedBox.sampleRateHz)
                if outcome.deviceHz > 0, abs(activeHardwareSampleRateHz - outcome.deviceHz) > 0.5 {
                    activeHardwareSampleRateHz = outcome.deviceHz
                }
            }
        } else {
            openedBox = OpenedAudioFileBox(file: nil, sampleRateHz: 0, bitDepth: 0)
        }

        let effectiveStart: TimeInterval = {
            if initialPosition > 0 { return initialPosition }
            if isChorusPreviewMode, let chorus = effectiveChorus, chorus.start > 0 {
                return chorus.start
            }
            return 0
        }()

        guard let loaded = await LocalMediaEngineLoader.load(
            path: path,
            preferAVPlayer: preferAVPlayer,
            enableStereoSpatialization: enableStereoSpatialization,
            preopenedFile: openedBox.file,
            initialEffect: audioEffect,
            initialPosition: effectiveStart
        ) else {
            isFetchingFile = false
            isBuffering = false
            isPlaying = false
            playbackProblem = PlaybackProblem(
                message: tr("无法打开解密后的媒体流"),
                symbol: "waveform.slash"
            )
            return
        }
        guard !Task.isCancelled, current?.uniqueId == track.uniqueId else {
            loaded.stop()
            return
        }

        let nextSrcHz = loaded.sourceSampleRateHz > 0 ? loaded.sourceSampleRateHz : openedBox.sampleRateHz
        if abs(activeSourceSampleRateHz - nextSrcHz) > 0.5 { activeSourceSampleRateHz = nextSrcHz }
        let nextBits = loaded.sourceBitDepth > 0 ? loaded.sourceBitDepth : openedBox.bitDepth
        if activeSourceBitDepth != nextBits { activeSourceBitDepth = nextBits }
        let nextHwHz = OutputDeviceMonitor.currentNominalSampleRate() ?? activeHardwareSampleRateHz
        if abs(activeHardwareSampleRateHz - nextHwHz) > 0.5 { activeHardwareSampleRateHz = nextHwHz }
        let nextBT = OutputDeviceMonitor.isBluetoothOutputDevice()
        if isCurrentOutputBluetooth != nextBT { isCurrentOutputBluetooth = nextBT }

        if track.uniqueId.hasPrefix("local:") {
            activeQuality = nil
            activeCodecName = URL(fileURLWithPath: path).pathExtension.uppercased()
            let fSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? track.size
            activeStreamBytes = fSize
            if loaded.duration > 0, fSize > 0 {
                activeBitrateKbps = Int((Double(fSize) * 8.0 / loaded.duration / 1000.0).rounded())
            }
        }

        loaded.setLoudnessNormalizationEnabled(isLoudnessNormalizationEnabled)
        loaded.applyCustomEQProfile(customEQProfile, fallbackEffect: audioEffect)
        loaded.setVocalAttenuation(vocalAttenuation)
        loaded.volume = volume
        loaded.fadeMultiplier = isCrossfadingIn ? 0.08 : 1.0
        loaded.playbackRate = playbackRate
        loaded.onEnd = { [weak self] in
            self?.handleSongEnded()
        }
        loaded.prime()
        let loadedDur = loaded.duration > 0 ? loaded.duration : Double(track.duration ?? 0)
        duration = loadedDur
        if effectiveStart > 0, effectiveStart < loaded.duration, !(loaded is TunedAudioSongEngine) {
            loaded.currentTime = effectiveStart
        }

        engine = loaded
        activeVideoPlayer = loaded.videoPlayer
        if let exactAspect = loaded.videoAspectRatio {
            activeVideoAspectRatio = exactAspect
        } else if loaded.videoPlayer == nil {
            activeVideoAspectRatio = nil
        }

        if autoPlay {
            heldOutputDevice = OutputDeviceMonitor.current()
            loaded.play()
            elapsed = loaded.currentTime
            lastSampledElapsed = elapsed
            lastSampledDate = .now
            isFetchingFile = false
            isBuffering = false
            isPlaying = true
            library.notePlayed(track)
            armTicker()
        } else {
            elapsed = loaded.currentTime
            lastSampledElapsed = elapsed
            lastSampledDate = .now
            isFetchingFile = false
            isBuffering = false
            isPlaying = false
        }

        publishNowPlaying(elapsed: elapsed)
        persist()
        prefetchNextTrackIfNeeded()
    }

    private func handleSongEnded() {
        if sleepTimerOption == .afterCurrentTrack {
            setSleepTimer(.off)
            pause()
            seek(to: 0)
            return
        }
        if repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        next()
    }

    private func requestAutoplayExtensionIfNeeded() {
        guard isAutoplayEnabled,
              repeatMode == .off,
              !isFetchingAutoplay,
              !queue.isEmpty,
              queue.count - 1 - index <= 2,
              let seed = queue.last ?? current,
              !seed.uniqueId.hasPrefix("local:"),
              let provider = onRequestAutoplayTracks else {
            return
        }
        isFetchingAutoplay = true
        autoplayTask?.cancel()
        autoplayTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isFetchingAutoplay = false }
            let more = await provider(seed)
            guard !Task.isCancelled else { return }
            self.appendTracksToQueue(more)
        }
    }

    private func armTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
    }

    private func rewarmTicker() {
        if isPlaying, engine != nil {
            armTicker()
        }
    }

    private func tick() {
        guard isPlaying, let engine else { return }
        if isPlaying, let held = heldOutputDevice, !OutputDeviceMonitor.isPresent(held) {
            pause()
            return
        }
        elapsed = engine.currentTime
        lastSampledElapsed = elapsed
        lastSampledDate = .now
        if engine.duration > 0, abs(duration - engine.duration) > 0.05 {
            duration = engine.duration
        }
        if let audID = auditionTrackID {
            if current?.uniqueId != audID {
                auditionTrackID = nil
                auditionWindow = nil
                auditionRemainingSeconds = 0
            } else if let win = auditionWindow {
                let end = win.start + win.duration
                let rem = max(0, Int(ceil(end - elapsed)))
                if auditionRemainingSeconds != rem {
                    auditionRemainingSeconds = rem
                }
                if isPlaying, elapsed >= end {
                    auditionTrackID = nil
                    auditionWindow = nil
                    auditionRemainingSeconds = 0
                    pause()
                    return
                }
            }
        }
        if isPlaying, isChorusPreviewMode, repeatMode != .one,
           let chorus = effectiveChorus,
           elapsed >= chorus.start + chorus.duration {
            next()
            return
        }
        if isPlaying,
           crossfadeSeconds >= 1.0,
           !isCrossfadingIn,
           repeatMode != .one,
           sleepTimerOption != .afterCurrentTrack,
           !isChorusPreviewMode,
           auditionTrackID == nil,
           activeVideoPlayer == nil,
           hasNext,
           duration >= crossfadeSeconds * 2 + 8,
           let curID = current?.uniqueId,
           crossfadeTriggeredTrackID != curID {
            let remaining = duration - elapsed
            if remaining <= crossfadeSeconds, remaining > 0.25 {
                crossfadeTriggeredTrackID = curID
                advanceWithCrossfade(fadeDuration: min(crossfadeSeconds, remaining))
                return
            }
        }
        if activeVideoPlayer != nil, let exactAspect = engine.videoAspectRatio, exactAspect != activeVideoAspectRatio {
            activeVideoAspectRatio = exactAspect
        }
        let sec = Int(elapsed)
        if sec != lastPersistedSecond {
            if lastPersistedSecond >= 0, isPlaying {
                library.recordListenSeconds(1)
            }
            lastPersistedSecond = sec
            // Persist snapshot every 15s during continuous playback (plus immediately on pause/seek/track change)
            // and avoid redundant 1Hz XPC calls to MPNowPlayingInfoCenter (macOS extrapolates via PlaybackRate).
            if sec % 15 == 0 {
                persist()
            }
        }
    }

    private func advanceWithCrossfade(fadeDuration: TimeInterval) {
        guard let outgoing = engine else {
            next()
            return
        }
        cancelActiveCrossfade()
        outgoing.onEnd = nil
        engine = nil
        fadingOutEngine = outgoing
        isCrossfadingIn = true

        let startedAt = Date()
        let safeDuration = max(1.0, fadeDuration)
        crossfadeTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let t = min(1.0, max(0, Date().timeIntervalSince(startedAt) / safeDuration))
                let outGain = Float(cos(t * .pi * 0.5))
                let inGain = Float(sin(t * .pi * 0.5))
                self.fadingOutEngine?.fadeMultiplier = outGain
                if self.isCrossfadingIn {
                    self.engine?.fadeMultiplier = max(0.06, inGain)
                }
                if t >= 1.0 {
                    self.cancelActiveCrossfade()
                }
            }
        }
        next()
    }

    private func cancelActiveCrossfade() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        fadingOutEngine?.stop()
        fadingOutEngine = nil
        isCrossfadingIn = false
        engine?.fadeMultiplier = 1.0
    }

    private func prefetchNextTrackIfNeeded() {
        guard let upcoming = nextUp,
              !upcoming.uniqueId.hasPrefix("local:"),
              upcoming.uniqueId != prefetchingID else {
            return
        }
        let upcomingID = upcoming.uniqueId
        prefetchingID = upcomingID
        prefetchTask?.cancel()
        let quality = preferredQuality
        let mediaType = upcoming.qipaoMediaType
        // Defer background prefetch by 1.5s at `.utility` priority so downloading + decrypting 30–120 MB
        // Lossless / Hi-Res / Spatial tracks never competes with starting the current track or UI animations.
        prefetchTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            _ = try? await QipaoAudioResolverService.shared.resolvePlayback(
                trackID: upcomingID,
                mediaType: mediaType,
                preferredQuality: quality,
                persistToDownloads: false
            )
        }
    }

    private func shuffleAhead() {
        guard index < queue.count else { return }
        let currentItem = queue[index]
        var tail = Array(queue.dropFirst(index + 1))
        tail.shuffle()
        queue.replaceSubrange(index..<queue.count, with: [currentItem] + tail)
    }

    private func set(order: [any Playable], pinAsSource: Bool = false) {
        let held = current?.uniqueId
        queue = order
        if pinAsSource { source = order }
        if let held, let found = order.firstIndex(where: { $0.uniqueId == held }) {
            index = found
        } else {
            index = min(index, max(order.count - 1, 0))
        }
        persist()
    }

    private func publishNowPlaying(elapsed: TimeInterval) {
        guard let track = current else {
            cachedNowPlayingArtwork = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        commands.likeCommand.isActive = library.isFavorite(track.uniqueId)

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.displayTitle,
            MPMediaItemPropertyArtist: track.displayPerformer,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0
        ]
        if let album = track.albumSubtitle {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let image = CoverArtwork.shared.largest(for: track),
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let pxWidth = cgImage.width
            let artwork: MPMediaItemArtwork
            if let cached = cachedNowPlayingArtwork,
               cached.trackID == track.uniqueId,
               cached.pixelWidth == pxWidth {
                artwork = cached.artwork
            } else {
                let created = Self.makeNowPlayingArtwork(cgImage: cgImage, size: image.size)
                cachedNowPlayingArtwork = (track.uniqueId, pxWidth, created)
                artwork = created
            }
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Constructed in a `nonisolated` context so MediaPlayer's background `*/accessQueue` can invoke
    /// `-[MPMediaItemArtwork jpegDataWithSize:]` without triggering a Swift 6 `@MainActor` isolation trap.
    nonisolated private static func makeNowPlayingArtwork(
        cgImage: CGImage,
        size: CGSize
    ) -> MPMediaItemArtwork {
        let safeSize = CGSize(width: max(size.width, 64), height: max(size.height, 64))
        return MPMediaItemArtwork(boundsSize: safeSize) { _ in
            NSImage(cgImage: cgImage, size: safeSize)
        }
    }

    /// Registers `MPRemoteCommandCenter` handlers from a `nonisolated` context so MediaPlayer callbacks
    /// never carry implicit `@MainActor` runtime assertions if invoked off the main queue.
    nonisolated private static func installRemoteCommandTargets(
        center: MPRemoteCommandCenter,
        box: WeakPlayerBox
    ) {
        center.playCommand.addTarget { _ in
            Task { @MainActor in box.player?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { _ in
            Task { @MainActor in box.player?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { _ in
            Task { @MainActor in box.player?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { _ in
            Task { @MainActor in box.player?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { _ in
            Task { @MainActor in box.player?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let targetTime = event.positionTime
            Task { @MainActor in box.player?.seek(to: targetTime) }
            return .success
        }
        center.likeCommand.localizedTitle = tr("喜欢")
        center.likeCommand.localizedShortTitle = tr("喜欢")
        center.likeCommand.addTarget { _ in
            Task { @MainActor in
                guard let player = box.player, let track = player.current else { return }
                player.library.toggleFavorite(track)
                player.publishNowPlaying(elapsed: player.elapsed)
            }
            return .success
        }
        center.likeCommand.isEnabled = true
    }

    private func persist() {
        guard !queue.isEmpty else { return }
        let snap = PlaybackSnapshot(
            queue: queue.map(\.uniqueId),
            source: source.map(\.uniqueId),
            currentIndex: index,
            progress: elapsed,
            isShuffled: isShuffled,
            repeatMode: repeatMode,
            volume: volume
        )
        PlaybackPersistence.save(snap)
    }
}

private final class WeakPlayerBox: @unchecked Sendable {
    weak var player: Player?
    init(_ player: Player) {
        self.player = player
    }
}

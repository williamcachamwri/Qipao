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
import QipaoDesignSystem

// 隔离高频进度更新的独立时钟，避免全局播放器通知冲刷整棵视图树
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

// 驱动解密音频与视频流、系统媒体中心、输出设备监听及队列持久化的原生播放器
@MainActor
final class Player: ObservableObject {
    enum RepeatMode: String, Equatable, Sendable, Codable {
        case off, all, one
    }

    @Published private(set) var current: (any Playable)?
    @Published private(set) var isPlaying = false
    let clock = PlayerProgressClock()
    let elapsedSubject = PassthroughSubject<TimeInterval, Never>()
    // 主窗口最小化或被遮挡时抑制五赫兹进度通知以节省功耗
    var suppressesMainWindowProgressUpdates = false
    // 外部程序坞迷你播放器可见时保持进度时钟更新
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
            if abs(elapsed - oldValue) >= 0.025 || elapsed == 0 {
                elapsedSubject.send(elapsed)
            }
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

    // 当前选定的用户偏好音质档位
    @Published var preferredQuality: QipaoAudioQuality {
        didSet {
            guard preferredQuality != oldValue else { return }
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
    // 听抖音闭屏纯听开关，跨视频切歌自动保持纯音频状态
    @Published var isPureAudioVideoMode = false {
        didSet {
            let nextPref = !isPureAudioVideoMode
            if prefersVideoDisplay != nextPref {
                prefersVideoDisplay = nextPref
            }
        }
    }

    // 零点七五倍至二倍变速不变调播放速率
    @Published var playbackRate: Float = 1.0 {
        didSet {
            let clamped = min(max(playbackRate, 0.5), 2.5)
            if abs(playbackRate - clamped) > 0.001 {
                playbackRate = clamped
                return
            }
            guard abs(playbackRate - oldValue) > 0.001 else { return }
            if let engine {
                if isPlaying {
                    setElapsedIfNeeded(engine.currentTime, force: true)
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
            if activeOutputDeviceID != deviceID { activeOutputDeviceID = deviceID }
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
        let curID = OutputDeviceMonitor.current()
        if activeOutputDeviceID != curID { activeOutputDeviceID = curID }
        if activeOutputDeviceName != deviceName { activeOutputDeviceName = deviceName }
        let nextHz = OutputDeviceMonitor.currentNominalSampleRate() ?? 0
        if abs(activeHardwareSampleRateHz - nextHz) > 0.5 { activeHardwareSampleRateHz = nextHz }
        let nextBT = OutputDeviceMonitor.isBluetoothOutputDevice()
        if isCurrentOutputBluetooth != nextBT { isCurrentOutputBluetooth = nextBT }

        if isBitPerfectSampleRateEnabled, activeSourceSampleRateHz >= 8_000 {
            let targetSourceHz = activeSourceSampleRateHz
            Task { [weak self] in
                let outcome = await OutputDeviceMonitor.applyBitPerfectSampleRate(sourceHz: targetSourceHz)
                guard let self else { return }
                if outcome.deviceHz > 0, abs(self.activeHardwareSampleRateHz - outcome.deviceHz) > 0.5 {
                    self.activeHardwareSampleRateHz = outcome.deviceHz
                }
            }
        }
        guard rememberEQPerDevice else { return }
        isSwitchingDeviceEQ = true
        defer { isSwitchingDeviceEQ = false }
        if let savedForDevice = perDeviceEQProfiles[deviceKey], customEQProfile != savedForDevice {
            customEQProfile = savedForDevice
        }
    }

    // 实时音频引擎汽水音效预设
    @Published var audioEffect: QipaoAudioEffect {
        didSet {
            guard audioEffect != oldValue else { return }
            UserDefaults.standard.set(audioEffect.rawValue, forKey: Self.audioEffectDefaultsKey)
            engine?.applyCustomEQProfile(customEQProfile, fallbackEffect: audioEffect)
        }
    }

    // 实时伴奏人声消除强度（零为原唱，一为最大伴奏消音）
    @Published var vocalAttenuation: Float = 0 {
        didSet {
            let clamped = min(max(vocalAttenuation, 0), 1)
            if abs(vocalAttenuation - clamped) > 0.001 {
                vocalAttenuation = clamped
                return
            }
            guard abs(vocalAttenuation - oldValue) > 0.001 else { return }
            engine?.setVocalAttenuation(clamped)
        }
    }

    var isVocalSingActive: Bool {
        vocalAttenuation > 0.05
    }

    func toggleVocalSingMode() {
        vocalAttenuation = isVocalSingActive ? 0.0 : 0.88
    }

    // 十段自定义参量均衡器配置（含前级增益、低音增强与空间宽度）
    @Published var customEQProfile: QipaoCustomEQProfile {
        didSet {
            guard customEQProfile != oldValue else { return }
            engine?.applyCustomEQProfile(customEQProfile, fallbackEffect: audioEffect)
            persistCustomEQForCurrentDevice()
        }
    }

    // 按输出音频设备自动记忆并切换十段均衡器曲线
    @Published var rememberEQPerDevice: Bool {
        didSet {
            guard rememberEQPerDevice != oldValue else { return }
            UserDefaults.standard.set(rememberEQPerDevice, forKey: Self.rememberEQPerDeviceKey)
            if rememberEQPerDevice {
                persistCustomEQForCurrentDevice()
            }
        }
    }

    @Published private(set) var activeOutputDeviceName: String = OutputDeviceMonitor.currentDeviceName()

    // 当前歌曲的副歌高潮起止时间段（秒）
    @Published private(set) var activeChorus: (start: TimeInterval, duration: TimeInterval)?
    // 优先返回云端副歌区间，缺失时为长曲目合成高潮预览窗口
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
    // 开启副歌巡航后切歌直达高潮并在副歌结束时自动切入下一首
    @Published var isChorusPreviewMode = false {
        didSet {
            guard isChorusPreviewMode != oldValue else { return }
            if isChorusPreviewMode {
                clearAuditionStateIfNeeded()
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

    // 曲目列表行三十秒副歌快速试听状态
    @Published private(set) var auditionTrackID: String?
    @Published private(set) var auditionWindow: (start: TimeInterval, duration: TimeInterval)?
    @Published private(set) var auditionRemainingSeconds: Int = 0

    // 队列播完后的无限口味漫游续播开关
    @Published var isAutoplayEnabled: Bool {
        didSet {
            guard isAutoplayEnabled != oldValue else { return }
            UserDefaults.standard.set(isAutoplayEnabled, forKey: Self.autoplayDefaultsKey)
            if isAutoplayEnabled {
                requestAutoplayExtensionIfNeeded()
            }
        }
    }

    // 播放页物理转速黑胶唱机封面模式开关
    @Published var isVinylTurntableMode: Bool {
        didSet {
            guard isVinylTurntableMode != oldValue else { return }
            UserDefaults.standard.set(isVinylTurntableMode, forKey: Self.vinylTurntableDefaultsKey)
        }
    }

    // 播放页热评气氛弹幕浮层开关
    @Published var isDanmakuEnabled: Bool {
        didSet {
            guard isDanmakuEnabled != oldValue else { return }
            UserDefaults.standard.set(isDanmakuEnabled, forKey: Self.danmakuDefaultsKey)
        }
    }

    // 双引擎等功率交叉淡入淡出秒数（零为关闭）
    @Published var crossfadeSeconds: Double {
        didSet {
            let clamped = min(max(crossfadeSeconds, 0), 12)
            if abs(crossfadeSeconds - clamped) > 0.001 {
                crossfadeSeconds = clamped
                return
            }
            guard abs(crossfadeSeconds - oldValue) > 0.001 else { return }
            UserDefaults.standard.set(clamped, forKey: Self.crossfadeDefaultsKey)
            if clamped < 0.5 {
                cancelActiveCrossfade()
            }
        }
    }

    // 实时均方根响度均衡开关
    @Published var isLoudnessNormalizationEnabled: Bool {
        didSet {
            guard isLoudnessNormalizationEnabled != oldValue else { return }
            UserDefaults.standard.set(isLoudnessNormalizationEnabled, forKey: Self.loudnessNormDefaultsKey)
            engine?.setLoudnessNormalizationEnabled(isLoudnessNormalizationEnabled)
        }
    }

    // 原生硬件采样率直通开关，自动将有线声卡锁定至音源原生采样率
    @Published var isBitPerfectSampleRateEnabled: Bool {
        didSet {
            guard isBitPerfectSampleRateEnabled != oldValue else { return }
            UserDefaults.standard.set(isBitPerfectSampleRateEnabled, forKey: Self.bitPerfectSampleRateDefaultsKey)
            if isBitPerfectSampleRateEnabled {
                if activeSourceSampleRateHz >= 8_000 {
                    let targetHz = activeSourceSampleRateHz
                    Task { [weak self] in
                        let outcome = await OutputDeviceMonitor.applyBitPerfectSampleRate(sourceHz: targetHz)
                        guard let self else { return }
                        if outcome.deviceHz > 0, abs(self.activeHardwareSampleRateHz - outcome.deviceHz) > 0.5 {
                            self.activeHardwareSampleRateHz = outcome.deviceHz
                        }
                    }
                }
            } else {
                OutputDeviceMonitor.restoreBaselineSampleRates()
                let restoredHz = OutputDeviceMonitor.currentNominalSampleRate() ?? 0
                if abs(activeHardwareSampleRateHz - restoredHz) > 0.5 {
                    activeHardwareSampleRateHz = restoredHz
                }
            }
        }
    }

    // 睡眠定时器选项与实时剩余倒计时秒数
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

    // 无限漫游拉取后续相似推荐曲目的异步回调
    var onRequestAutoplayTracks: (@MainActor (_ seed: any Playable) async -> [any Playable])?
    // 曲目开播时通知推荐控制器记录播放曝光的回调
    var onTrackStarted: ((_ track: any Playable) -> Void)?

    @Published var volume: Float = 1 {
        didSet {
            guard abs(volume - oldValue) > 0.0005 else { return }
            engine?.volume = volume
            scheduleDebouncedVolumePersist()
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
    private var volumePersistTask: Task<Void, Never>?
    private var snapshotPersistTask: Task<Void, Never>?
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
        guard index + 1 < queue.count else { return false }
        return queue[(index + 1)...].contains { $0.isVideoMedia }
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
            guard let self, abs(self.activeHardwareSampleRateHz - deviceHz) > 0.5 else { return }
            self.activeHardwareSampleRateHz = deviceHz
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

    // MARK: - 状态守卫赋值辅助

    private func setElapsedIfNeeded(_ next: TimeInterval, force: Bool = false) {
        if force || abs(elapsed - next) >= 0.025 {
            elapsed = next
        }
    }

    private func setDurationIfNeeded(_ next: TimeInterval) {
        if (next == 0 && duration != 0) || abs(duration - next) > 0.05 {
            duration = next
        }
    }

    private func setVideoAspectRatioIfNeeded(_ next: CGFloat?) {
        switch (activeVideoAspectRatio, next) {
        case (nil, nil):
            break
        case let (a?, b?) where abs(a - b) <= 0.005:
            break
        default:
            activeVideoAspectRatio = next
        }
    }

    private func setActiveChorusIfNeeded(_ next: (start: TimeInterval, duration: TimeInterval)?) {
        switch (activeChorus, next) {
        case (nil, nil):
            break
        case let (a?, b?) where abs(a.start - b.start) <= 0.01 && abs(a.duration - b.duration) <= 0.01:
            break
        default:
            activeChorus = next
        }
    }

    private func clearAuditionStateIfNeeded() {
        if auditionTrackID != nil { auditionTrackID = nil }
        if auditionWindow != nil { auditionWindow = nil }
        if auditionRemainingSeconds != 0 { auditionRemainingSeconds = 0 }
    }

    private func scheduleDebouncedVolumePersist() {
        volumePersistTask?.cancel()
        volumePersistTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.persist()
        }
    }

    // MARK: - 播放控制入口

    func play(_ track: any Playable, in list: [any Playable]) {
        clearAuditionStateIfNeeded()
        let effectiveList = list.isEmpty ? [track] : list
        source = effectiveList
        queue = effectiveList
        let nextIdx = effectiveList.firstIndex { $0.uniqueId == track.uniqueId } ?? 0
        if index != nextIdx { index = nextIdx }
        if isShuffled { shuffleAhead() }
        startCurrent(autoPlay: true)
    }

    // 在指定曲目行上启动或停止三十秒副歌高潮试听
    func toggleChorusAudition(_ track: any Playable, in list: [any Playable]) {
        if auditionTrackID == track.uniqueId {
            if isPlaying {
                clearAuditionStateIfNeeded()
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
        let remSecs = max(1, Int(ceil(guessedChorus.duration)))
        if auditionRemainingSeconds != remSecs { auditionRemainingSeconds = remSecs }

        let effectiveList = list.isEmpty ? [track] : list
        source = effectiveList
        queue = effectiveList
        let nextIdx = effectiveList.firstIndex { $0.uniqueId == track.uniqueId } ?? 0
        if index != nextIdx { index = nextIdx }
        startCurrent(autoPlay: true, initialPosition: guessedChorus.start)
    }

    func promoteAuditionToFullPlay() {
        clearAuditionStateIfNeeded()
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
            if let held {
                let nextIdx = queue.firstIndex { $0.uniqueId == held } ?? index
                if index != nextIdx { index = nextIdx }
            }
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
            setElapsedIfNeeded(engine.currentTime, force: true)
        } else {
            engine?.pause()
        }
        lastSampledElapsed = elapsed
        lastSampledDate = .now
        if isPlaying { isPlaying = false }
        if isBuffering { isBuffering = false }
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
        if playbackProblem != nil { playbackProblem = nil }
        heldOutputDevice = OutputDeviceMonitor.current()
        engine?.volume = volume
        engine?.play()
        setElapsedIfNeeded(engine?.currentTime ?? elapsed, force: true)
        lastSampledElapsed = elapsed
        lastSampledDate = .now
        isPlaying = true
        armTicker()
        publishNowPlaying(elapsed: elapsed)
    }

    func retry() {
        if playbackProblem != nil { playbackProblem = nil }
        startCurrent(autoPlay: true, initialPosition: elapsed)
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
            startCurrent(autoPlay: true)
        } else if repeatMode != .off {
            if index != 0 { index = 0 }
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
                    if self.index != priorCount { self.index = priorCount }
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

    // 无缝替换待播队列后续项且不打断当前正在播放的曲目
    func replaceUpcomingQueue(with newTracks: [any Playable]) {
        guard !newTracks.isEmpty else { return }
        guard let active = current, queue.indices.contains(index) else {
            source = newTracks
            queue = newTracks
            if index != 0 { index = 0 }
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
        if sleepTimerOption != option { sleepTimerOption = option }

        guard let durationSecs = option.durationSeconds else {
            sleepTimerDeadline = nil
            if sleepTimerRemainingSeconds != nil { sleepTimerRemainingSeconds = nil }
            return
        }

        let deadline = Date().addingTimeInterval(TimeInterval(durationSecs))
        sleepTimerDeadline = deadline
        if sleepTimerRemainingSeconds != durationSecs { sleepTimerRemainingSeconds = durationSecs }

        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tickSleepTimer()
            }
        }
        timer.tolerance = 0.15
        sleepTimerTicker = timer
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
        } else if sleepTimerRemainingSeconds != remaining {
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
            let lastIdx = max(queue.count - 1, 0)
            if index != lastIdx { index = lastIdx }
            startCurrent(autoPlay: true)
        } else {
            seek(to: 0)
        }
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, max(duration, time)))
        setElapsedIfNeeded(clamped, force: true)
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

    // 为高帧率逐字歌词与桌面歌词外推亚毫秒平滑播放时间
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

        var neededIDs = snap.queue
        neededIDs.append(contentsOf: snap.source)
        let rows = library.store.tracks(uniqueIds: neededIDs)
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.uniqueId, $0) })
        let restoredQueue = snap.queue.compactMap { byID[$0] }
        guard !restoredQueue.isEmpty else { return }

        let restoredSource = snap.source.compactMap { byID[$0] }
        source = restoredSource.isEmpty ? restoredQueue : restoredSource
        queue = restoredQueue
        let nextIdx = min(max(snap.currentIndex, 0), restoredQueue.count - 1)
        if index != nextIdx { index = nextIdx }
        if isShuffled != snap.isShuffled { isShuffled = snap.isShuffled }
        if repeatMode != snap.repeatMode { repeatMode = snap.repeatMode }
        if abs(volume - snap.volume) > 0.001 { volume = snap.volume }
        let targetProgress = snap.progress
        startCurrent(autoPlay: false, initialPosition: targetProgress)
    }

    func stop() {
        volumePersistTask?.cancel()
        volumePersistTask = nil
        snapshotPersistTask?.cancel()
        snapshotPersistTask = nil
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
        if activeVideoPlayer != nil { activeVideoPlayer = nil }
        if activeVideoAspectRatio != nil { activeVideoAspectRatio = nil }
        if activeSourceSampleRateHz != 0 { activeSourceSampleRateHz = 0 }
        if activeSourceBitDepth != 0 { activeSourceBitDepth = 0 }
        if activeChorus != nil { activeChorus = nil }
        if current != nil { current = nil }
        if !queue.isEmpty { queue = [] }
        source = []
        if index != 0 { index = 0 }
        if isPlaying { isPlaying = false }
        if isFetchingFile { isFetchingFile = false }
        if isBuffering { isBuffering = false }
        setElapsedIfNeeded(0, force: true)
        setDurationIfNeeded(0)
        if activeQuality != nil { activeQuality = nil }
        if activeBitrateKbps != 0 { activeBitrateKbps = 0 }
        if !activeCodecName.isEmpty { activeCodecName = "" }
        if activeStreamBytes != 0 { activeStreamBytes = 0 }
        heldOutputDevice = nil
        PlaybackPersistence.clear()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - 内部流解析与播放生命周期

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
        if activeVideoPlayer != nil { activeVideoPlayer = nil }
        setVideoAspectRatioIfNeeded(track.metadataVideoAspect ?? (track.isVideoMedia ? (16.0 / 9.0) : nil))
        setActiveChorusIfNeeded(track.chorusSegment)
        crossfadeTriggeredTrackID = nil

        let isTrackTransition = (current?.uniqueId != track.uniqueId)
        if isTrackTransition, track.isVideoMedia {
            let nextPref = !isPureAudioVideoMode
            if prefersVideoDisplay != nextPref { prefersVideoDisplay = nextPref }
        }
        current = track
        pendingSeekDuringLoad = initialPosition > 0 ? initialPosition : nil
        setElapsedIfNeeded(initialPosition, force: true)
        lastSampledElapsed = initialPosition
        lastSampledDate = .now
        setDurationIfNeeded(Double(track.duration ?? 0))
        if playbackProblem != nil { playbackProblem = nil }
        if !isFetchingFile { isFetchingFile = true }
        if isBuffering != autoPlay { isBuffering = autoPlay }
        if isPlaying != autoPlay { isPlaying = autoPlay }

        onTrackStarted?(track)
        requestAutoplayExtensionIfNeeded()
        Lyrics.shared.load(track)
        // 预热队列接下来三首歌曲的高清封面以保证切歌首帧瞬时呈现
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

            // 本地导入音频直接挂载本地播放引擎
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

            // 解析并解密汽水云端加密音频或视频流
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
                        self.setVideoAspectRatioIfNeeded(updatedAspect)
                    }
                    if let updatedChorus = updatedTrack.chorusSegment {
                        self.setActiveChorusIfNeeded(updatedChorus)
                        if self.auditionTrackID == targetID {
                            let audLen = min(30.0, max(8.0, updatedChorus.duration))
                            self.auditionWindow = (start: updatedChorus.start, duration: audLen)
                            let nextRem = Int(ceil(audLen))
                            if self.auditionRemainingSeconds != nextRem {
                                self.auditionRemainingSeconds = nextRem
                            }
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

                // 后台异步上报云端最近播放记录
                Task(priority: .utility) {
                    await Self.reportRecentlyPlayedOffMain(trackID: targetID, mediaType: targetMediaType)
                }
            } catch {
                guard !Task.isCancelled, self.current?.uniqueId == targetID else { return }
                // 在线解析失败时自动回退至本地离线缓存文件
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
                if self.isFetchingFile { self.isFetchingFile = false }
                if self.isBuffering { self.isBuffering = false }
                if self.isPlaying { self.isPlaying = false }
                let problem = PlaybackProblem(
                    message: error.localizedDescription,
                    symbol: "wifi.exclamationmark"
                )
                if self.playbackProblem != problem { self.playbackProblem = problem }
            }
        }
    }

    private nonisolated static func reportRecentlyPlayedOffMain(trackID: String, mediaType: String) async {
        try? await QipaoAccountService().appendRecentlyPlayed(
            trackID: trackID,
            mediaType: mediaType
        )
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
            setDurationIfNeeded(loadedDur)
            if initialPosition > 0, (loadedDur <= 0 || initialPosition < loadedDur) {
                streamEngine.currentTime = initialPosition
            }
            engine = streamEngine
            if activeVideoPlayer !== streamEngine.videoPlayer {
                activeVideoPlayer = streamEngine.videoPlayer
            }
            if let exactAspect = streamEngine.videoAspectRatio {
                setVideoAspectRatioIfNeeded(exactAspect)
            }
            if autoPlay {
                heldOutputDevice = OutputDeviceMonitor.current()
                streamEngine.play()
                setElapsedIfNeeded(initialPosition > 0 ? initialPosition : streamEngine.currentTime, force: true)
                lastSampledElapsed = elapsed
                lastSampledDate = .now
                if isFetchingFile { isFetchingFile = false }
                if isBuffering { isBuffering = false }
                if !isPlaying { isPlaying = true }
                library.notePlayed(track)
                armTicker()
            } else {
                setElapsedIfNeeded(initialPosition > 0 ? initialPosition : streamEngine.currentTime, force: true)
                lastSampledElapsed = elapsed
                lastSampledDate = .now
                if isFetchingFile { isFetchingFile = false }
                if isBuffering { isBuffering = false }
                if isPlaying { isPlaying = false }
            }
            publishNowPlaying(elapsed: elapsed)
            persist()
            prefetchNextTrackIfNeeded()
            return
        }

        // 字节区间流不可用时自动下载完整文件后本地播放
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
        if isFetchingFile { isFetchingFile = false }
        if isBuffering { isBuffering = false }
        if isPlaying { isPlaying = false }
        let problem = PlaybackProblem(
            message: tr("无法打开视频媒体流"),
            symbol: "film.stack"
        )
        if playbackProblem != problem { playbackProblem = problem }
    }

    private func mountLocalEngine(
        path: String,
        for track: any Playable,
        preferAVPlayer: Bool,
        enableStereoSpatialization: Bool = false,
        autoPlay: Bool,
        initialPosition: TimeInterval
    ) async {
        // 挂载音频引擎前在后台单次探测容器并预锁定外置声卡采样率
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
            if isFetchingFile { isFetchingFile = false }
            if isBuffering { isBuffering = false }
            if isPlaying { isPlaying = false }
            let problem = PlaybackProblem(
                message: tr("无法打开解密后的媒体流"),
                symbol: "waveform.slash"
            )
            if playbackProblem != problem { playbackProblem = problem }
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
            if activeQuality != nil { activeQuality = nil }
            let extCodec = URL(fileURLWithPath: path).pathExtension.uppercased()
            if activeCodecName != extCodec { activeCodecName = extCodec }
            let fSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? track.size
            if activeStreamBytes != fSize { activeStreamBytes = fSize }
            if loaded.duration > 0, fSize > 0 {
                let kbps = Int((Double(fSize) * 8.0 / loaded.duration / 1000.0).rounded())
                if activeBitrateKbps != kbps { activeBitrateKbps = kbps }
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
        setDurationIfNeeded(loadedDur)
        if effectiveStart > 0, effectiveStart < loaded.duration, !(loaded is TunedAudioSongEngine) {
            loaded.currentTime = effectiveStart
        }

        engine = loaded
        if activeVideoPlayer !== loaded.videoPlayer {
            activeVideoPlayer = loaded.videoPlayer
        }
        if let exactAspect = loaded.videoAspectRatio {
            setVideoAspectRatioIfNeeded(exactAspect)
        } else if loaded.videoPlayer == nil {
            setVideoAspectRatioIfNeeded(nil)
        }

        if autoPlay {
            heldOutputDevice = OutputDeviceMonitor.current()
            loaded.play()
            setElapsedIfNeeded(loaded.currentTime, force: true)
            lastSampledElapsed = elapsed
            lastSampledDate = .now
            if isFetchingFile { isFetchingFile = false }
            if isBuffering { isBuffering = false }
            if !isPlaying { isPlaying = true }
            library.notePlayed(track)
            armTicker()
        } else {
            setElapsedIfNeeded(loaded.currentTime, force: true)
            lastSampledElapsed = elapsed
            lastSampledDate = .now
            if isFetchingFile { isFetchingFile = false }
            if isBuffering { isBuffering = false }
            if isPlaying { isPlaying = false }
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
        let timer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        timer.tolerance = 0.04
        ticker = timer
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
        let nextElapsed = engine.currentTime
        lastSampledElapsed = nextElapsed
        lastSampledDate = .now
        setElapsedIfNeeded(nextElapsed)
        if engine.duration > 0 {
            setDurationIfNeeded(engine.duration)
        }
        let waitingNow = engine.isWaitingForData
        if isBuffering != waitingNow {
            isBuffering = waitingNow
        }
        if let audID = auditionTrackID {
            if current?.uniqueId != audID {
                clearAuditionStateIfNeeded()
            } else if let win = auditionWindow {
                let end = win.start + win.duration
                let rem = max(0, Int(ceil(end - nextElapsed)))
                if auditionRemainingSeconds != rem {
                    auditionRemainingSeconds = rem
                }
                if isPlaying, nextElapsed >= end {
                    clearAuditionStateIfNeeded()
                    pause()
                    return
                }
            }
        }
        if isPlaying, isChorusPreviewMode, repeatMode != .one,
           let chorus = effectiveChorus,
           nextElapsed >= chorus.start + chorus.duration {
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
            let remaining = duration - nextElapsed
            if remaining <= crossfadeSeconds, remaining > 0.25 {
                crossfadeTriggeredTrackID = curID
                advanceWithCrossfade(fadeDuration: min(crossfadeSeconds, remaining))
                return
            }
        }
        if activeVideoPlayer != nil, let exactAspect = engine.videoAspectRatio {
            setVideoAspectRatioIfNeeded(exactAspect)
        }
        let sec = Int(nextElapsed)
        if sec != lastPersistedSecond {
            if lastPersistedSecond >= 0, isPlaying {
                library.recordListenSeconds(1)
            }
            lastPersistedSecond = sec
            // 连续播放每十五秒保存一次进度快照，避免每秒跨进程与磁盘写入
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
        // 延迟一点五秒以低优先级后台预取下一首曲目，避免与当前开播和动画争抢带宽
        prefetchTask = Task(priority: .utility) {
            await Self.prefetchUpcomingStreamOffMain(
                upcomingID: upcomingID,
                mediaType: mediaType,
                quality: quality
            )
        }
    }

    private nonisolated static func prefetchUpcomingStreamOffMain(
        upcomingID: String,
        mediaType: String,
        quality: QipaoAudioQuality
    ) async {
        try? await Task.sleep(for: .milliseconds(1500))
        guard !Task.isCancelled else { return }
        _ = try? await QipaoAudioResolverService.shared.resolvePlayback(
            trackID: upcomingID,
            mediaType: mediaType,
            preferredQuality: quality,
            persistToDownloads: false
        )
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
            if index != found { index = found }
        } else {
            let clamped = min(index, max(order.count - 1, 0))
            if index != clamped { index = clamped }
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

    // 在非隔离上下文构造系统媒体中心封面对象，规避后台渲染队列线程断言
    nonisolated private static func makeNowPlayingArtwork(
        cgImage: CGImage,
        size: CGSize
    ) -> MPMediaItemArtwork {
        let safeSize = CGSize(width: max(size.width, 64), height: max(size.height, 64))
        return MPMediaItemArtwork(boundsSize: safeSize) { _ in
            NSImage(cgImage: cgImage, size: safeSize)
        }
    }

    // 在非隔离上下文注册系统远程媒体控制命令回调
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
        // 将持久化队列裁剪至当前播放点附近的 300 首窗口，避免数千首红心队列反复主线程 JSON 序列化
        let maxPersisted = 300
        let safeIdx = min(max(index, 0), queue.count - 1)
        let windowStart: Int
        let windowEnd: Int
        if queue.count <= maxPersisted {
            windowStart = 0
            windowEnd = queue.count
        } else {
            let lead = 60
            let rawStart = max(0, safeIdx - lead)
            windowEnd = min(queue.count, rawStart + maxPersisted)
            windowStart = max(0, windowEnd - maxPersisted)
        }
        let persistedQueueIDs = queue[windowStart..<windowEnd].map(\.uniqueId)
        let rebasedIndex = safeIdx - windowStart

        let persistedSourceIDs: [String]
        if source.count <= maxPersisted {
            persistedSourceIDs = source.map(\.uniqueId)
        } else if let curID = queue[safeIdx].uniqueId as String?,
                  let srcIdx = source.firstIndex(where: { $0.uniqueId == curID }) {
            let rawStart = max(0, srcIdx - 60)
            let srcEnd = min(source.count, rawStart + maxPersisted)
            let srcStart = max(0, srcEnd - maxPersisted)
            persistedSourceIDs = source[srcStart..<srcEnd].map(\.uniqueId)
        } else {
            persistedSourceIDs = source.prefix(maxPersisted).map(\.uniqueId)
        }

        let snap = PlaybackSnapshot(
            queue: persistedQueueIDs,
            source: persistedSourceIDs,
            currentIndex: rebasedIndex,
            progress: elapsed,
            isShuffled: isShuffled,
            repeatMode: repeatMode,
            volume: volume
        )
        snapshotPersistTask?.cancel()
        snapshotPersistTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            PlaybackPersistence.saveAsync(snap)
        }
    }
}

private final class WeakPlayerBox: @unchecked Sendable {
    weak var player: Player?
    init(_ player: Player) {
        self.player = player
    }
}

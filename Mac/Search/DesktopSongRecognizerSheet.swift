import AVFoundation
import CoreMedia
import os
import QipaoCore
import ScreenCaptureKit
import ShazamKit
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - 识曲历史记录条目

struct RecognizedSongRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String { "\(title.lowercased())|\(artist.lowercased())" }
    let title: String
    let artist: String
    let artworkURLString: String?
    let matchedTrack: QipaoTrack?
    let recognizedAt: Date
}

// MARK: - 独立声纹电平观测器与采样节流器

@MainActor
@Observable
final class SonicPulseMeter {
    var level: Double = 0

    func update(_ next: Double) {
        if abs(level - next) >= 0.008 {
            level = next
        }
    }
}

private final class AudioMeterThrottleGate: @unchecked Sendable {
    private var lock = os_unfair_lock_s()
    private var lastTime: TimeInterval = 0
    private var lastLevel: Double = -1

    func shouldPublish(rms: Double, minInterval: TimeInterval = 1.0 / 24.0) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        guard now - lastTime >= minInterval, abs(rms - lastLevel) >= 0.012 else {
            return false
        }
        lastTime = now
        lastLevel = rms
        return true
    }
}

// MARK: - 系统内录与麦克风听歌识曲控制器

@MainActor
@Observable
final class DesktopSongRecognizerController: NSObject {
    enum CaptureSource: String, CaseIterable, Identifiable {
        case systemAudio
        case microphone

        var id: String { rawValue }

        var title: String {
            switch self {
            case .systemAudio: tr("系统内录")
            case .microphone: tr("麦克风")
            }
        }

        var symbol: String {
            switch self {
            case .systemAudio: "macwindow.badge.plus"
            case .microphone: "mic.fill"
            }
        }
    }

    enum Phase: Equatable {
        case idle
        case listening
        case matched(RecognizedSongRecord)
        case noMatch
        case failed(String)
    }

    var source: CaptureSource = .systemAudio
    var phase: Phase = .idle
    let meter = SonicPulseMeter()
    var history: [RecognizedSongRecord] = []

    private static let historyDefaultsKey = "qipao.shazam.history"

    private var shazamSession: SHSession?
    private var shazamDelegate: ShazamSessionDelegateProxy?
    private var audioEngine: AVAudioEngine?
    private var scStream: SCStream?
    private var scOutputAdapter: SystemAudioStreamAdapter?
    private var timeoutTask: Task<Void, Never>?
    private weak var catalogRef: QipaoCatalogController?

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.historyDefaultsKey),
           let saved = try? JSONDecoder().decode([RecognizedSongRecord].self, from: data) {
            self.history = saved
        }
    }

    func startListening(catalog: QipaoCatalogController) {
        stopListening(resetPhase: false)
        self.catalogRef = catalog
        phase = .listening
        meter.update(0.08)

        let session = SHSession()
        let delegateProxy = ShazamSessionDelegateProxy { [weak self] item in
            Task { @MainActor [weak self] in
                await self?.handleMatchedItem(item)
            }
        } onError: { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.phase == .listening else { return }
                self.stopListening(resetPhase: false)
                self.phase = .noMatch
            }
        }
        self.shazamDelegate = delegateProxy
        session.delegate = delegateProxy
        self.shazamSession = session

        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(16))
            guard !Task.isCancelled, let self, self.phase == .listening else { return }
            self.stopListening(resetPhase: false)
            self.phase = .noMatch
        }

        switch source {
        case .systemAudio:
            Task { await startSystemAudioCapture(into: session) }
        case .microphone:
            Task { await startMicrophoneCapture(into: session) }
        }
    }

    func stopListening(resetPhase: Bool = true) {
        timeoutTask?.cancel()
        timeoutTask = nil

        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }

        if let stream = scStream {
            Task { try? await stream.stopCapture() }
            scStream = nil
            scOutputAdapter = nil
        }

        shazamSession = nil
        shazamDelegate = nil
        meter.update(0)
        if resetPhase {
            phase = .idle
        }
    }

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: Self.historyDefaultsKey)
    }

    // MARK: - 音频采集与特征匹配管线

    private func startSystemAudioCapture(into session: SHSession) async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first else {
                stopListening(resetPhase: false)
                phase = .failed("无法捕获系统音频，请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中开启权限。")
                return
            }
            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48_000
            config.channelCount = 2
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

            let gate = AudioMeterThrottleGate()
            let adapter = SystemAudioStreamAdapter(shazamSession: session) { [weak self] rms in
                guard gate.shouldPublish(rms: rms) else { return }
                Task { @MainActor [weak self] in
                    self?.meter.update(rms)
                }
            }
            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            try stream.addStreamOutput(adapter, type: .audio, sampleHandlerQueue: adapter.audioQueue)
            try await stream.startCapture()

            self.scOutputAdapter = adapter
            self.scStream = stream
        } catch {
            stopListening(resetPhase: false)
            phase = .failed("无法捕获系统音频，请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中开启权限。")
        }
    }

    private func startMicrophoneCapture(into session: SHSession) async {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else {
            stopListening(resetPhase: false)
            phase = .failed("未获得麦克风权限，请在系统设置中允许访问麦克风，或切换至「系统内录」模式。")
            return
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            stopListening(resetPhase: false)
            phase = .failed("未获得麦克风权限，请在系统设置中允许访问麦克风，或切换至「系统内录」模式。")
            return
        }

        nonisolated(unsafe) let shazamRef = session
        let gate = AudioMeterThrottleGate()
        input.installTap(onBus: 0, bufferSize: 2_048, format: format) { [weak self] buffer, audioTime in
            shazamRef.matchStreamingBuffer(buffer, at: audioTime)
            let rms = Self.computeBufferRMS(buffer)
            guard gate.shouldPublish(rms: rms) else { return }
            Task { @MainActor [weak self] in
                self?.meter.update(rms)
            }
        }

        do {
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
        } catch {
            stopListening(resetPhase: false)
            phase = .failed("未获得麦克风权限，请在系统设置中允许访问麦克风，或切换至「系统内录」模式。")
        }
    }

    private func handleMatchedItem(_ item: SHMediaItem) async {
        guard phase == .listening else { return }
        stopListening(resetPhase: false)

        let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (item.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            phase = .noMatch
            return
        }

        var matchedQipaoTrack: QipaoTrack?
        if let catalog = catalogRef {
            let query = artist.isEmpty ? title : "\(title) \(artist)"
            let candidates = (try? await catalog.searchService.search(query: query, type: .track))?.tracks ?? []
            matchedQipaoTrack = candidates.first(where: { !$0.isVideoMedia }) ?? candidates.first
        }

        let record = RecognizedSongRecord(
            title: title,
            artist: artist,
            artworkURLString: item.artworkURL?.absoluteString,
            matchedTrack: matchedQipaoTrack,
            recognizedAt: Date()
        )
        phase = .matched(record)

        history.removeAll { $0.id == record.id }
        history.insert(record, at: 0)
        if history.count > 20 {
            history = Array(history.prefix(20))
        }
        if let encoded = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(encoded, forKey: Self.historyDefaultsKey)
        }
    }

    nonisolated fileprivate static func computeBufferRMS(_ buffer: AVAudioPCMBuffer) -> Double {
        let n = Int(buffer.frameLength)
        guard n > 0, let ch = buffer.floatChannelData else { return 0.08 }
        let ptr = ch[0]
        var sum: Double = 0
        let step = max(1, n / 256)
        var count = 0
        var idx = 0
        while idx < n {
            let s = Double(ptr[idx])
            sum += s * s
            count += 1
            idx += step
        }
        let rms = sqrt(sum / Double(max(count, 1)))
        return min(max(rms * 6.5, 0.06), 1.0)
    }
}

private final class ShazamSessionDelegateProxy: NSObject, SHSessionDelegate, @unchecked Sendable {
    let onMatch: @Sendable (SHMediaItem) -> Void
    let onError: @Sendable (Error) -> Void

    init(
        onMatch: @escaping @Sendable (SHMediaItem) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        self.onMatch = onMatch
        self.onError = onError
    }

    func session(_ session: SHSession, didFind match: SHMatch) {
        if let first = match.mediaItems.first {
            onMatch(first)
        }
    }

    func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: (any Error)?) {
        if let error {
            onError(error)
        }
    }
}

private final class SystemAudioStreamAdapter: NSObject, SCStreamOutput, @unchecked Sendable {
    let audioQueue = DispatchQueue(label: "local.qipao.shazamSystemAudio", qos: .userInteractive)
    private let shazamSession: SHSession
    private let onLevel: @Sendable (Double) -> Void

    init(shazamSession: SHSession, onLevel: @escaping @Sendable (Double) -> Void) {
        self.shazamSession = shazamSession
        self.onLevel = onLevel
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .audio,
              CMSampleBufferIsValid(sampleBuffer),
              let desc = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            return
        }
        let avFormat = AVAudioFormat(cmAudioFormatDescription: desc)
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frames > 0,
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: avFormat, frameCapacity: frames) else {
            return
        }
        pcmBuffer.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frames),
            into: pcmBuffer.mutableAudioBufferList
        )
        guard status == noErr else { return }

        shazamSession.matchStreamingBuffer(pcmBuffer, at: nil)
        let rms = DesktopSongRecognizerController.computeBufferRMS(pcmBuffer)
        onLevel(rms)
    }
}

// MARK: - 听歌识曲声波脉冲弹窗视图

struct DesktopSongRecognizerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    @State private var controller = DesktopSongRecognizerController()

    var body: some View {
        let _ = AppLocalization.shared.language

        ZStack {
            RadialGradient(
                colors: [
                    MusicTint.accent.opacity(controller.phase == .listening ? 0.13 : 0.05),
                    Color.clear
                ],
                center: .center,
                startRadius: 24,
                endRadius: 280
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // 顶部标题与音源切换栏
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("听歌识曲"))
                            .font(.system(size: 18.5, weight: .bold))

                        Text(tr("播放识别到的音乐（支持抖音、网页、视频背景音乐）即可在数秒内匹配无损音源"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Picker("", selection: Binding(
                        get: { controller.source },
                        set: { next in
                            controller.source = next
                            if controller.phase == .listening {
                                controller.startListening(catalog: catalog)
                            }
                        }
                    )) {
                        ForEach(DesktopSongRecognizerController.CaptureSource.allCases) { mode in
                            Label(mode.title, systemImage: mode.symbol).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 196)

                    Button {
                        controller.stopListening()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 28))
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 14)

                Divider().opacity(0.5)

                // 中央识曲状态舞台
                stageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.08), value: controller.phase)

                if !controller.history.isEmpty {
                    Divider().opacity(0.45)
                    recentRecognizedStrip
                }
            }
        }
        .frame(width: 590, height: 492)
        .onAppear {
            controller.startListening(catalog: catalog)
        }
        .onDisappear {
            controller.stopListening()
        }
    }

    @ViewBuilder
    private var stageContent: some View {
        switch controller.phase {
        case .idle, .listening:
            let isListening = controller.phase == .listening

            VStack(spacing: 22) {
                ZStack {
                    if isListening {
                        SonicPulseRingsView(meter: controller.meter, reduceMotion: reduceMotion)
                    }

                    Button {
                        if isListening {
                            controller.stopListening()
                        } else {
                            controller.startListening(catalog: catalog)
                        }
                    } label: {
                        Image(systemName: isListening ? "waveform" : "mic.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(MusicTint.onAccent)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .symbolEffect(.variableColor.iterative, isActive: isListening && !reduceMotion)
                    }
                    .buttonStyle(
                        SurfaceGlassCircleButtonStyle(
                            size: 94,
                            tint: MusicTint.accent,
                            prominent: true
                        )
                    )
                    .shadow(color: MusicTint.accent.opacity(isListening ? 0.38 : 0.20), radius: 22, y: 8)
                }
                .frame(width: 224, height: 224)

                VStack(spacing: 10) {
                    Text(
                        isListening
                            ? tr(controller.source == .systemAudio ? "正在聆听系统播放的音乐…" : "正在通过麦克风聆听周围音乐…")
                            : tr("轻点开启听歌识曲")
                    )
                    .font(.system(size: 15, weight: .semibold))

                    if isListening {
                        Button {
                            controller.stopListening()
                        } label: {
                            Label(tr("停止聆听"), systemImage: "stop.fill")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 5.5, minHeight: 28))
                    }
                }
            }

        case let .matched(record):
            VStack(spacing: 18) {
                HStack(spacing: 20) {
                    Group {
                        if let track = record.matchedTrack {
                            DesktopArtworkView(track: track, side: 104, cornerRadius: 14)
                        } else if let urlStr = record.artworkURLString, let url = URL(string: urlStr) {
                            DesktopArtworkView(url: url, side: 104, cornerRadius: 14)
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        }
                    }
                    .frame(width: 104, height: 104)
                    .shadow(color: .black.opacity(0.24), radius: 14, y: 6)

                    VStack(alignment: .leading, spacing: 7) {
                        if record.matchedTrack != nil {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tr("已在曲库找到无损音源"))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(QipaoBrandTokens.sodaMint)
                        }

                        Text(record.matchedTrack?.name ?? record.title)
                            .font(.system(size: 20, weight: .bold))
                            .lineLimit(2)

                        Text(record.matchedTrack?.artistDisplayName ?? record.artist)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        SurfaceGlassContainer(spacing: 10) {
                            HStack(spacing: 10) {
                                if let track = record.matchedTrack {
                                    RecognizerPlayMatchedButton(track: track) {
                                        dismiss()
                                    }

                                    let liked = library.isFavorite(track.id)
                                    Button {
                                        library.upsertQipaoTracks([track])
                                        library.toggleFavorite(track)
                                    } label: {
                                        Image(systemName: liked ? "heart.fill" : "heart")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(liked ? MusicTint.accent : .primary)
                                            .symbolEffect(.bounce.up.byLayer, options: .speed(1.3), value: liked)
                                    }
                                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 34))
                                }

                                Button {
                                    controller.startListening(catalog: catalog)
                                } label: {
                                    Label(tr("重新识曲"), systemImage: "arrow.clockwise")
                                        .font(.system(size: 12.5, weight: .medium))
                                }
                                .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 13, verticalPadding: 6, minHeight: 34))
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20)
                .frame(maxWidth: 496, alignment: .leading)
                .surfaceLiquidGlass(
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous),
                    shadowRadius: 16,
                    shadowY: 7
                )
            }
            .padding(.horizontal, 24)

        case .noMatch:
            VStack(spacing: 15) {
                Image(systemName: "waveform.badge.exclamationmark")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(.secondary)

                Text(tr("暂未匹配到结果，请靠近音源或确认正在播放音乐后重试"))
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Button {
                    controller.startListening(catalog: catalog)
                } label: {
                    Label(tr("重新识曲"), systemImage: "waveform")
                }
                .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 132, height: 38, usesAccentFill: true))
            }

        case let .failed(msg):
            VStack(spacing: 15) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)

                Text(tr(msg))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Button {
                    controller.startListening(catalog: catalog)
                } label: {
                    Label(tr("重试"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 120, height: 38, usesAccentFill: true))
            }
        }
    }

    private var recentRecognizedStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("识曲历史"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    controller.clearHistory()
                } label: {
                    Text(tr("清空"))
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 9, verticalPadding: 3))
            }

            SurfaceGlassContainer(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(controller.history.prefix(8)) { item in
                            RecognizerHistoryCardButton(item: item) {
                                dismiss()
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }
}

// MARK: - 独立播放触发叶子按钮（避免识曲主视图订阅播放器时钟）

private struct RecognizerPlayMatchedButton: View {
    let track: QipaoTrack
    let onPlayed: () -> Void

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    var body: some View {
        Button {
            library.upsertQipaoTracks([track])
            player.play(track, in: [track])
            onPlayed()
        } label: {
            Label(tr("立即播放"), systemImage: "play.fill")
        }
        .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 118, height: 34))
    }
}

private struct RecognizerHistoryCardButton: View {
    let item: RecognizedSongRecord
    let onPlayed: () -> Void

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    var body: some View {
        Button {
            if let track = item.matchedTrack {
                library.upsertQipaoTracks([track])
                player.play(track, in: [track])
                onPlayed()
            }
        } label: {
            HStack(spacing: 8) {
                if let track = item.matchedTrack {
                    DesktopArtworkView(track: track, side: 34, cornerRadius: 6)
                        .frame(width: 34, height: 34)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 34, height: 34)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(item.artist)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .frame(width: 182, alignment: .leading)
            .surfaceLiquidGlass(
                in: RoundedRectangle(cornerRadius: 11, style: .continuous),
                interactive: true,
                shadowRadius: 4,
                shadowY: 2
            )
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 11, showsHoverSurface: false))
    }
}

// MARK: - 独立声纹脉冲圆环叶子视图

private struct SonicPulseRingsView: View {
    let meter: SonicPulseMeter
    let reduceMotion: Bool

    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        let level = CGFloat(meter.level)
        let isPaused = reduceMotion || !appearsActive

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = reduceMotion ? 0.5 : context.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { ring in
                    let phase = (t * 0.55 + Double(ring) * 0.33).truncatingRemainder(dividingBy: 1.0)
                    let baseDiameter = 98.0 + CGFloat(phase) * 114.0 + level * 26.0
                    let alpha = (1.0 - phase) * 0.36

                    Circle()
                        .strokeBorder(MusicTint.accent.opacity(alpha), lineWidth: 1.4)
                        .frame(width: baseDiameter, height: baseDiameter)
                }

                Circle()
                    .fill(MusicTint.accent.opacity(0.14))
                    .frame(width: 116 + level * 42, height: 116 + level * 42)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: level)
            }
        }
    }
}

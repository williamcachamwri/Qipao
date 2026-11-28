import AVFoundation
import CoreMedia
import QishuiCore
import ScreenCaptureKit
import ShazamKit
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - Persisted Recognition History Entry

struct RecognizedSongRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String { "\(title.lowercased())|\(artist.lowercased())" }
    let title: String
    let artist: String
    let artworkURLString: String?
    let matchedTrack: QishuiTrack?
    let recognizedAt: Date
}

// MARK: - Native ShazamKit + ScreenCaptureKit / Microphone Recognizer Controller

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
    var liveLevel: Double = 0
    var history: [RecognizedSongRecord] = []

    private static let historyDefaultsKey = "qishui.shazam.history"

    private var shazamSession: SHSession?
    private var shazamDelegate: ShazamSessionDelegateProxy?
    private var audioEngine: AVAudioEngine?
    private var scStream: SCStream?
    private var scOutputAdapter: SystemAudioStreamAdapter?
    private var timeoutTask: Task<Void, Never>?
    private weak var catalogRef: QishuiCatalogController?

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.historyDefaultsKey),
           let saved = try? JSONDecoder().decode([RecognizedSongRecord].self, from: data) {
            self.history = saved
        }
    }

    func startListening(catalog: QishuiCatalogController) {
        stopListening(resetPhase: false)
        self.catalogRef = catalog
        phase = .listening
        liveLevel = 0.08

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
        liveLevel = 0
        if resetPhase {
            phase = .idle
        }
    }

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: Self.historyDefaultsKey)
    }

    // MARK: - Capture Pipelines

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

            let adapter = SystemAudioStreamAdapter(shazamSession: session) { [weak self] rms in
                Task { @MainActor [weak self] in
                    self?.liveLevel = rms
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
        input.installTap(onBus: 0, bufferSize: 2_048, format: format) { [weak self] buffer, audioTime in
            shazamRef.matchStreamingBuffer(buffer, at: audioTime)
            let rms = Self.computeBufferRMS(buffer)
            Task { @MainActor [weak self] in
                self?.liveLevel = rms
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

        var matchedQishuiTrack: QishuiTrack?
        if let catalog = catalogRef {
            let query = artist.isEmpty ? title : "\(title) \(artist)"
            let candidates = (try? await catalog.searchService.search(query: query, type: .track))?.tracks ?? []
            matchedQishuiTrack = candidates.first(where: { !$0.isVideoMedia }) ?? candidates.first
        }

        let record = RecognizedSongRecord(
            title: title,
            artist: artist,
            artworkURLString: item.artworkURL?.absoluteString,
            matchedTrack: matchedQishuiTrack,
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

private enum ShazamAssocKeys {
    nonisolated(unsafe) static var delegateKey: UInt8 = 0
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
    let audioQueue = DispatchQueue(label: "local.qishuimac.shazamSystemAudio", qos: .userInteractive)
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

// MARK: - Native Song Recognizer Sheet (`听歌识曲`)

struct DesktopSongRecognizerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player

    @State private var controller = DesktopSongRecognizerController()

    var body: some View {
        let _ = AppLocalization.shared.language

        VStack(spacing: 0) {
            // Header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("听歌识曲"))
                        .font(.system(size: 18, weight: .semibold))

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
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.06), in: .circle)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().opacity(0.55)

            // Center Recognition Stage
            stageContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !controller.history.isEmpty {
                Divider().opacity(0.5)
                recentRecognizedStrip
            }
        }
        .frame(width: 580, height: 480)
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
            let pulse = CGFloat(controller.liveLevel)

            VStack(spacing: 22) {
                ZStack {
                    if isListening {
                        Circle()
                            .strokeBorder(MusicTint.accent.opacity(0.18), lineWidth: 1.5)
                            .frame(width: 148 + pulse * 54, height: 148 + pulse * 54)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: pulse)

                        Circle()
                            .fill(MusicTint.accent.opacity(0.11))
                            .frame(width: 118 + pulse * 34, height: 118 + pulse * 34)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: pulse)
                    }

                    Button {
                        if isListening {
                            controller.stopListening()
                        } else {
                            controller.startListening(catalog: catalog)
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [MusicTint.accent, MusicTint.accent.opacity(0.78)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 92, height: 92)
                                .shadow(color: MusicTint.accent.opacity(0.36), radius: 18, y: 6)

                            Image(systemName: isListening ? "waveform" : "mic.fill")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(.white)
                                .symbolEffect(.variableColor.iterative, isActive: isListening && !reduceMotion)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .frame(width: 210, height: 210)

                VStack(spacing: 6) {
                    Text(
                        isListening
                            ? tr(controller.source == .systemAudio ? "正在聆听系统播放的音乐…" : "正在通过麦克风聆听周围音乐…")
                            : tr("开始识曲")
                    )
                    .font(.system(size: 15, weight: .semibold))

                    if isListening {
                        Button(tr("停止聆听")) {
                            controller.stopListening()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .padding(.top, 4)
                    }
                }
            }

        case let .matched(record):
            VStack(spacing: 18) {
                HStack(spacing: 18) {
                    Group {
                        if let track = record.matchedTrack {
                            DesktopArtworkView(track: track, side: 96, cornerRadius: 12)
                        } else if let urlStr = record.artworkURLString, let url = URL(string: urlStr) {
                            DesktopArtworkView(url: url, side: 96, cornerRadius: 12)
                        } else {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        }
                    }
                    .frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.22), radius: 12, y: 6)

                    VStack(alignment: .leading, spacing: 6) {
                        if record.matchedTrack != nil {
                            Text(tr("已在曲库找到无损音源"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(QishuiBrandTokens.sodaMint)
                        }

                        Text(record.matchedTrack?.name ?? record.title)
                            .font(.system(size: 20, weight: .bold))
                            .lineLimit(2)

                        Text(record.matchedTrack?.artistDisplayName ?? record.artist)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        HStack(spacing: 10) {
                            if let track = record.matchedTrack {
                                Button {
                                    library.upsertQishuiTracks([track])
                                    player.play(track, in: [track])
                                    dismiss()
                                } label: {
                                    Label(tr("立即播放"), systemImage: "play.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(MusicTint.accent)

                                let liked = library.isFavorite(track.id)
                                Button {
                                    library.upsertQishuiTracks([track])
                                    library.toggleFavorite(track)
                                } label: {
                                    Image(systemName: liked ? "heart.fill" : "heart")
                                        .foregroundStyle(liked ? MusicTint.accent : .primary)
                                }
                                .buttonStyle(.bordered)
                            }

                            Button(tr("重新识曲")) {
                                controller.startListening(catalog: catalog)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20)
                .frame(maxWidth: 480, alignment: .leading)
                .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.6)
                }
            }
            .padding(.horizontal, 24)

        case .noMatch:
            VStack(spacing: 14) {
                Image(systemName: "waveform.badge.exclamationmark")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(.secondary)

                Text(tr("暂未匹配到结果，请靠近音源或确认正在播放音乐后重试"))
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Button(tr("重新识曲")) {
                    controller.startListening(catalog: catalog)
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
            }

        case let .failed(msg):
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)

                Text(tr(msg))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Button(tr("重试")) {
                    controller.startListening(catalog: catalog)
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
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
                Button(tr("清空")) {
                    controller.clearHistory()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(controller.history.prefix(8)) { item in
                        Button {
                            if let track = item.matchedTrack {
                                library.upsertQishuiTracks([track])
                                player.play(track, in: [track])
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if let track = item.matchedTrack {
                                    DesktopArtworkView(track: track, side: 32, cornerRadius: 5)
                                        .frame(width: 32, height: 32)
                                } else {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color.primary.opacity(0.08))
                                        .frame(width: 32, height: 32)
                                        .overlay {
                                            Image(systemName: "music.note")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                }

                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(item.artist)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .frame(width: 176, alignment: .leading)
                            .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }
}

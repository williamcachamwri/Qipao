import CryptoKit
import QipaoLyrics
import Foundation
import QipaoCore
import Support
import SwiftUI

@MainActor
final class LyricsPreferences: ObservableObject {
    static let shared = LyricsPreferences()

    @Published var networkAllowed = true { didSet { write("network", networkAllowed) } }
    @Published var offset = 0.0 { didSet { write("offset", offset) } }
    @Published var showPlain = true { didSet { write("plain", showPlain) } }
    @Published var desktopLyricsEnabled = false { didSet { write("desktopOverlay", desktopLyricsEnabled) } }
    @Published var desktopLyricsLocked = false { didSet { write("desktopLocked", desktopLyricsLocked) } }
    @Published var desktopLyricsBilingual = true { didSet { write("desktopBilingual", desktopLyricsBilingual) } }
    @Published var desktopLyricsRomanization = true { didSet { write("desktopRomanization", desktopLyricsRomanization) } }
    @Published var desktopLyricsFontSize: Double = 28 { didSet { write("desktopFontSize", desktopLyricsFontSize) } }
    @Published var desktopLyricsPaletteRaw: String = "classicCrimson" {
        didSet { write("desktopPalette", desktopLyricsPaletteRaw) }
    }

    private let defaults = UserDefaults.standard

    private init() {
        if defaults.object(forKey: "lyrics.network") != nil {
            networkAllowed = defaults.bool(forKey: "lyrics.network")
            offset = defaults.double(forKey: "lyrics.offset")
            showPlain = defaults.bool(forKey: "lyrics.plain")
        }
        if defaults.object(forKey: "lyrics.desktopOverlay") != nil {
            desktopLyricsEnabled = defaults.bool(forKey: "lyrics.desktopOverlay")
        }
        if defaults.object(forKey: "lyrics.desktopLocked") != nil {
            desktopLyricsLocked = defaults.bool(forKey: "lyrics.desktopLocked")
        }
        if defaults.object(forKey: "lyrics.desktopBilingual") != nil {
            desktopLyricsBilingual = defaults.bool(forKey: "lyrics.desktopBilingual")
        }
        if defaults.object(forKey: "lyrics.desktopRomanization") != nil {
            desktopLyricsRomanization = defaults.bool(forKey: "lyrics.desktopRomanization")
        }
        let savedFont = defaults.double(forKey: "lyrics.desktopFontSize")
        if savedFont >= 18 && savedFont <= 48 {
            desktopLyricsFontSize = savedFont
        }
        if let savedPal = defaults.string(forKey: "lyrics.desktopPalette"), !savedPal.isEmpty {
            desktopLyricsPaletteRaw = savedPal
        }
    }

    private func write(_ key: String, _ value: Any) {
        defaults.set(value, forKey: "lyrics.\(key)")
    }
}

// 解析当前歌曲的原生逐字歌词与多源外部回退歌词
@MainActor
final class Lyrics: ObservableObject {
    static let shared = Lyrics()
    private static let memoryCacheLimit = 64

    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var key: String?

    static let settings = AppSettings()

    private var task: Task<Void, Never>?
    private let prefs = LyricsPreferences.shared
    private var currentTrack: (any Playable)?
    private var qipaoMemoryCache: [String: (lines: [LyricLine], isPureMusic: Bool)] = [:]
    private var qipaoMemoryOrder: [String] = []

    private static let fallbackSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.0
        config.timeoutIntervalForResource = 2.5
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private init() {
        observeSourceSettings()
    }

    private func observeSourceSettings() {
        withObservationTracking {
            _ = Self.settings.lyricsSourcePreference
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeSourceSettings()
                if let track = self.currentTrack { self.load(track, forceReload: true) }
            }
        }
    }

    // 系统内存压力下清理逐字歌词内存缓存
    func evictMemoryCache() {
        let activeID = currentTrack?.uniqueId
        if let activeID, let kept = qipaoMemoryCache[activeID] {
            qipaoMemoryCache = [activeID: kept]
            qipaoMemoryOrder = [activeID]
        } else {
            qipaoMemoryCache.removeAll(keepingCapacity: false)
            qipaoMemoryOrder.removeAll(keepingCapacity: false)
        }
    }

    private func cacheInMemory(trackID: String, value: (lines: [LyricLine], isPureMusic: Bool)) {
        if qipaoMemoryCache[trackID] == nil {
            qipaoMemoryOrder.append(trackID)
            if qipaoMemoryOrder.count > Self.memoryCacheLimit, let oldest = qipaoMemoryOrder.first {
                qipaoMemoryOrder.removeFirst()
                qipaoMemoryCache.removeValue(forKey: oldest)
            }
        }
        qipaoMemoryCache[trackID] = value
    }

    // 接收随音频流接口一同返回的原生逐字歌词
    func acceptQipaoLyrics(trackID: String, lines: [LyricLine], isPureMusic: Bool) {
        cacheInMemory(trackID: trackID, value: (lines, isPureMusic))
        guard currentTrack?.uniqueId == trackID,
              Self.settings.lyricsSourcePreference == .automatic else {
            return
        }
        if isPureMusic {
            task?.cancel()
            if isLoading { isLoading = false }
            if !self.lines.isEmpty { self.lines = [] }
            if self.errorMessage != "纯音乐，请欣赏" { self.errorMessage = "纯音乐，请欣赏" }
        } else if !lines.isEmpty {
            task?.cancel()
            if isLoading { isLoading = false }
            if self.lines != lines { self.lines = lines }
            if self.errorMessage != nil { self.errorMessage = nil }
        } else {
            // 云端确认无原生歌词时立即提示并继续执行快速外部回退查询
            if isLoading { isLoading = false }
            if self.lines.isEmpty && self.errorMessage != "暂无歌词" {
                self.errorMessage = "暂无歌词"
            }
        }
    }

    func load(_ track: any Playable, forceReload: Bool = false) {
        currentTrack = track
        let preference = Self.settings.lyricsSourcePreference
        let song = Self.cacheKey(track, preference: preference)
        if !forceReload, song == key, (!lines.isEmpty || isLoading || errorMessage != nil) { return }
        key = song
        task?.cancel()

        // 自动模式下优先命中内存中的原生逐字歌词缓存
        if preference == .automatic, let cachedQipao = qipaoMemoryCache[track.uniqueId] {
            if cachedQipao.isPureMusic {
                if isLoading { isLoading = false }
                if !lines.isEmpty { lines = [] }
                if errorMessage != "纯音乐，请欣赏" { errorMessage = "纯音乐，请欣赏" }
                return
            } else if !cachedQipao.lines.isEmpty {
                if isLoading { isLoading = false }
                if lines != cachedQipao.lines { lines = cachedQipao.lines }
                if errorMessage != nil { errorMessage = nil }
                return
            }
        }

        // 其次检查本地磁盘持久化的歌词缓存
        if let stored = Self.read(song) {
            if isLoading { isLoading = false }
            apply(stored, track: track)
            return
        }

        guard prefs.networkAllowed else {
            if isLoading { isLoading = false }
            apply(.lrclib(.none), track: track)
            return
        }

        if preference == .automatic, let cachedEmpty = qipaoMemoryCache[track.uniqueId], cachedEmpty.lines.isEmpty {
            // 已知无云端原生歌词时立即展示空状态并在后台查询外部歌词源
            if isLoading { isLoading = false }
            if !lines.isEmpty { lines = [] }
            if errorMessage != "暂无歌词" { errorMessage = "暂无歌词" }
        } else {
            if !isLoading { isLoading = true }
            if !lines.isEmpty { lines = [] }
            if errorMessage != nil { errorMessage = nil }
        }

        task = Task {
            // 对云端曲目优先请求汽水原生逐字歌词接口
            if preference == .automatic, !track.uniqueId.hasPrefix("local:") {
                if let qipaoResult = try? await QipaoAudioResolverService.shared.fetchLyrics(trackID: track.uniqueId) {
                    guard !Task.isCancelled, self.key == song else { return }
                    cacheInMemory(trackID: track.uniqueId, value: qipaoResult)
                    if qipaoResult.isPureMusic {
                        if isLoading { isLoading = false }
                        if !lines.isEmpty { lines = [] }
                        if errorMessage != "纯音乐，请欣赏" { errorMessage = "纯音乐，请欣赏" }
                        return
                    }
                    if !qipaoResult.lines.isEmpty {
                        if isLoading { isLoading = false }
                        if lines != qipaoResult.lines { lines = qipaoResult.lines }
                        if errorMessage != nil { errorMessage = nil }
                        return
                    }
                    // 原生歌词为空时先行显示暂无歌词并继续尝试外部回退源
                    if isLoading { isLoading = false }
                    if lines.isEmpty && errorMessage != "暂无歌词" {
                        errorMessage = "暂无歌词"
                    }
                }
            }

            // 带超时保护查询外部多源歌词，避免慢速网络拖慢界面响应
            let duration = Double(track.duration ?? 0)
            let metadata = Self.metadata(track)
            let outcome = await Self.fetchExternalWithTimeout(
                metadata: metadata,
                preference: preference,
                timeoutSeconds: 2.2
            )
            guard !Task.isCancelled, self.key == song else { return }
            switch outcome {
            case .failed:
                if isLoading { isLoading = false }
                if lines.isEmpty {
                    let nextErr = (preference == .automatic && qipaoMemoryCache[track.uniqueId] != nil)
                        ? "暂无歌词"
                        : "无法连接歌词服务，请稍后重试"
                    if errorMessage != nextErr { errorMessage = nextErr }
                }
            case .none:
                Self.write(.lrclib(.none), for: song)
                if isLoading { isLoading = false }
                apply(.lrclib(.none), track: track)
            case .sources(let sources):
                guard let payload = LyricsResolver.resolve(
                    sources,
                    duration: duration,
                    preference: preference
                ) else {
                    Self.write(.lrclib(.none), for: song)
                    if isLoading { isLoading = false }
                    apply(.lrclib(.none), track: track)
                    return
                }
                Self.write(payload, for: song)
                if isLoading { isLoading = false }
                apply(payload, track: track)
            }
        }
    }

    private nonisolated static func fetchExternalWithTimeout(
        metadata: LyricSongMetadata,
        preference: LyricSourcePreference,
        timeoutSeconds: Double
    ) async -> LyricsFetchOutcome {
        await withTaskGroup(of: LyricsFetchOutcome?.self) { group in
            group.addTask {
                await LyricsSources.fetch(
                    metadata: metadata,
                    session: Self.fallbackSession,
                    preference: preference
                )
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? .none
        }
    }

    // 根据当前播放时间与偏移量二分查找桌面歌词的当前行与下一行
    func activeSnapshot(at playbackTime: TimeInterval) -> (active: LyricLine?, next: LyricLine?, adjustedTime: TimeInterval) {
        let t = playbackTime + prefs.offset
        guard !lines.isEmpty else { return (nil, nil, t) }
        let threshold = t + 0.04
        var low = 0
        var high = lines.count - 1
        var activeIdx: Int?
        while low <= high {
            let mid = (low + high) >> 1
            if lines[mid].time <= threshold {
                activeIdx = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard let idx = activeIdx else {
            return (lines.first, lines.count > 1 ? lines[1] : nil, t)
        }
        let next = (idx + 1 < lines.count) ? lines[idx + 1] : nil
        return (lines[idx], next, t)
    }

    private func apply(_ payload: LyricsPayload, track: any Playable) {
        if case .lrclib(.none) = payload {
            if !lines.isEmpty { lines = [] }
            let nextErr = prefs.networkAllowed ? "暂无歌词" : "在线歌词加载已关闭"
            if errorMessage != nextErr { errorMessage = nextErr }
            return
        }
        if case .pureMusic = payload {
            if !lines.isEmpty { lines = [] }
            if errorMessage != "纯音乐，请欣赏" { errorMessage = "纯音乐，请欣赏" }
            return
        }
        if case .lrclib(.plain) = payload, !prefs.showPlain {
            if !lines.isEmpty { lines = [] }
            if errorMessage != "当前仅提供无时间轴纯文本歌词" {
                errorMessage = "当前仅提供无时间轴纯文本歌词"
            }
            return
        }
        let enriched = QipaoLyricRomanizer.enrich(
            LyricsRenderer.lines(payload, duration: Double(track.duration ?? 0))
        )
        if lines != enriched { lines = enriched }
        let nextErr: String? = enriched.isEmpty ? "歌词解析失败" : nil
        if errorMessage != nextErr { errorMessage = nextErr }
    }

    private static func cacheKey(_ track: any Playable, preference: LyricSourcePreference) -> String {
        preference == .automatic ? track.uniqueId : track.uniqueId + "|" + preference.rawValue
    }

    private static func metadata(_ track: any Playable) -> LyricSongMetadata {
        LyricSongMetadata(
            title: track.displayTitle,
            artist: track.displayPerformer,
            album: track.albumSubtitle ?? "",
            durationSeconds: Int(track.duration ?? 0)
        )
    }

    nonisolated static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Qipao/Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private nonisolated static func file(_ key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).prefix(12)
            .map { String(format: "%02x", $0) }
            .joined()
        return directory.appendingPathComponent("\(name).lrc")
    }

    private nonisolated static func read(_ key: String) -> LyricsPayload? {
        guard let text = try? String(contentsOf: file(key), encoding: .utf8) else { return nil }
        return LyricsCacheCodec.decode(text)
    }

    private nonisolated static func write(_ payload: LyricsPayload, for key: String) {
        try? LyricsCacheCodec.encode(payload).write(to: file(key), atomically: true, encoding: .utf8)
    }
}

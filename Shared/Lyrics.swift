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

/// Resolves word-synced lyrics for the active song:
/// 1. Native Qipao KRC karaoke + LRC translation (`track_v2`) with sub-millisecond syllable accuracy.
/// 2. Multi-provider fallback (`AMLL TTML`, `NetEase YRC`, `QQ Music QRC`, `LRCLIB`) when Qipao has none.
@MainActor
final class Lyrics: ObservableObject {
    static let shared = Lyrics()

    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var key: String?

    static let settings = AppSettings()

    private var task: Task<Void, Never>?
    private let prefs = LyricsPreferences.shared
    private var currentTrack: (any Playable)?
    private var qipaoMemoryCache: [String: (lines: [LyricLine], isPureMusic: Bool)] = [:]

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

    /// Receives native KRC word-synced lyrics already fetched alongside `track_v2` audio resolution.
    func acceptQipaoLyrics(trackID: String, lines: [LyricLine], isPureMusic: Bool) {
        qipaoMemoryCache[trackID] = (lines, isPureMusic)
        guard currentTrack?.uniqueId == trackID,
              Self.settings.lyricsSourcePreference == .automatic else {
            return
        }
        if isPureMusic {
            task?.cancel()
            isLoading = false
            self.lines = []
            self.errorMessage = "纯音乐，请欣赏"
        } else if !lines.isEmpty {
            task?.cancel()
            isLoading = false
            self.lines = lines
            self.errorMessage = nil
        } else {
            // Qipao cloud confirmed this track has no native lyrics: surface "暂无歌词" immediately
            // so Now Playing never sits blank while external providers finish their quick fallback check.
            isLoading = false
            if self.lines.isEmpty {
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

        // 1. Check in-memory Qipao KRC cache first when Automatic source is active
        if preference == .automatic, let cachedQipao = qipaoMemoryCache[track.uniqueId] {
            if cachedQipao.isPureMusic {
                isLoading = false
                lines = []
                errorMessage = "纯音乐，请欣赏"
                return
            } else if !cachedQipao.lines.isEmpty {
                isLoading = false
                lines = cachedQipao.lines
                errorMessage = nil
                return
            }
        }

        // 2. Check disk provider cache
        if let stored = Self.read(song) {
            isLoading = false
            apply(stored, track: track)
            return
        }

        guard prefs.networkAllowed else {
            isLoading = false
            apply(.lrclib(.none), track: track)
            return
        }

        if preference == .automatic, let cachedEmpty = qipaoMemoryCache[track.uniqueId], cachedEmpty.lines.isEmpty {
            // Already confirmed empty on Qipao; display "暂无歌词" immediately while doing fast fallback
            isLoading = false
            lines = []
            errorMessage = "暂无歌词"
        } else {
            isLoading = true
            lines = []
            errorMessage = nil
        }

        task = Task {
            // Try Qipao native KRC endpoint first for cloud Qipao tracks
            if preference == .automatic, !track.uniqueId.hasPrefix("local:") {
                if let qipaoResult = try? await QipaoAudioResolverService.shared.fetchLyrics(trackID: track.uniqueId) {
                    guard !Task.isCancelled, self.key == song else { return }
                    qipaoMemoryCache[track.uniqueId] = qipaoResult
                    if qipaoResult.isPureMusic {
                        isLoading = false
                        lines = []
                        errorMessage = "纯音乐，请欣赏"
                        return
                    }
                    if !qipaoResult.lines.isEmpty {
                        isLoading = false
                        lines = qipaoResult.lines
                        errorMessage = nil
                        return
                    }
                    // Surface "暂无歌词" immediately while checking fast external providers
                    isLoading = false
                    if lines.isEmpty {
                        errorMessage = "暂无歌词"
                    }
                }
            }

            // Fast-bounded fallback to external providers (max 2.2s so UI never hangs)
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
                isLoading = false
                if lines.isEmpty {
                    errorMessage = (preference == .automatic && qipaoMemoryCache[track.uniqueId] != nil)
                        ? "暂无歌词"
                        : "无法连接歌词服务，请稍后重试"
                }
            case .none:
                Self.write(.lrclib(.none), for: song)
                isLoading = false
                apply(.lrclib(.none), track: track)
            case .sources(let sources):
                guard let payload = LyricsResolver.resolve(
                    sources,
                    duration: duration,
                    preference: preference
                ) else {
                    Self.write(.lrclib(.none), for: song)
                    isLoading = false
                    apply(.lrclib(.none), track: track)
                    return
                }
                Self.write(payload, for: song)
                isLoading = false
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

    /// Computes the active and next lyric lines at `time` (including user `offset`) for Floating Desktop Lyrics.
    func activeSnapshot(at playbackTime: TimeInterval) -> (active: LyricLine?, next: LyricLine?, adjustedTime: TimeInterval) {
        let t = playbackTime + prefs.offset
        guard !lines.isEmpty else { return (nil, nil, t) }
        var activeIdx: Int?
        for idx in lines.indices {
            if lines[idx].time <= t + 0.04 {
                activeIdx = idx
            } else {
                break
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
            lines = []
            errorMessage = prefs.networkAllowed ? "暂无歌词" : "在线歌词加载已关闭"
            return
        }
        if case .pureMusic = payload {
            lines = []
            errorMessage = "纯音乐，请欣赏"
            return
        }
        if case .lrclib(.plain) = payload, !prefs.showPlain {
            lines = []
            errorMessage = "当前仅提供无时间轴纯文本歌词"
            return
        }
        lines = QipaoLyricRomanizer.enrich(
            LyricsRenderer.lines(payload, duration: Double(track.duration ?? 0))
        )
        errorMessage = lines.isEmpty ? "歌词解析失败" : nil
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

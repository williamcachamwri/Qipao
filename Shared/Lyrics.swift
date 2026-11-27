import CryptoKit
import DoniLyrics
import Foundation
import QishuiCore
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
/// 1. Native Qishui KRC karaoke + LRC translation (`track_v2`) with sub-millisecond syllable accuracy.
/// 2. Multi-provider fallback (`AMLL TTML`, `NetEase YRC`, `QQ Music QRC`, `LRCLIB`) when Qishui has none.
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
    private var qishuiMemoryCache: [String: (lines: [LyricLine], isPureMusic: Bool)] = [:]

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
    func acceptQishuiLyrics(trackID: String, lines: [LyricLine], isPureMusic: Bool) {
        qishuiMemoryCache[trackID] = (lines, isPureMusic)
        guard currentTrack?.uniqueId == trackID,
              Self.settings.lyricsSourcePreference == .automatic else {
            return
        }
        if isPureMusic {
            task?.cancel()
            isLoading = false
            self.lines = []
            self.errorMessage = localized("Bài này là nhạc không lời")
        } else if !lines.isEmpty {
            task?.cancel()
            isLoading = false
            self.lines = lines
            self.errorMessage = nil
        }
    }

    func load(_ track: any Playable, forceReload: Bool = false) {
        currentTrack = track
        let preference = Self.settings.lyricsSourcePreference
        let song = Self.cacheKey(track, preference: preference)
        if !forceReload, song == key, (!lines.isEmpty || isLoading) { return }
        key = song
        task?.cancel()

        // 1. Check in-memory Qishui KRC cache first when Automatic source is active
        if preference == .automatic, let cachedQishui = qishuiMemoryCache[track.uniqueId] {
            if cachedQishui.isPureMusic {
                isLoading = false
                lines = []
                errorMessage = localized("Bài này là nhạc không lời")
                return
            } else if !cachedQishui.lines.isEmpty {
                isLoading = false
                lines = cachedQishui.lines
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
            apply(.lrclib(.none), track: track)
            return
        }

        isLoading = true
        lines = []
        errorMessage = nil

        task = Task {
            // Try Qishui native KRC endpoint first for cloud Qishui tracks
            if preference == .automatic, !track.uniqueId.hasPrefix("local:") {
                if let qishuiResult = try? await QishuiAudioResolverService.shared.fetchLyrics(trackID: track.uniqueId) {
                    guard !Task.isCancelled, self.key == song else { return }
                    qishuiMemoryCache[track.uniqueId] = qishuiResult
                    if qishuiResult.isPureMusic {
                        isLoading = false
                        lines = []
                        errorMessage = localized("Bài này là nhạc không lời")
                        return
                    }
                    if !qishuiResult.lines.isEmpty {
                        isLoading = false
                        lines = qishuiResult.lines
                        errorMessage = nil
                        return
                    }
                }
            }

            // Fallback to Doni's 4 external providers (AMLL, NetEase, QQ Music, LRCLIB)
            let duration = Double(track.duration ?? 0)
            let outcome = await LyricsSources.fetch(
                metadata: Self.metadata(track),
                session: .shared,
                preference: preference
            )
            guard !Task.isCancelled, self.key == song else { return }
            switch outcome {
            case .failed:
                isLoading = false
                key = nil
                lines = []
                errorMessage = localized("Không kết nối được tới các nguồn lời")
            case .none:
                isLoading = false
                apply(.lrclib(.none), track: track)
            case .sources(let sources):
                guard let payload = LyricsResolver.resolve(
                    sources,
                    duration: duration,
                    preference: preference
                ) else {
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
            errorMessage = localized(prefs.networkAllowed ? "Chưa tìm được lời cho bài này" : "Việc tải lời đang tắt")
            return
        }
        if case .pureMusic = payload {
            lines = []
            errorMessage = localized("Bài này là nhạc không lời")
            return
        }
        if case .lrclib(.plain) = payload, !prefs.showPlain {
            lines = []
            errorMessage = localized("Chỉ có lời không khớp thời gian")
            return
        }
        lines = LyricsRenderer.lines(payload, duration: Double(track.duration ?? 0))
        errorMessage = lines.isEmpty ? localized("Lời không đọc được") : nil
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
        let url = base.appendingPathComponent("QishuiMac/Lyrics", isDirectory: true)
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

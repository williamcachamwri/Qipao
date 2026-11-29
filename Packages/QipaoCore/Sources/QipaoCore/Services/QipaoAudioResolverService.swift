import QipaoLyrics
import Foundation

/// Thread-safe in-memory registry for inline feed `player_infos` (e.g. long `listen_video` compilations)
/// and Qishui Cloud AI Song Creations (`preview_url` + `player_infos` + plain `[verse]/[chorus]` lyrics).
public final class QipaoDirectStreamRegistry: @unchecked Sendable {
    public struct Entry: Sendable {
        public let previewURL: URL?
        public let playerInfos: [QipaoTrackPlayerPayload]
        public let directVideoEntries: [QipaoVideoStreamEntry]
        public let plainLyrics: String?
        public let isVideo: Bool
        public let trackMetadata: QipaoTrack?
    }

    public static let shared = QipaoDirectStreamRegistry()
    private let lock = NSLock()
    private var storage: [String: Entry] = [:]

    public func register(
        trackID: String,
        previewURL: URL?,
        playerInfos: [QipaoTrackPlayerPayload],
        directVideoEntries: [QipaoVideoStreamEntry] = [],
        plainLyrics: String?,
        isVideo: Bool,
        trackMetadata: QipaoTrack?
    ) {
        guard !trackID.isEmpty else { return }
        lock.lock()
        storage[trackID] = Entry(
            previewURL: previewURL,
            playerInfos: playerInfos,
            directVideoEntries: directVideoEntries,
            plainLyrics: plainLyrics,
            isVideo: isVideo,
            trackMetadata: trackMetadata
        )
        lock.unlock()
    }

    public func entry(for trackID: String) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return storage[trackID]
    }

    /// Converts structured plain-text AI lyrics (`[intro]\n[verse 1]\n...`) into evenly timed `LyricLine`s.
    public static func makeTimedLyricLines(from rawText: String, totalDurationSeconds: Double) -> [LyricLine] {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                guard !line.isEmpty else { return false }
                // Skip pure section markers like `[intro]`, `[verse 1]`, `[chorus]`, `[outro]`
                if line.hasPrefix("[") && line.hasSuffix("]") && line.count <= 20 {
                    return false
                }
                return true
            }
        guard !lines.isEmpty else { return [] }
        let usableDuration = max(24.0, totalDurationSeconds > 5 ? totalDurationSeconds - 6.0 : Double(lines.count) * 4.2)
        let step = max(2.2, usableDuration / Double(lines.count))
        let built = lines.enumerated().map { idx, text in
            let start = 2.5 + Double(idx) * step
            return LyricLine(
                time: start,
                duration: step,
                text: text
            )
        }
        return QipaoLyricRomanizer.enrich(built)
    }
}

/// Resolved, ready-to-play decrypted local audio/video asset + parsed KRC/LRC lyrics for a Qipao track or video.
public struct ResolvedQipaoPlayback: Sendable {
    public let trackID: String
    public let localFileURL: URL
    /// Non-empty when streaming a video directly via HTTP Byte-Range / `QipaoCencVideoStreamLoader` without full upfront download.
    public let streamingCandidateURLs: [URL]
    public let streamingCencKeyBytes: Data?
    public let isVideoStream: Bool
    public let activeQuality: QipaoAudioQuality
    public let availableQualities: [QipaoAudioQuality]
    public let bitrate: Int
    public let codec: String
    public let trackMetadata: QipaoTrack?
    public let lyricLines: [LyricLine]
    public let isPureMusic: Bool

    public init(
        trackID: String,
        localFileURL: URL,
        streamingCandidateURLs: [URL] = [],
        streamingCencKeyBytes: Data? = nil,
        isVideoStream: Bool,
        activeQuality: QipaoAudioQuality,
        availableQualities: [QipaoAudioQuality],
        bitrate: Int,
        codec: String,
        trackMetadata: QipaoTrack?,
        lyricLines: [LyricLine],
        isPureMusic: Bool
    ) {
        self.trackID = trackID
        self.localFileURL = localFileURL
        self.streamingCandidateURLs = streamingCandidateURLs
        self.streamingCencKeyBytes = streamingCencKeyBytes
        self.isVideoStream = isVideoStream
        self.activeQuality = activeQuality
        self.availableQualities = availableQualities
        self.bitrate = bitrate
        self.codec = codec
        self.trackMetadata = trackMetadata
        self.lyricLines = lyricLines
        self.isPureMusic = isPureMusic
    }
}

/// Resolves `POST /luna/pc/track_v2` (for `track` and `ugc_clip`) and `POST /luna/pc/video_v2` (for `ugc_video` and `mv`),
/// supports `url_player_info` (`PlayInfoList`) fallbacks, decrypts ISO-BMFF `cenc` AES-128-CTR via `CencMp4Decryptor`,
/// and caches unencrypted `.m4a` / `.mp4` files for instant native playback.
public actor QipaoAudioResolverService {
    public static let shared = QipaoAudioResolverService()

    private let client: QipaoHTTPClient
    private let downloadSession: URLSession
    private var inFlightTasks: [String: Task<ResolvedQipaoPlayback, Error>] = [:]

    public init(client: QipaoHTTPClient = .shared) {
        self.client = client
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 60
        self.downloadSession = URLSession(configuration: config)
    }

    public func resolvePlayback(
        trackID: String,
        mediaType: String = "track",
        preferredQuality: QipaoAudioQuality = .highest,
        persistToDownloads: Bool = false
    ) async throws -> ResolvedQipaoPlayback {
        let normalizedType = Self.normalizeMediaType(mediaType)
        let taskKey = "\(trackID)|\(normalizedType)|\(preferredQuality.rawValue)|\(persistToDownloads)"
        if let existing = inFlightTasks[taskKey] {
            return try await existing.value
        }

        let task = Task<ResolvedQipaoPlayback, Error> {
            try await self.performResolve(
                trackID: trackID,
                mediaType: normalizedType,
                preferredQuality: preferredQuality,
                persistToDownloads: persistToDownloads
            )
        }
        inFlightTasks[taskKey] = task
        defer { inFlightTasks.removeValue(forKey: taskKey) }
        return try await task.value
    }

    /// Fetches only lyrics + track metadata from `track_v2` when audio is already cached locally.
    public func fetchLyrics(trackID: String, mediaType: String = "track") async throws -> (lines: [LyricLine], isPureMusic: Bool) {
        if let reg = QipaoDirectStreamRegistry.shared.entry(for: trackID),
           let plain = reg.plainLyrics,
           !plain.isEmpty {
            let dur = Double(reg.trackMetadata?.durationSeconds ?? 150)
            return (QipaoDirectStreamRegistry.makeTimedLyricLines(from: plain, totalDurationSeconds: dur), false)
        }
        let normalized = Self.normalizeMediaType(mediaType)
        if normalized == "ugc_video" || normalized == "mv" {
            return ([], false)
        }
        let resp: QipaoTrackV2Response = try await client.postDictionary(
            "/luna/pc/track_v2",
            body: [
                "track_id": trackID,
                "media_type": normalized,
                "queue_type": "feed"
            ]
        )
        let lines = QipaoLyricConverter.parse(resp.lyric)
        return (lines, resp.lyric?.isPureMusic == true)
    }

    public nonisolated static var streamCacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Qipao/AudioStreamCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public nonisolated static var offlineDownloadsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Qipao/Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public nonisolated static func clearStreamCache() -> Int64 {
        let dir = streamCacheDirectory
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var freed: Int64 = 0
        for url in urls {
            let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            if (try? FileManager.default.removeItem(at: url)) != nil {
                freed += sz
            }
        }
        return freed
    }

    private static func normalizeMediaType(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "ugc_video", "mv", "ugc_clip", "track":
            return trimmed
        default:
            return "track"
        }
    }

    private struct StreamBundle {
        let entries: [QipaoVideoStreamEntry]
        let isVideo: Bool
        let trackMetadata: QipaoTrack?
        let lyricLines: [LyricLine]
        let isPureMusic: Bool
    }

    private func fetchStreamBundle(trackID: String, mediaType: String) async throws -> StreamBundle {
        let registered = QipaoDirectStreamRegistry.shared.entry(for: trackID)
        let registeredLyrics: [LyricLine] = {
            guard let plain = registered?.plainLyrics, !plain.isEmpty else { return [] }
            let dur = Double(registered?.trackMetadata?.durationSeconds ?? 150)
            return QipaoDirectStreamRegistry.makeTimedLyricLines(from: plain, totalDurationSeconds: dur)
        }()

        // Fast-path for AI Creations (`aicreate_*`) or inline `player_infos`
        if trackID.hasPrefix("aicreate_"), let registered {
            var aiEntries: [QipaoVideoStreamEntry] = []
            for p in registered.playerInfos {
                aiEntries.append(contentsOf: p.parsedVideoStreams())
                if aiEntries.isEmpty, let infoURL = p.urlPlayerInfo, !infoURL.isEmpty {
                    aiEntries.append(contentsOf: (try? await fetchEntriesFromURLPlayerInfo(infoURL)) ?? [])
                }
            }
            return StreamBundle(
                entries: aiEntries,
                isVideo: false,
                trackMetadata: registered.trackMetadata,
                lyricLines: registeredLyrics,
                isPureMusic: false
            )
        }

        if mediaType == "ugc_video" || mediaType == "mv" {
            if let videoBundle = try? await fetchFromVideoV2(videoID: trackID, videoType: mediaType),
               !videoBundle.entries.isEmpty {
                return videoBundle
            }
            let altType = mediaType == "mv" ? "ugc_video" : "mv"
            if let altBundle = try? await fetchFromVideoV2(videoID: trackID, videoType: altType),
               !altBundle.entries.isEmpty {
                return altBundle
            }
            if let registered {
                var inlineEntries: [QipaoVideoStreamEntry] = registered.directVideoEntries
                for p in registered.playerInfos {
                    inlineEntries.append(contentsOf: p.parsedVideoStreams())
                    if inlineEntries.isEmpty, let infoURL = p.urlPlayerInfo, !infoURL.isEmpty {
                        inlineEntries.append(contentsOf: (try? await fetchEntriesFromURLPlayerInfo(infoURL)) ?? [])
                    }
                }
                if !inlineEntries.isEmpty {
                    return StreamBundle(
                        entries: inlineEntries,
                        isVideo: true,
                        trackMetadata: registered.trackMetadata,
                        lyricLines: [],
                        isPureMusic: false
                    )
                }
            }
        }

        // Track / ugc_clip path (with automatic fallback to ugc_clip & video_v2 when unknown)
        let candidateTrackTypes = mediaType == "ugc_clip" ? ["ugc_clip", "track"] : ["track", "ugc_clip"]
        for tType in candidateTrackTypes {
            if let trackBundle = try? await fetchFromTrackV2(trackID: trackID, mediaType: tType),
               !trackBundle.entries.isEmpty {
                return trackBundle
            }
        }

        // Final fallback: ID might be a video (`ugc_video` / `mv`) whose mediaType wasn't tagged upstream
        for vType in ["ugc_video", "mv"] {
            if let videoBundle = try? await fetchFromVideoV2(videoID: trackID, videoType: vType),
               !videoBundle.entries.isEmpty {
                return videoBundle
            }
        }

        // Return lyric/meta from track_v2 even if streams were empty so public share fallback can still run
        if let bare = try? await fetchFromTrackV2(trackID: trackID, mediaType: mediaType) {
            return bare
        }
        return StreamBundle(entries: [], isVideo: mediaType == "ugc_video" || mediaType == "mv", trackMetadata: nil, lyricLines: [], isPureMusic: false)
    }

    private func fetchFromTrackV2(trackID: String, mediaType: String) async throws -> StreamBundle {
        let resp: QipaoTrackV2Response = try await client.postDictionary(
            "/luna/pc/track_v2",
            body: [
                "track_id": trackID,
                "media_type": mediaType,
                "queue_type": "feed"
            ]
        )
        var entries = resp.trackPlayer?.parsedVideoStreams() ?? []
        if entries.isEmpty, let infoURL = resp.trackPlayer?.urlPlayerInfo, !infoURL.isEmpty {
            entries = (try? await fetchEntriesFromURLPlayerInfo(infoURL)) ?? []
        }
        var updatedTrack = resp.track
        if updatedTrack?.mediaType == nil {
            updatedTrack?.mediaType = mediaType
        }
        return StreamBundle(
            entries: entries,
            isVideo: false,
            trackMetadata: updatedTrack,
            lyricLines: QipaoLyricConverter.parse(resp.lyric),
            isPureMusic: resp.lyric?.isPureMusic == true
        )
    }

    private func fetchFromVideoV2(videoID: String, videoType: String) async throws -> StreamBundle {
        let resp: QipaoVideoV2Response = try await client.postDictionary(
            "/luna/pc/video_v2",
            body: [
                "video_id": videoID,
                "type": videoType,
                "queue_type": "feed"
            ]
        )
        let payload = resp.primaryPlayerPayload
        var entries = payload?.parsedVideoStreams() ?? []
        if entries.isEmpty, let infoURL = payload?.urlPlayerInfo, !infoURL.isEmpty {
            entries = (try? await fetchEntriesFromURLPlayerInfo(infoURL)) ?? []
        }
        return StreamBundle(
            entries: entries,
            isVideo: true,
            trackMetadata: resp.video?.asPlayableTrack(),
            lyricLines: [],
            isPureMusic: false
        )
    }

    private func fetchEntriesFromURLPlayerInfo(_ urlString: String) async throws -> [QipaoVideoStreamEntry] {
        guard let url = URL(string: urlString) else { return [] }
        var req = URLRequest(url: url)
        req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await downloadSession.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return []
        }
        let parsed = try JSONDecoder().decode(QipaoURLPlayerInfoResponse.self, from: data)
        return parsed.streamEntries
    }

    private func performResolve(
        trackID: String,
        mediaType: String,
        preferredQuality: QipaoAudioQuality,
        persistToDownloads: Bool
    ) async throws -> ResolvedQipaoPlayback {
        let bundle = try await fetchStreamBundle(trackID: trackID, mediaType: mediaType)
        let entries = bundle.entries

        let availableQualities: [QipaoAudioQuality] = entries.compactMap { entry in
            guard let q = entry.videoMeta?.quality else { return nil }
            return QipaoAudioQuality(rawValue: q)
        }

        // Pick best matching stream entry (for videos, quality strings can be "720p" / "1080p" / "normal" / "high")
        var selectedEntry: QipaoVideoStreamEntry?
        var selectedQuality: QipaoAudioQuality = preferredQuality
        for candidateQuality in preferredQuality.fallbackPreferenceOrder {
            if let match = entries.first(where: { $0.videoMeta?.quality == candidateQuality.rawValue }) {
                selectedEntry = match
                selectedQuality = candidateQuality
                break
            }
        }
        if selectedEntry == nil {
            // For video streams where quality labels are resolution-based, pick highest bitrate
            selectedEntry = entries.max(by: { ($0.videoMeta?.bitrate ?? 0) < ($1.videoMeta?.bitrate ?? 0) }) ?? entries.first
            if let q = selectedEntry?.videoMeta?.quality, let parsedQ = QipaoAudioQuality(rawValue: q) {
                selectedQuality = parsedQ
            } else if bundle.isVideo {
                let br = selectedEntry?.videoMeta?.bitrate ?? 0
                selectedQuality = br >= 400_000 ? .highest : .higher
            }
        }

        let fileExt = bundle.isVideo ? "mp4" : "m4a"
        let targetDir = persistToDownloads ? Self.offlineDownloadsDirectory : Self.streamCacheDirectory
        let qualityToken = selectedEntry?.videoMeta?.quality ?? selectedQuality.rawValue
        let safeToken = qualityToken.replacingOccurrences(of: "/", with: "_")
        let targetFile = targetDir.appendingPathComponent("\(trackID)_\(safeToken).\(fileExt)")

        if FileManager.default.fileExists(atPath: targetFile.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: targetFile.path),
           let fileSize = attrs[.size] as? Int64, fileSize > 4096 {
            return ResolvedQipaoPlayback(
                trackID: trackID,
                localFileURL: targetFile,
                isVideoStream: bundle.isVideo,
                activeQuality: selectedQuality,
                availableQualities: availableQualities,
                bitrate: selectedEntry?.videoMeta?.bitrate ?? 256_000,
                codec: selectedEntry?.videoMeta?.codecType ?? (bundle.isVideo ? "h264" : "aac"),
                trackMetadata: bundle.trackMetadata,
                lyricLines: bundle.lyricLines,
                isPureMusic: bundle.isPureMusic
            )
        }

        if let entry = selectedEntry, !entry.candidateURLs.isEmpty {
            // Instant HTTP Byte-Range Streaming fast path for videos (`ugc_video` & `mv`):
            // Avoids downloading 50–200 MB `.mp4` files upfront; streams 1 MiB ranges on demand!
            if bundle.isVideo && !persistToDownloads {
                let cencKey: Data?
                if let spadeB64 = entry.encryptInfo?.spadeA, !spadeB64.isEmpty,
                   entry.encryptInfo?.encrypt != false {
                    guard let decodedKey = SpadeKeyDecoder.decode(spadeB64) else {
                        throw QipaoAPIError.decryptionFailed("Unable to decode Spade video stream key.")
                    }
                    cencKey = decodedKey.keyBytes
                } else {
                    cencKey = nil
                }
                return ResolvedQipaoPlayback(
                    trackID: trackID,
                    localFileURL: targetFile,
                    streamingCandidateURLs: entry.candidateURLs,
                    streamingCencKeyBytes: cencKey,
                    isVideoStream: true,
                    activeQuality: selectedQuality,
                    availableQualities: availableQualities,
                    bitrate: entry.videoMeta?.bitrate ?? 1_200_000,
                    codec: entry.videoMeta?.codecType ?? "h264",
                    trackMetadata: bundle.trackMetadata,
                    lyricLines: bundle.lyricLines,
                    isPureMusic: bundle.isPureMusic
                )
            }

            let rawBytes = try await downloadFromCandidateMirrors(entry.candidateURLs)
            let spadeA = (entry.encryptInfo?.encrypt != false) ? entry.encryptInfo?.spadeA : nil
            try await Task.detached(priority: .utility) {
                let decryptedBytes: Data
                if let spadeB64 = spadeA, !spadeB64.isEmpty {
                    guard let decodedKey = SpadeKeyDecoder.decode(spadeB64) else {
                        throw QipaoAPIError.decryptionFailed("Unable to decode Spade stream key.")
                    }
                    do {
                        decryptedBytes = try CencMp4Decryptor.decrypt(rawBytes, keyBytes: decodedKey.keyBytes)
                    } catch {
                        throw QipaoAPIError.decryptionFailed(String(describing: error))
                    }
                } else {
                    decryptedBytes = rawBytes
                }

                let tmpFile = targetFile.deletingLastPathComponent()
                    .appendingPathComponent(".\(targetFile.lastPathComponent).\(UUID().uuidString).tmp")
                try decryptedBytes.write(to: tmpFile, options: [])
                if FileManager.default.fileExists(atPath: targetFile.path) {
                    try? FileManager.default.removeItem(at: targetFile)
                }
                do {
                    try FileManager.default.moveItem(at: tmpFile, to: targetFile)
                } catch {
                    try? FileManager.default.removeItem(at: tmpFile)
                    try decryptedBytes.write(to: targetFile, options: .atomic)
                }
            }.value
            return ResolvedQipaoPlayback(
                trackID: trackID,
                localFileURL: targetFile,
                isVideoStream: bundle.isVideo,
                activeQuality: selectedQuality,
                availableQualities: availableQualities,
                bitrate: entry.videoMeta?.bitrate ?? 256_000,
                codec: entry.videoMeta?.codecType ?? (bundle.isVideo ? "h264" : "aac"),
                trackMetadata: bundle.trackMetadata,
                lyricLines: bundle.lyricLines,
                isPureMusic: bundle.isPureMusic
            )
        }

        // Direct preview_url fallback for Qishui Cloud AI Song Creations (`studio_api/pipe/audio`)
        if let registered = QipaoDirectStreamRegistry.shared.entry(for: trackID),
           let previewURL = registered.previewURL {
            var req = URLRequest(url: previewURL)
            req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("https://music.douyin.com/", forHTTPHeaderField: "Referer")
            let cookieVal = client.cookieJar.cookieHeaderValue
            if !cookieVal.isEmpty {
                req.setValue(cookieVal, forHTTPHeaderField: "Cookie")
            }
            let (bytes, resp) = try await downloadSession.data(for: req)
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), bytes.count > 2048 {
                try bytes.write(to: targetFile, options: .atomic)
                return ResolvedQipaoPlayback(
                    trackID: trackID,
                    localFileURL: targetFile,
                    isVideoStream: false,
                    activeQuality: .highest,
                    availableQualities: [.highest],
                    bitrate: 256_000,
                    codec: "aac",
                    trackMetadata: bundle.trackMetadata ?? registered.trackMetadata,
                    lyricLines: bundle.lyricLines,
                    isPureMusic: false
                )
            }
        }

        // Public Douyin/Qipao share page fallback
        if let fallbackURL = try await resolvePublicShareFallbackURL(trackID: trackID) {
            let bytes = try await downloadFromCandidateMirrors([fallbackURL])
            try bytes.write(to: targetFile, options: .atomic)
            return ResolvedQipaoPlayback(
                trackID: trackID,
                localFileURL: targetFile,
                isVideoStream: bundle.isVideo,
                activeQuality: .medium,
                availableQualities: [.medium],
                bitrate: 128_000,
                codec: "aac",
                trackMetadata: bundle.trackMetadata,
                lyricLines: bundle.lyricLines,
                isPureMusic: bundle.isPureMusic
            )
        }

        throw QipaoAPIError.noPlayableStream
    }

    private func downloadFromCandidateMirrors(_ urls: [URL]) async throws -> Data {
        var lastError = "No reachable CDN edge"
        for url in urls {
            do {
                var req = URLRequest(url: url)
                req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
                req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
                let (data, response) = try await downloadSession.data(for: req)
                if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count > 1024 {
                    return data
                }
                lastError = "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0) from \(url.host ?? "cdn")"
            } catch {
                lastError = "\(url.host ?? "cdn"): \(error.localizedDescription)"
            }
        }
        throw QipaoAPIError.streamDownloadFailed(lastError)
    }

    private func resolvePublicShareFallbackURL(trackID: String) async throws -> URL? {
        guard var comps = URLComponents(url: QipaoConstants.douyinShareTrackURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.queryItems = [URLQueryItem(name: "track_id", value: trackID)]
        guard let pageURL = comps.url else { return nil }

        var req = URLRequest(url: pageURL)
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, _) = try await downloadSession.data(for: req)
        guard let html = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: #"https?:\\?/\\?/[^"'\s]*douyinvod\.com[^"'\s]*"#),
              let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) else {
            return nil
        }
        let rawMatched = (html as NSString).substring(with: match.range)
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
        return URL(string: rawMatched)
    }
}

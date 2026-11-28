import DoniLyrics
import Foundation

/// Resolved, ready-to-play decrypted local audio/video asset + parsed KRC/LRC lyrics for a Qishui track or video.
public struct ResolvedQishuiPlayback: Sendable {
    public let trackID: String
    public let localFileURL: URL
    /// Non-empty when streaming a video directly via HTTP Byte-Range / `QishuiCencVideoStreamLoader` without full upfront download.
    public let streamingCandidateURLs: [URL]
    public let streamingCencKeyBytes: Data?
    public let isVideoStream: Bool
    public let activeQuality: QishuiAudioQuality
    public let availableQualities: [QishuiAudioQuality]
    public let bitrate: Int
    public let codec: String
    public let trackMetadata: QishuiTrack?
    public let lyricLines: [LyricLine]
    public let isPureMusic: Bool

    public init(
        trackID: String,
        localFileURL: URL,
        streamingCandidateURLs: [URL] = [],
        streamingCencKeyBytes: Data? = nil,
        isVideoStream: Bool,
        activeQuality: QishuiAudioQuality,
        availableQualities: [QishuiAudioQuality],
        bitrate: Int,
        codec: String,
        trackMetadata: QishuiTrack?,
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
public actor QishuiAudioResolverService {
    public static let shared = QishuiAudioResolverService()

    private let client: QishuiHTTPClient
    private let downloadSession: URLSession
    private var inFlightTasks: [String: Task<ResolvedQishuiPlayback, Error>] = [:]

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 60
        self.downloadSession = URLSession(configuration: config)
    }

    public func resolvePlayback(
        trackID: String,
        mediaType: String = "track",
        preferredQuality: QishuiAudioQuality = .highest,
        persistToDownloads: Bool = false
    ) async throws -> ResolvedQishuiPlayback {
        let normalizedType = Self.normalizeMediaType(mediaType)
        let taskKey = "\(trackID)|\(normalizedType)|\(preferredQuality.rawValue)|\(persistToDownloads)"
        if let existing = inFlightTasks[taskKey] {
            return try await existing.value
        }

        let task = Task<ResolvedQishuiPlayback, Error> {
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
        let normalized = Self.normalizeMediaType(mediaType)
        if normalized == "ugc_video" || normalized == "mv" {
            return ([], false)
        }
        let resp: QishuiTrackV2Response = try await client.postDictionary(
            "/luna/pc/track_v2",
            body: [
                "track_id": trackID,
                "media_type": normalized,
                "queue_type": "feed"
            ]
        )
        let lines = QishuiLyricConverter.parse(resp.lyric)
        return (lines, resp.lyric?.isPureMusic == true)
    }

    public nonisolated static var streamCacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("QishuiMac/AudioStreamCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public nonisolated static var offlineDownloadsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("QishuiMac/Downloads", isDirectory: true)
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
        let entries: [QishuiVideoStreamEntry]
        let isVideo: Bool
        let trackMetadata: QishuiTrack?
        let lyricLines: [LyricLine]
        let isPureMusic: Bool
    }

    private func fetchStreamBundle(trackID: String, mediaType: String) async throws -> StreamBundle {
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
        let resp: QishuiTrackV2Response = try await client.postDictionary(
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
            lyricLines: QishuiLyricConverter.parse(resp.lyric),
            isPureMusic: resp.lyric?.isPureMusic == true
        )
    }

    private func fetchFromVideoV2(videoID: String, videoType: String) async throws -> StreamBundle {
        let resp: QishuiVideoV2Response = try await client.postDictionary(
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

    private func fetchEntriesFromURLPlayerInfo(_ urlString: String) async throws -> [QishuiVideoStreamEntry] {
        guard let url = URL(string: urlString) else { return [] }
        var req = URLRequest(url: url)
        req.setValue(QishuiConstants.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await downloadSession.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return []
        }
        let parsed = try JSONDecoder().decode(QishuiURLPlayerInfoResponse.self, from: data)
        return parsed.streamEntries
    }

    private func performResolve(
        trackID: String,
        mediaType: String,
        preferredQuality: QishuiAudioQuality,
        persistToDownloads: Bool
    ) async throws -> ResolvedQishuiPlayback {
        let bundle = try await fetchStreamBundle(trackID: trackID, mediaType: mediaType)
        let entries = bundle.entries

        let availableQualities: [QishuiAudioQuality] = entries.compactMap { entry in
            guard let q = entry.videoMeta?.quality else { return nil }
            return QishuiAudioQuality(rawValue: q)
        }

        // Pick best matching stream entry (for videos, quality strings can be "720p" / "1080p" / "normal" / "high")
        var selectedEntry: QishuiVideoStreamEntry?
        var selectedQuality: QishuiAudioQuality = preferredQuality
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
            if let q = selectedEntry?.videoMeta?.quality, let parsedQ = QishuiAudioQuality(rawValue: q) {
                selectedQuality = parsedQ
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
            return ResolvedQishuiPlayback(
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
                        throw QishuiAPIError.decryptionFailed("Unable to decode Spade video stream key.")
                    }
                    cencKey = decodedKey.keyBytes
                } else {
                    cencKey = nil
                }
                return ResolvedQishuiPlayback(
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
            let decryptedBytes: Data
            if let spadeB64 = entry.encryptInfo?.spadeA, !spadeB64.isEmpty,
               entry.encryptInfo?.encrypt != false {
                guard let decodedKey = SpadeKeyDecoder.decode(spadeB64) else {
                    throw QishuiAPIError.decryptionFailed("Unable to decode Spade stream key.")
                }
                do {
                    decryptedBytes = try CencMp4Decryptor.decrypt(rawBytes, keyBytes: decodedKey.keyBytes)
                } catch {
                    throw QishuiAPIError.decryptionFailed(String(describing: error))
                }
            } else {
                decryptedBytes = rawBytes
            }

            try decryptedBytes.write(to: targetFile, options: .atomic)
            return ResolvedQishuiPlayback(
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

        // Public Douyin/Qishui share page fallback
        if let fallbackURL = try await resolvePublicShareFallbackURL(trackID: trackID) {
            let bytes = try await downloadFromCandidateMirrors([fallbackURL])
            try bytes.write(to: targetFile, options: .atomic)
            return ResolvedQishuiPlayback(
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

        throw QishuiAPIError.noPlayableStream
    }

    private func downloadFromCandidateMirrors(_ urls: [URL]) async throws -> Data {
        var lastError = "No reachable CDN edge"
        for url in urls {
            do {
                var req = URLRequest(url: url)
                req.setValue(QishuiConstants.userAgent, forHTTPHeaderField: "User-Agent")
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
        throw QishuiAPIError.streamDownloadFailed(lastError)
    }

    private func resolvePublicShareFallbackURL(trackID: String) async throws -> URL? {
        guard var comps = URLComponents(url: QishuiConstants.douyinShareTrackURL, resolvingAgainstBaseURL: false) else {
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

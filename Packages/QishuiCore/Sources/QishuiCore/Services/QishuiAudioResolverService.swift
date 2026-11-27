import DoniLyrics
import Foundation

/// Resolved, ready-to-play decrypted local audio asset + parsed KRC/LRC lyrics for a Qishui track.
public struct ResolvedQishuiPlayback: Sendable {
    public let trackID: String
    public let localFileURL: URL
    public let activeQuality: QishuiAudioQuality
    public let availableQualities: [QishuiAudioQuality]
    public let bitrate: Int
    public let codec: String
    public let trackMetadata: QishuiTrack?
    public let lyricLines: [LyricLine]
    public let isPureMusic: Bool
}

/// Resolves `POST /luna/pc/track_v2`, selects the best stream matching the user's preferred `QishuiAudioQuality`,
/// races `backup_url` / `main_url` CDN mirrors, decrypts ISO-BMFF `cenc` AES-128-CTR in-memory via `CencMp4Decryptor`,
/// and caches unencrypted `.m4a` files for instant zero-latency `AVAudioPlayer` playback.
public actor QishuiAudioResolverService {
    public static let shared = QishuiAudioResolverService()

    private let client: QishuiHTTPClient
    private let downloadSession: URLSession
    private var inFlightTasks: [String: Task<ResolvedQishuiPlayback, Error>] = [:]

    public init(client: QishuiHTTPClient = .shared) {
        self.client = client
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6.5
        config.timeoutIntervalForResource = 45
        self.downloadSession = URLSession(configuration: config)
    }

    public func resolvePlayback(
        trackID: String,
        preferredQuality: QishuiAudioQuality = .highest,
        persistToDownloads: Bool = false
    ) async throws -> ResolvedQishuiPlayback {
        let taskKey = "\(trackID)|\(preferredQuality.rawValue)|\(persistToDownloads)"
        if let existing = inFlightTasks[taskKey] {
            return try await existing.value
        }

        let task = Task<ResolvedQishuiPlayback, Error> {
            try await self.performResolve(
                trackID: trackID,
                preferredQuality: preferredQuality,
                persistToDownloads: persistToDownloads
            )
        }
        inFlightTasks[taskKey] = task
        defer { inFlightTasks.removeValue(forKey: taskKey) }
        return try await task.value
    }

    /// Fetches only lyrics + track metadata from `track_v2` when audio is already cached locally.
    public func fetchLyrics(trackID: String) async throws -> (lines: [LyricLine], isPureMusic: Bool) {
        let resp: QishuiTrackV2Response = try await client.postDictionary(
            "/luna/pc/track_v2",
            body: [
                "track_id": trackID,
                "media_type": "track",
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

    private func performResolve(
        trackID: String,
        preferredQuality: QishuiAudioQuality,
        persistToDownloads: Bool
    ) async throws -> ResolvedQishuiPlayback {
        let resp: QishuiTrackV2Response = try await client.postDictionary(
            "/luna/pc/track_v2",
            body: [
                "track_id": trackID,
                "media_type": "track",
                "queue_type": "feed"
            ]
        )

        let lyricLines = QishuiLyricConverter.parse(resp.lyric)
        let isPure = resp.lyric?.isPureMusic == true
        let entries = resp.trackPlayer?.parsedVideoStreams() ?? []

        let availableQualities: [QishuiAudioQuality] = entries.compactMap { entry in
            guard let q = entry.videoMeta?.quality else { return nil }
            return QishuiAudioQuality(rawValue: q)
        }

        // Pick best matching stream entry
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
            selectedEntry = entries.first
            if let q = selectedEntry?.videoMeta?.quality, let parsedQ = QishuiAudioQuality(rawValue: q) {
                selectedQuality = parsedQ
            }
        }

        let targetDir = persistToDownloads ? Self.offlineDownloadsDirectory : Self.streamCacheDirectory
        let targetFile = targetDir.appendingPathComponent("\(trackID)_\(selectedQuality.rawValue).m4a")

        // Serve directly from disk if already decrypted and valid
        if FileManager.default.fileExists(atPath: targetFile.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: targetFile.path),
           let fileSize = attrs[.size] as? Int64, fileSize > 4096 {
            return ResolvedQishuiPlayback(
                trackID: trackID,
                localFileURL: targetFile,
                activeQuality: selectedQuality,
                availableQualities: availableQualities,
                bitrate: selectedEntry?.videoMeta?.bitrate ?? 256_000,
                codec: selectedEntry?.videoMeta?.codecType ?? "aac",
                trackMetadata: resp.track,
                lyricLines: lyricLines,
                isPureMusic: isPure
            )
        }

        // Download & decrypt stream (with fallback to share/track if needed)
        if let entry = selectedEntry, !entry.candidateURLs.isEmpty {
            let rawBytes = try await downloadFromCandidateMirrors(entry.candidateURLs)
            let decryptedBytes: Data
            if entry.encryptInfo?.encrypt == true,
               let spadeB64 = entry.encryptInfo?.spadeA, !spadeB64.isEmpty {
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
                activeQuality: selectedQuality,
                availableQualities: availableQualities,
                bitrate: entry.videoMeta?.bitrate ?? 256_000,
                codec: entry.videoMeta?.codecType ?? "aac",
                trackMetadata: resp.track,
                lyricLines: lyricLines,
                isPureMusic: isPure
            )
        }

        // Public Douyin/Qishui share page fallback (`_ROUTER_DATA` unencrypted `douyinvod.com` URL)
        if let fallbackURL = try await resolvePublicShareFallbackURL(trackID: trackID) {
            let bytes = try await downloadFromCandidateMirrors([fallbackURL])
            try bytes.write(to: targetFile, options: .atomic)
            return ResolvedQishuiPlayback(
                trackID: trackID,
                localFileURL: targetFile,
                activeQuality: .medium,
                availableQualities: [.medium],
                bitrate: 128_000,
                codec: "aac",
                trackMetadata: resp.track,
                lyricLines: lyricLines,
                isPureMusic: isPure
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

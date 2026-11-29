import Foundation
import Support

/// Metadata for a Douyin Video Compilation / Series (`合集 · 选集`, e.g. `土耳其合集 · 232集`) synced into Qishui `听抖音` / `听视频`.
public struct QipaoDouyinMixInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { mixID }
    public let mixID: String
    public let mixName: String
    public let desc: String?
    public let coverURL: URL?
    public var currentEpisode: Int
    public var totalEpisodes: Int

    public init(
        mixID: String,
        mixName: String,
        desc: String? = nil,
        coverURL: URL? = nil,
        currentEpisode: Int,
        totalEpisodes: Int
    ) {
        self.mixID = mixID
        self.mixName = mixName
        self.desc = desc
        self.coverURL = coverURL
        self.currentEpisode = max(1, currentEpisode)
        self.totalEpisodes = max(1, max(currentEpisode, totalEpisodes))
    }

    public var localizedMixName: String {
        QipaoL10n.currentLanguage() == .zhHant ? QipaoL10n.toTraditionalChinese(mixName) : mixName
    }
}

/// One episode inside a Douyin Compilation / Series (`第 187 集 | 土耳其大叔 沉浸式体验...`, `21:00`, `♡ 7609`).
public struct QipaoDouyinMixEpisode: Equatable, Hashable, Identifiable, Sendable {
    public var id: String { track.id }
    public let episodeNumber: Int
    public let mixID: String
    public let mixName: String
    public let totalEpisodes: Int
    public let diggCount: Int
    public let commentCount: Int
    public let track: QipaoTrack

    public init(
        episodeNumber: Int,
        mixID: String,
        mixName: String,
        totalEpisodes: Int,
        diggCount: Int,
        commentCount: Int,
        track: QipaoTrack
    ) {
        self.episodeNumber = episodeNumber
        self.mixID = mixID
        self.mixName = mixName
        self.totalEpisodes = totalEpisodes
        self.diggCount = diggCount
        self.commentCount = commentCount
        self.track = track
    }
}

public struct QipaoDouyinMixPage: Sendable {
    public let episodes: [QipaoDouyinMixEpisode]
    public let nextCursor: Int
    public let hasMore: Bool

    public init(episodes: [QipaoDouyinMixEpisode], nextCursor: Int, hasMore: Bool) {
        self.episodes = episodes
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }
}

/// Resolves Douyin video compilation (`合集`) metadata (`iesdouyin.com/share/video/{id}/`) and paginated episode lists
/// (`iesdouyin.com/web/api/mix/item/list/?mix_id=...&count=...&cursor=...`), registering direct unencrypted MP4 streams
/// in `QipaoDirectStreamRegistry.shared` so every episode plays immediately in Cinema or Audio-Only mode.
public actor QipaoDouyinMixService {
    public static let shared = QipaoDouyinMixService()

    private static let mobileSafariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    private let session: URLSession
    /// Caches `videoID -> Optional<QipaoDouyinMixInfo>` (`Optional.some(nil)` caches confirmed non-mix videos).
    private var videoMixCache: [String: QipaoDouyinMixInfo?] = [:]
    private var inFlightMixLookups: [String: Task<QipaoDouyinMixInfo?, Never>] = [:]

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: cfg)
    }

    public func cachedMixInfo(for videoID: String) -> QipaoDouyinMixInfo? {
        videoMixCache[videoID] ?? nil
    }

    public func registerKnownEpisodeMix(_ info: QipaoDouyinMixInfo, for videoID: String) {
        guard !videoID.isEmpty else { return }
        videoMixCache[videoID] = info
    }

    /// Inspects whether `videoID` belongs to a Douyin Compilation / Series (`mix_info`) and returns its `QipaoDouyinMixInfo`.
    public func resolveMixInfo(videoID: String) async -> QipaoDouyinMixInfo? {
        guard !videoID.isEmpty, !videoID.hasPrefix("local:"), !videoID.hasPrefix("aicreate_") else { return nil }
        if let cachedEntry = videoMixCache[videoID] {
            return cachedEntry
        }
        if let inflight = inFlightMixLookups[videoID] {
            return await inflight.value
        }

        let task = Task<QipaoDouyinMixInfo?, Never> {
            await self.performResolveMixInfo(videoID: videoID)
        }
        inFlightMixLookups[videoID] = task
        let result = await task.value
        inFlightMixLookups.removeValue(forKey: videoID)
        videoMixCache[videoID] = result
        return result
    }

    /// Fetches a page of episodes from `mixID` starting at 0-based `cursor` (e.g. `cursor = 0` for Ep 1+, `cursor = 180` for Ep 181+).
    public func fetchEpisodes(
        mixInfo: QipaoDouyinMixInfo,
        cursor: Int,
        count: Int = 30
    ) async throws -> QipaoDouyinMixPage {
        let safeCursor = max(0, cursor)
        let safeCount = min(max(1, count), 50)
        guard let url = URL(
            string: "https://www.iesdouyin.com/web/api/mix/item/list/?mix_id=\(mixInfo.mixID)&count=\(safeCount)&cursor=\(safeCursor)"
        ) else {
            return QipaoDouyinMixPage(episodes: [], nextCursor: safeCursor, hasMore: false)
        }

        var req = URLRequest(url: url)
        req.setValue(Self.mobileSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.iesdouyin.com/", forHTTPHeaderField: "Referer")
        let (data, _) = try await session.data(for: req)

        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return QipaoDouyinMixPage(episodes: [], nextCursor: safeCursor, hasMore: false)
        }

        let rawList = (root["aweme_list"] as? [[String: Any]]) ?? []
        let nextCursor = Self.flexInt(root["cursor"]) ?? (safeCursor + rawList.count)
        let hasMore = Self.flexBool(root["has_more"]) ?? false

        var parsedEpisodes: [QipaoDouyinMixEpisode] = []
        parsedEpisodes.reserveCapacity(rawList.count)

        for (offset, item) in rawList.enumerated() {
            guard let ep = Self.parseAwemeEpisode(
                item,
                fallbackEpisodeNumber: safeCursor + offset + 1,
                parentMix: mixInfo
            ) else { continue }
            videoMixCache[ep.track.id] = QipaoDouyinMixInfo(
                mixID: mixInfo.mixID,
                mixName: mixInfo.mixName,
                desc: mixInfo.desc,
                coverURL: mixInfo.coverURL,
                currentEpisode: ep.episodeNumber,
                totalEpisodes: max(mixInfo.totalEpisodes, ep.totalEpisodes)
            )
            parsedEpisodes.append(ep)
        }

        return QipaoDouyinMixPage(
            episodes: parsedEpisodes,
            nextCursor: nextCursor,
            hasMore: hasMore
        )
    }

    // MARK: - Internal Parsing

    private func performResolveMixInfo(videoID: String) async -> QipaoDouyinMixInfo? {
        guard let url = URL(string: "https://www.iesdouyin.com/share/video/\(videoID)/") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(Self.mobileSafariUA, forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: req), !data.isEmpty else {
            return nil
        }
        let html = String(decoding: data, as: UTF8.self)
        guard let markerRange = html.range(of: "_ROUTER_DATA = "),
              let endRange = html[markerRange.upperBound...].range(of: "</script>") else {
            return nil
        }
        let jsonString = String(html[markerRange.upperBound..<endRange.lowerBound])
        guard let routerObj = (try? JSONSerialization.jsonObject(with: Data(jsonString.utf8))) as? [String: Any],
              let loaderData = routerObj["loaderData"] as? [String: Any] else {
            return nil
        }

        for (_, pageVal) in loaderData {
            guard let pageDict = pageVal as? [String: Any],
                  let vInfo = pageDict["videoInfoRes"] as? [String: Any],
                  let itemList = vInfo["item_list"] as? [[String: Any]],
                  let item0 = itemList.first else {
                continue
            }

            // Also register direct video stream fallback for the seed video if not yet registered!
            if QipaoDirectStreamRegistry.shared.entry(for: videoID) == nil {
                _ = Self.registerDirectVideoStreamsIfPresent(from: item0, videoID: videoID, existingMetadata: nil)
            }

            guard let mixDict = item0["mix_info"] as? [String: Any] else {
                continue
            }
            let mixID = Self.flexString(mixDict["mix_id"]) ?? ""
            let mixName = (mixDict["mix_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !mixID.isEmpty, !mixName.isEmpty else {
                continue
            }
            let desc = (mixDict["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let statis = (mixDict["statis"] as? [String: Any]) ?? [:]
            let curEp = Self.flexInt(statis["current_episode"]) ?? 1
            let totalEp = Self.flexInt(statis["updated_to_episode"]) ?? curEp
            let coverURL: URL? = {
                if let cov = mixDict["cover_url"] as? [String: Any],
                   let urls = cov["url_list"] as? [String],
                   let first = urls.first(where: { !$0.isEmpty }) {
                    return URL(string: first)
                }
                return nil
            }()
            return QipaoDouyinMixInfo(
                mixID: mixID,
                mixName: mixName,
                desc: desc,
                coverURL: coverURL,
                currentEpisode: curEp,
                totalEpisodes: totalEp
            )
        }
        return nil
    }

    private static func parseAwemeEpisode(
        _ item: [String: Any],
        fallbackEpisodeNumber: Int,
        parentMix: QipaoDouyinMixInfo
    ) -> QipaoDouyinMixEpisode? {
        let videoID = flexString(item["aweme_id"]) ?? flexString(item["item_id"]) ?? ""
        guard !videoID.isEmpty else { return nil }

        let mixDict = (item["mix_info"] as? [String: Any]) ?? [:]
        let statis = (mixDict["statis"] as? [String: Any]) ?? [:]
        let epNum = flexInt(statis["current_episode"]) ?? fallbackEpisodeNumber
        let totalEp = flexInt(statis["updated_to_episode"]) ?? parentMix.totalEpisodes

        let itemStats = (item["statistics"] as? [String: Any]) ?? [:]
        let diggCount = flexInt(itemStats["digg_count"]) ?? 0
        let commentCount = flexInt(itemStats["comment_count"]) ?? 0
        let shareCount = flexInt(itemStats["share_count"]) ?? 0

        let vidDict = (item["video"] as? [String: Any]) ?? [:]
        let durationMs = flexInt(vidDict["duration"]) ?? flexInt(item["duration"]) ?? 0
        let width = flexInt(vidDict["width"])
        let height = flexInt(vidDict["height"])
        let vid = flexString(vidDict["vid"])

        let rawCaption = ((item["item_title"] as? String)?.isEmpty == false ? (item["item_title"] as? String) : nil)
            ?? (item["desc"] as? String)
            ?? parentMix.mixName
        let cleaned = QipaoVideo.cleanCaption(rawCaption)

        // Author -> QipaoArtist (`isPureUserCreator` via `userInfo`)
        let authorDict = (item["author"] as? [String: Any]) ?? [:]
        let authorUID = flexString(authorDict["uid"]) ?? flexString(item["author_user_id"]) ?? ""
        let authorName = (authorDict["nickname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let authorAvatarURLs: [String] = {
            if let av = (authorDict["avatar_medium"] as? [String: Any]) ?? (authorDict["avatar_thumb"] as? [String: Any]),
               let list = av["url_list"] as? [String] {
                return list.filter { !$0.isEmpty }
            }
            return []
        }()
        let avatarInfo = authorAvatarURLs.isEmpty ? nil : QipaoURLInfo(urls: authorAvatarURLs)
        let creatorInfo = authorUID.isEmpty ? nil : QipaoArtistUserInfo(
            id: authorUID,
            nickname: authorName,
            mediumAvatarURL: avatarInfo
        )
        let artists: [QipaoArtist] = authorName.isEmpty ? [] : [
            QipaoArtist(
                id: "",
                name: authorName,
                urlAvatar: avatarInfo,
                userInfo: creatorInfo
            )
        ]

        // Cover URLs: prefer `video.origin_cover` / `video.cover` / `Cover`, preferring `p3-sign` / `p11-sign`
        var coverURLs: [String] = []
        for candidate in [
            vidDict["origin_cover"] as? [String: Any],
            vidDict["cover"] as? [String: Any],
            item["Cover"] as? [String: Any]
        ] {
            if let list = candidate?["url_list"] as? [String] {
                for u in list where !u.isEmpty && !coverURLs.contains(u) {
                    coverURLs.append(u)
                }
            }
        }
        let coverInfo = coverURLs.isEmpty ? nil : QipaoURLInfo(urls: coverURLs)

        // Extract Douyin `chapter_list` if present (`desc` + `timestamp` in seconds)
        var chapterNodes: [QipaoVideoNode] = []
        if let chList = item["chapter_list"] as? [[String: Any]] {
            for ch in chList {
                if let tsSec = flexInt(ch["timestamp"]),
                   let chTitle = (ch["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !chTitle.isEmpty {
                    chapterNodes.append(QipaoVideoNode(type: 1, start: tsSec * 1000, duration: nil, title: chTitle))
                }
            }
        }

        let track = QipaoTrack(
            id: videoID,
            name: cleaned.title.isEmpty ? "第 \(epNum) 集 · \(parentMix.mixName)" : cleaned.title,
            subName: cleaned.subtitle,
            mediaType: "ugc_video",
            durationMs: durationMs > 0 ? durationMs : nil,
            album: nil,
            artists: artists.isEmpty ? nil : artists,
            vid: vid,
            directCoverURL: coverInfo,
            state: nil,
            stats: QipaoTrackStats(
                countCollected: diggCount,
                countComment: commentCount,
                countShared: shareCount
            ),
            chorus: nil,
            nodes: chapterNodes.isEmpty ? nil : chapterNodes,
            bitRates: nil,
            labelInfo: nil,
            videoWidth: width,
            videoHeight: height,
            rawDescription: rawCaption
        )

        _ = registerDirectVideoStreamsIfPresent(from: item, videoID: videoID, existingMetadata: track)

        return QipaoDouyinMixEpisode(
            episodeNumber: epNum,
            mixID: parentMix.mixID,
            mixName: parentMix.mixName,
            totalEpisodes: totalEp,
            diggCount: diggCount,
            commentCount: commentCount,
            track: track
        )
    }

    @discardableResult
    private static func registerDirectVideoStreamsIfPresent(
        from item: [String: Any],
        videoID: String,
        existingMetadata: QipaoTrack?
    ) -> [QipaoVideoStreamEntry] {
        guard let vidDict = item["video"] as? [String: Any] else { return [] }
        var entries: [QipaoVideoStreamEntry] = []

        if let bitRates = vidDict["bit_rate"] as? [[String: Any]] {
            for br in bitRates {
                guard let playAddr = br["play_addr"] as? [String: Any],
                      let urls = playAddr["url_list"] as? [String],
                      !urls.isEmpty else { continue }
                let httpsURLs = urls.map { $0.replacingOccurrences(of: "http://", with: "https://") }
                let bps = flexInt(br["bit_rate"]) ?? 800_000
                let gear = (br["gear_name"] as? String) ?? "highest"
                let qualityName: String = {
                    if gear.contains("1080") || bps >= 1_500_000 { return "highest" }
                    if gear.contains("720") || bps >= 800_000 { return "higher" }
                    return "high"
                }()
                entries.append(
                    QipaoVideoStreamEntry(
                        mainURL: httpsURLs.first,
                        backupURL: httpsURLs.count > 1 ? httpsURLs[1] : nil,
                        backupURL1: httpsURLs.count > 2 ? httpsURLs[2] : nil,
                        videoMeta: QipaoVideoMeta(
                            quality: qualityName,
                            vtype: "mp4",
                            bitrate: bps,
                            codecType: (br["is_h265"] as? Int == 1) ? "h265" : "h264",
                            size: flexInt64(playAddr["data_size"]),
                            fileHash: playAddr["file_hash"] as? String
                        ),
                        encryptInfo: nil
                    )
                )
            }
        }

        if entries.isEmpty,
           let playAddr = vidDict["play_addr"] as? [String: Any],
           let urls = playAddr["url_list"] as? [String],
           !urls.isEmpty {
            let httpsURLs = urls.map { $0.replacingOccurrences(of: "http://", with: "https://") }
            entries.append(
                QipaoVideoStreamEntry(
                    mainURL: httpsURLs.first,
                    backupURL: httpsURLs.count > 1 ? httpsURLs[1] : nil,
                    backupURL1: httpsURLs.count > 2 ? httpsURLs[2] : nil,
                    videoMeta: QipaoVideoMeta(
                        quality: "highest",
                        vtype: "mp4",
                        bitrate: 1_200_000,
                        codecType: "h264",
                        size: flexInt64(playAddr["data_size"]),
                        fileHash: playAddr["file_hash"] as? String
                    ),
                    encryptInfo: nil
                )
            )
        }

        if !entries.isEmpty {
            let existing = QipaoDirectStreamRegistry.shared.entry(for: videoID)
            QipaoDirectStreamRegistry.shared.register(
                trackID: videoID,
                previewURL: entries.first?.candidateURLs.first,
                playerInfos: existing?.playerInfos ?? [],
                directVideoEntries: entries,
                plainLyrics: existing?.plainLyrics,
                isVideo: true,
                trackMetadata: existingMetadata ?? existing?.trackMetadata
            )
        }
        return entries
    }

    private static func flexString(_ any: Any?) -> String? {
        if let s = any as? String, !s.isEmpty { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    private static func flexInt(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String, let p = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return p }
        return nil
    }

    private static func flexInt64(_ any: Any?) -> Int64? {
        if let i = any as? Int64 { return i }
        if let n = any as? NSNumber { return n.int64Value }
        if let s = any as? String, let p = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return p }
        return nil
    }

    private static func flexBool(_ any: Any?) -> Bool? {
        if let b = any as? Bool { return b }
        if let i = any as? Int { return i != 0 }
        if let n = any as? NSNumber { return n.intValue != 0 }
        if let s = any as? String {
            switch s.lowercased() {
            case "true", "1": return true
            case "false", "0": return false
            default: return nil
            }
        }
        return nil
    }
}

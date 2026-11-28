import Foundation
import QishuiCore
import Support

/// Unified contract consumed by `Player`, `CoverArtwork`, `DesktopTrackRow`, `DesktopMediaCard`,
/// `DesktopQueuePane`, and `DesktopFloatingLyricsController`.
protocol Playable {
    var uniqueId: String { get }
    var chatId: Int64 { get }
    var messageId: Int64 { get }
    var date: Int64 { get }
    var fileId: Int { get }
    var localPath: String? { get }
    var isDownloaded: Bool { get }
    var duration: Int? { get }
    var size: Int64 { get }
    var displayTitle: String { get }
    var displayPerformer: String { get }
    var fileName: String { get }
    var fileExtension: String { get }
    var mimeType: String { get }
    var miniArtwork: Data? { get }
    var coverFileId: Int? { get }
    /// Holds the HTTPS cover URL (for Qishui songs) or local cover token.
    var coverUniqueId: String? { get }
    /// Whether Qishui marks this track as `only_vip_playable`.
    var isVIPTrack: Bool { get }
    /// Whether Qishui marks this track as AI-generated (`AI 创作`).
    var isAITrack: Bool { get }
    /// Whether Qishui marks this track as `原唱` (`label_info.is_original`).
    var isOriginalTrack: Bool { get }
    /// Underlying Qishui media type (`"track"`, `"ugc_clip"`, `"ugc_video"`, `"mv"`).
    var qishuiMediaType: String { get }
    /// Chorus / highlight segment `(startSeconds, durationSeconds)` when available.
    var chorusSegment: (start: TimeInterval, duration: TimeInterval)? { get }
    /// High-resolution (`1200px`) cover URL for full-screen Lightbox inspection & saving.
    var highResCoverURL: URL? { get }
    /// Natural video width/height aspect ratio (`W / H`) when known from Qishui video metadata.
    var metadataVideoAspect: CGFloat? { get }
}

extension StoreTrack: Playable {
    var isVIPTrack: Bool {
        chatId == 386_088 && fileId == 2
    }

    var isAITrack: Bool {
        mimeType.contains(";ai=1")
            || title.contains("（AI）")
            || title.contains("(AI版)")
    }

    var isOriginalTrack: Bool {
        mimeType.contains(";orig=1")
    }

    var highResCoverURL: URL? {
        guard let raw = coverUniqueId, !raw.isEmpty else { return nil }
        let upgraded = raw
            .replacingOccurrences(of: "640x640", with: "1200x1200")
            .replacingOccurrences(of: "600x600", with: "1200x1200")
            .replacingOccurrences(of: "320x320", with: "1200x1200")
        return URL(string: upgraded) ?? URL(string: raw)
    }

    var metadataVideoAspect: CGFloat? {
        guard let range = mimeType.range(of: "vaspect=") else { return nil }
        let tail = String(mimeType[range.upperBound...])
        let token = tail.split(separator: ";").first.map(String.init) ?? ""
        let parts = token.split(separator: ",")
        guard parts.count == 2,
              let w = Double(parts[0]),
              let h = Double(parts[1]),
              w > 1, h > 1 else {
            return nil
        }
        return CGFloat(min(max(w / h, 0.45), 2.6))
    }

    var qishuiMediaType: String {
        if let range = mimeType.range(of: "qishui=") {
            let tail = String(mimeType[range.upperBound...])
            let token = tail.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !token.isEmpty { return token }
        }
        if mimeType.hasPrefix("video/") || fileName.lowercased().hasSuffix(".mp4") {
            return "ugc_video"
        }
        return "track"
    }

    var chorusSegment: (start: TimeInterval, duration: TimeInterval)? {
        guard let range = mimeType.range(of: "chorus=") else { return nil }
        let tail = String(mimeType[range.upperBound...])
        let token = tail.split(separator: ";").first.map(String.init) ?? ""
        let parts = token.split(separator: ",")
        guard parts.count == 2,
              let startMs = Double(parts[0]),
              let durMs = Double(parts[1]),
              startMs >= 0,
              durMs > 1_000 else {
            return nil
        }
        return (startMs / 1000.0, durMs / 1000.0)
    }
    var isDownloaded: Bool {
        guard let localPath, !localPath.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: localPath)
    }

    var displayTitle: String {
        title.isEmpty ? (fileName as NSString).deletingPathExtension : title
    }

    var displayPerformer: String { performer }

    var fileExtension: String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return ext.isEmpty ? "m4a" : ext
    }
}

extension QishuiTrack: Playable {
    var uniqueId: String { id }
    var chatId: Int64 { 386_088 }
    var messageId: Int64 { Int64(id.suffix(12)) ?? 0 }
    var date: Int64 { album?.releaseDate ?? 0 }
    var fileId: Int { 1 }
    var localPath: String? { nil }
    var isDownloaded: Bool { false }
    var duration: Int? { durationSeconds }
    var size: Int64 { bitRates?.compactMap(\.size).max() ?? 0 }
    var displayTitle: String { name }
    var displayPerformer: String { artistDisplayName }
    var fileName: String { albumDisplayName }
    var fileExtension: String { isVideoEntity ? "mp4" : "m4a" }
    var mimeType: String { isVideoEntity ? "video/mp4;qishui=\(effectiveMediaType)" : "audio/mp4;qishui=\(effectiveMediaType)" }
    var miniArtwork: Data? { nil }
    var coverFileId: Int? { coverUniqueId != nil ? 1 : nil }
    var coverUniqueId: String? { coverURL(sidePixels: 640)?.absoluteString }
    var isVIPTrack: Bool { isVIPOnly }
    var isAITrack: Bool { isAICreated }
    var isOriginalTrack: Bool { isOriginalSong }
    var qishuiMediaType: String { effectiveMediaType }
    var highResCoverURL: URL? { coverURL(sidePixels: 1200) }
    var metadataVideoAspect: CGFloat? {
        guard let w = videoWidth, let h = videoHeight, w > 1, h > 1 else { return nil }
        return CGFloat(min(max(Double(w) / Double(h), 0.45), 2.6))
    }
    var chorusSegment: (start: TimeInterval, duration: TimeInterval)? {
        guard let s = chorus?.startTimeMs, let d = chorus?.durationMs, s >= 0, d > 1_000 else {
            return nil
        }
        return (Double(s) / 1000.0, Double(d) / 1000.0)
    }
}

extension StoreTrack {
    init(_ track: any Playable) {
        self.init(
            uniqueId: track.uniqueId,
            chatId: track.chatId,
            messageId: track.messageId,
            fileId: track.fileId,
            coverFileId: track.coverFileId,
            title: track.displayTitle,
            performer: track.displayPerformer,
            fileName: track.fileName,
            duration: track.duration,
            size: track.size,
            date: track.date,
            localPath: track.isDownloaded ? track.localPath : nil,
            miniArtwork: track.miniArtwork,
            coverUniqueId: track.coverUniqueId,
            mimeType: track.mimeType
        )
    }
}

extension Playable {
    var isVideoMedia: Bool {
        let mt = qishuiMediaType
        return mt == "ugc_video" || mt == "mv"
    }

    var albumSubtitle: String? {
        let raw = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        guard !raw.isEmpty,
              !lower.hasSuffix(".m4a"),
              !lower.hasSuffix(".mp4"),
              !lower.hasSuffix(".mp3") else {
            return nil
        }
        return raw
    }

    var previewLine: String {
        let performer = displayPerformer
        if let album = albumSubtitle, !album.isEmpty, album != displayTitle {
            return performer.isEmpty ? album : "\(performer) · \(album)"
        }
        return performer
    }

    var headline: String {
        if let seconds = MediaClock.duration(duration) { return seconds }
        let ext = fileExtension.uppercased()
        return ext.isEmpty ? "—" : ext
    }
}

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
}

extension StoreTrack: Playable {
    var isVIPTrack: Bool {
        chatId == 386_088 && fileId == 2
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
    var fileExtension: String { "m4a" }
    var mimeType: String { "audio/mp4" }
    var miniArtwork: Data? { nil }
    var coverFileId: Int? { coverUniqueId != nil ? 1 : nil }
    var coverUniqueId: String? { coverURL(sidePixels: 640)?.absoluteString }
    var isVIPTrack: Bool { isVIPOnly }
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
    var albumSubtitle: String? {
        let raw = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.lowercased().hasSuffix(".m4a"), !raw.lowercased().hasSuffix(".mp3") else {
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

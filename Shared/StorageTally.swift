import Foundation
import QishuiCore
import Support

struct DoniStorage: Equatable, Sendable {
    /// Cached Qishui decrypted audio streams in `Caches/QishuiMac/AudioStreamCache`.
    var streamCacheBytes: Int64
    /// Offline songs downloaded or imported by the user in `Application Support/QishuiMac/Downloads` + `Music`.
    var offlineBytes: Int64
    /// Cached high-resolution cover artwork and user avatars.
    var pictureBytes: Int64
    /// SQLite library database and custom playlist covers.
    var libraryBytes: Int64
    var deviceTotalBytes: Int64?
    var deviceFreeBytes: Int64?

    var managedBytes: Int64 {
        streamCacheBytes + offlineBytes + pictureBytes + libraryBytes
    }

    var reclaimableBytes: Int64 { streamCacheBytes + pictureBytes }
}

enum StorageTally {
    static func measure() async -> DoniStorage {
        await Task.detached(priority: .utility) {
            let capacity = DiskUsage.deviceCapacity()
            return DoniStorage(
                streamCacheBytes: DiskUsage.bytes(at: QishuiAudioResolverService.streamCacheDirectory),
                offlineBytes: DiskUsage.bytes(at: QishuiAudioResolverService.offlineDownloadsDirectory)
                    + DiskUsage.bytes(at: Library.musicDirectory),
                pictureBytes: DiskUsage.bytes(at: CoverArtwork.sourceDirectory),
                libraryBytes: StorageTally.libraryDatabaseBytes()
                    + DiskUsage.bytes(at: Library.coverDirectory),
                deviceTotalBytes: capacity.total,
                deviceFreeBytes: capacity.available
            )
        }.value
    }

    @MainActor
    static func clearPictures(_ artwork: CoverArtwork) -> Int64 {
        artwork.clearCache()
    }

    static func clearStreamCache() -> Int64 {
        QishuiAudioResolverService.clearStreamCache()
    }

    private nonisolated static func libraryDatabaseBytes() -> Int64 {
        ["library.db", "library.db-wal", "library.db-shm"].reduce(Int64(0)) { total, name in
            total + DiskUsage.bytes(at: Library.supportDirectory.appendingPathComponent(name))
        }
    }
}

enum StorageCleanup: String, CaseIterable, Identifiable {
    case pictures
    case streamCache
    case downloads

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pictures: return "Xoá cache ảnh bìa?"
        case .streamCache: return "Xoá bộ đệm phát trực tuyến?"
        case .downloads: return "Xoá nhạc đã tải offline?"
        }
    }

    var confirmTitle: String {
        switch self {
        case .pictures: return "Xoá cache ảnh"
        case .streamCache: return "Xoá bộ đệm"
        case .downloads: return "Xoá nhạc đã tải"
        }
    }

    var confirmMessage: String {
        switch self {
        case .pictures:
            return "Ảnh bìa album, danh sách phát và nghệ sĩ từ Qishui sẽ được tải lại tự động khi hiển thị."
        case .streamCache:
            return "Các file âm thanh giải mã tạm trong Caches sẽ được dọn sạch mà không ảnh hưởng tới nhạc đã tải offline."
        case .downloads:
            return "Các bài hát Qishui đã lưu offline trên máy sẽ bị xoá, nhưng vẫn giữ nguyên trong Yêu thích và Danh sách phát."
        }
    }
}

import Foundation
import QipaoCore
import Support

struct QipaoStorage: Equatable, Sendable {
    // 在线播放临时解密音频缓存占用字节数
    var streamCacheBytes: Int64
    // 用户下载或导入的本地离线歌曲占用字节数
    var offlineBytes: Int64
    // 封面原图与用户头像缓存占用字节数
    var pictureBytes: Int64
    // 本地资料库文件与自定义歌单封面占用字节数
    var libraryBytes: Int64
    var deviceTotalBytes: Int64?
    var deviceFreeBytes: Int64?

    var managedBytes: Int64 {
        streamCacheBytes + offlineBytes + pictureBytes + libraryBytes
    }

    var reclaimableBytes: Int64 { streamCacheBytes + pictureBytes }
}

enum StorageTally {
    // 在后台异步统计各类缓存与资料库目录的磁盘占用
    static func measure() async -> QipaoStorage {
        await measureOffMain()
    }

    private nonisolated static func measureOffMain() async -> QipaoStorage {
        let capacity = DiskUsage.deviceCapacity()
        return QipaoStorage(
            streamCacheBytes: DiskUsage.bytes(at: QipaoAudioResolverService.streamCacheDirectory),
            offlineBytes: DiskUsage.bytes(at: QipaoAudioResolverService.offlineDownloadsDirectory)
                + DiskUsage.bytes(at: Library.musicDirectory),
            pictureBytes: DiskUsage.bytes(at: CoverArtwork.sourceDirectory),
            libraryBytes: StorageTally.libraryDatabaseBytes()
                + DiskUsage.bytes(at: Library.coverDirectory),
            deviceTotalBytes: capacity.total,
            deviceFreeBytes: capacity.available
        )
    }

    @MainActor
    static func clearPictures(_ artwork: CoverArtwork) -> Int64 {
        artwork.clearCache()
    }

    static func clearStreamCache() -> Int64 {
        QipaoAudioResolverService.clearStreamCache()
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
        case .pictures: return tr("清除封面与头像缓存？")
        case .streamCache: return tr("清除在线试听缓存？")
        case .downloads: return tr("删除已下载歌曲？")
        }
    }

    var confirmTitle: String {
        switch self {
        case .pictures: return tr("清除图片缓存")
        case .streamCache: return tr("清除试听缓存")
        case .downloads: return tr("删除下载歌曲")
        }
    }

    var confirmMessage: String {
        switch self {
        case .pictures:
            return tr("专辑、歌单与歌手封面将在下次浏览时自动从汽水音乐服务器重新加载。")
        case .streamCache:
            return tr("临时解密的在线播放音频缓存将被清理，已下载的离线歌曲不受影响。")
        case .downloads:
            return tr("已保存在本机的离线歌曲文件将被删除，但仍保留在「我喜欢的音乐」和「歌单」中。")
        }
    }
}

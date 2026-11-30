import Foundation

/// 按文件系统真实分配块字节数统计缓存目录与设备容量的工具
public enum DiskUsage {
    /// 统计单个文件或整个目录下所有常规文件的已分配磁盘字节总数
    public static func bytes(at url: URL, fileManager: FileManager = .default) -> Int64 {
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        if let size = allocated(of: url) { return size }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            total += allocated(of: fileURL) ?? 0
        }
        return total
    }

    /// 删除指定文件或目录并返回实际释放的字节数
    @discardableResult
    public static func clear(_ url: URL, fileManager: FileManager = .default) -> Int64 {
        guard fileManager.fileExists(atPath: url.path) else { return 0 }
        let freed = bytes(at: url, fileManager: fileManager)
        try? fileManager.removeItem(at: url)
        return fileManager.fileExists(atPath: url.path) ? 0 : freed
    }

    /// 清空目录内全部子项但保留根目录本身并返回释放的字节数
    @discardableResult
    public static func clearContents(_ url: URL, fileManager: FileManager = .default) -> Int64 {
        let freed = bytes(at: url, fileManager: fileManager)
        guard let children = try? fileManager.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil
        ) else { return 0 }
        for child in children {
            try? fileManager.removeItem(at: child)
        }
        let left = (try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        return left.isEmpty ? freed : 0
    }

    /// 查询当前应用所在磁盘卷的总容量与可用剩余空间
    public static func deviceCapacity() -> (total: Int64?, available: Int64?) {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(
            forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        )
        return (values?.volumeTotalCapacity.map(Int64.init),
                values?.volumeAvailableCapacityForImportantUsage)
    }

    private static let keys: Set<URLResourceKey> = [
        .fileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey, .totalFileAllocatedSizeKey
    ]

    /// 读取单个常规文件的真实分配字节数，目录返回空值以便递归遍历
    private static func allocated(of url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isRegularFile == true else { return nil }
        return Int64(values.totalFileAllocatedSize
            ?? values.fileAllocatedSize
            ?? values.fileSize ?? 0)
    }
}

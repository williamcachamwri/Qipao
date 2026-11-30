import Foundation

/// 单首曲目的磁盘缓存占用与最近收听时间记录模型
public struct AudioCacheRow: Sendable, Equatable {
    public let uniqueId: String
    /// 当前已落盘的完整文件或局部分片字节数
    public let bytes: Int64
    public let isComplete: Bool
    /// 最近一次收听时间，为空表示仅预取未播放的优先淘汰项
    public let lastPlayedAt: Date?
    /// 标记是否为当前正在播放的曲目（播放中曲目严禁被缓存清理淘汰）
    public let isCurrent: Bool

    public init(uniqueId: String, bytes: Int64, isComplete: Bool,
                lastPlayedAt: Date?, isCurrent: Bool = false) {
        self.uniqueId = uniqueId
        self.bytes = max(0, bytes)
        self.isComplete = isComplete
        self.lastPlayedAt = lastPlayedAt
        self.isCurrent = isCurrent
    }
}

/// 在磁盘配额超限时按收听热度决定整曲淘汰集合的缓存清理策略
public enum AudioCachePolicy {
    public static func evictions(_ rows: [AudioCacheRow], quotaBytes: Int64) -> [String] {
        let total = rows.reduce(Int64(0)) { $0 + $1.bytes }
        guard total > quotaBytes else { return [] }

        var freed: Int64 = 0
        var victims: [String] = []
        for row in ranked(rows) {
            victims.append(row.uniqueId)
            freed += row.bytes
            if total - freed <= quotaBytes { break }
        }
        return victims
    }

    /// 按永不淘汰在播曲目、未播放优先、最久未听次之的顺序排列候选淘汰项
    public static func ranked(_ rows: [AudioCacheRow]) -> [AudioCacheRow] {
        rows.filter { !$0.isCurrent }.sorted { left, right in
            switch (left.lastPlayedAt, right.lastPlayedAt) {
            case let (a?, b?):
                if a != b { return a < b }
            case (nil, .some): return true
            case (.some, nil): return false
            case (nil, nil): break
            }
            if left.isComplete != right.isComplete { return !left.isComplete }
            return left.uniqueId < right.uniqueId
        }
    }
}

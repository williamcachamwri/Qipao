import Foundation

/// 表示文件内一段非负起始偏移与字节长度的连续字节区间模型
public struct AudioByteRange: Hashable, Sendable {
    public let offset: Int64
    public let count: Int64

    public init(offset: Int64, count: Int64) {
        self.offset = max(0, offset)
        self.count = max(0, count)
    }

    /// 区间末尾后一字节的绝对偏移位置
    public var end: Int64 { offset + count }

    public var isEmpty: Bool { count == 0 }

    /// 判断两个字节区间是否首尾相接或存在重叠以便合并为单段连续区间
    public func touches(_ other: AudioByteRange) -> Bool {
        offset <= other.end && other.offset <= end
    }
}

/// 维护文件内已就绪且互不重叠有序字节区间的集合模型
public struct AudioReadyRanges: Sendable {
    /// 始终保持升序且互不相邻或重叠的已就绪字节区间数组
    public private(set) var spans: [AudioByteRange] = []

    public init() {}

    public init(_ spans: [AudioByteRange]) {
        for span in spans { mark(span) }
    }

    /// 计算从指定偏移起可连续无空洞读取的最大字节长度
    public func contiguous(at offset: Int64) -> Int64 {
        for span in spans where span.offset <= offset && offset < span.end {
            return span.end - offset
        }
        return 0
    }

    public var totalBytes: Int64 { spans.reduce(0) { $0 + $1.count } }

    /// 查找指定终点前首个尚未下载的字节空洞起始偏移
    public func firstGap(before end: Int64) -> Int64? {
        var walked: Int64 = 0
        for span in spans {
            if span.offset >= end { break }
            if span.offset > walked { return walked }
            walked = max(walked, min(span.end, end))
        }
        return walked < end ? walked : nil
    }

    public mutating func mark(_ range: AudioByteRange) {
        guard !range.isEmpty else { return }
        // 将所有与新增区间相接或重叠的旧区间折叠合并为单一连续区间
        var merged = range
        var kept: [AudioByteRange] = []
        for span in spans {
            if span.touches(merged) {
                merged = AudioByteRange(offset: min(span.offset, merged.offset),
                                        count: max(span.end, merged.end) - min(span.offset, merged.offset))
            } else {
                kept.append(span)
            }
        }
        kept.append(merged)
        spans = kept.sorted { $0.offset < $1.offset }
    }

    /// 按实际读回的字节数截断并记录已就绪的文件区间
    public mutating func markRead(_ range: AudioByteRange, returned: Int) {
        mark(AudioByteRange(offset: range.offset, count: Int64(max(0, returned))))
    }
}

import Foundation

/// 根据播放进度动态规划音频流预读下载窗口大小与位置的策略模型
public struct AudioWindowPolicy: Sendable {
    /// 底层分片下载网格对齐粒度（六十四千字节）
    public static let partBytes: Int64 = 64 << 10

    /// 预读窗口最小前瞻字节数（一兆字节）
    public static let minimumLeadBytes: Int64 = 1 << 20
    /// 预读窗口最大前瞻字节数上限（十二兆字节）
    public static let maximumLeadBytes: Int64 = 12 << 20
    /// 启动播放所需的首部探测窗口字节数（七百六十八千字节）
    public static let headBytes: Int64 = 768 << 10
    /// 覆盖后置媒体元数据盒所需的尾部探测窗口字节数（一兆字节）
    public static let tailBytes: Int64 = 1 << 20

    /// 随缓冲卡顿自动倍增、随缓冲充裕逐步回落的当前前瞻窗口字节数
    public private(set) var leadBytes: Int64

    /// 上一次已下发的下载窗口区间，用于抑制无位移重复请求
    public private(set) var asked: AudioByteRange?

    public init(leadBytes: Int64 = AudioWindowPolicy.minimumLeadBytes) {
        self.leadBytes = min(Self.maximumLeadBytes, max(Self.minimumLeadBytes, leadBytes))
    }

    /// 将任意字节偏移向下对齐至六十四千字节分片网格边界
    public static func aligned(_ bytes: Int64) -> Int64 {
        max(0, bytes / partBytes * partBytes)
    }

    /// 按播放秒数与平均码率换算并钳制在文件范围内的网格对齐字节偏移
    public static func byteOffset(seconds: Double, bytesPerSecond: Double, fileBytes: Int64) -> Int64 {
        guard fileBytes > 0, seconds > 0, bytesPerSecond > 0 else { return 0 }
        let wanted = Int64(seconds * bytesPerSecond)
        return min(aligned(max(0, wanted - partBytes)), max(0, fileBytes - 1))
    }

    /// 计算当前播放位置应请求的新预读窗口，旧窗口仍覆盖过半时返回空值
    public mutating func window(atSeconds seconds: Double, bytesPerSecond: Double,
                                fileBytes: Int64) -> AudioByteRange? {
        guard fileBytes > 0, bytesPerSecond > 0 else { return nil }
        let playhead = Self.byteOffset(seconds: seconds, bytesPerSecond: bytesPerSecond,
                                       fileBytes: fileBytes)
        if let asked, asked.offset <= playhead, asked.end - playhead > asked.count / 2 { return nil }
        let wanted = AudioByteRange(offset: playhead, count: min(leadBytes, fileBytes - playhead))
        asked = wanted
        return wanted
    }

    /// 生成开播首部窗口及按需附加的文件尾部元数据窗口列表
    public static func head(for fileBytes: Int64, includingTail: Bool) -> [AudioByteRange] {
        guard fileBytes > 0 else { return [] }
        var windows = [AudioByteRange(offset: 0, count: min(headBytes, fileBytes))]
        if includingTail, fileBytes > headBytes * 2 {
            let tail = min(tailBytes, fileBytes - headBytes)
            windows.append(AudioByteRange(offset: fileBytes - tail, count: tail))
        }
        return windows
    }

    /// 为待播队列下一首歌曲生成仅拉取文件首部的轻量级预热窗口
    public static func prefetch(for fileBytes: Int64) -> AudioByteRange {
        AudioByteRange(offset: 0, count: min(headBytes, max(0, fileBytes)))
    }

    /// 记录发生缓冲欠载并将下一次预读前瞻窗口翻倍至上限以内
    public mutating func noteRebuffer() {
        leadBytes = min(Self.maximumLeadBytes, max(leadBytes * 2, Self.minimumLeadBytes))
        // 清空已失效的旧窗口记录以便立即重新下发扩容后的预读请求
        asked = nil
    }

    /// 缓冲充裕量超过前瞻目标两倍以上时温和减半前瞻窗口以节约带宽
    public mutating func noteComfortable(aheadBytes: Int64) {
        guard aheadBytes > leadBytes * 2, leadBytes > Self.minimumLeadBytes else { return }
        leadBytes = max(Self.minimumLeadBytes, leadBytes / 2)
    }

    /// 清空上次请求的窗口记录以便在下载中断恢复后原位重试
    public mutating func forgetAsked() {
        asked = nil
    }
}

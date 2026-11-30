import Foundation

/// 外部歌词查询结果枚举（带时间轴文本、纯文本或无结果）
public enum LyricText: Equatable, Sendable {
    /// 带标准分秒时间戳的滚动歌词文本
    case synced(String)
    /// 无时间轴的纯文本歌词
    case plain(String)
    /// 未查询到可用歌词
    case none
}

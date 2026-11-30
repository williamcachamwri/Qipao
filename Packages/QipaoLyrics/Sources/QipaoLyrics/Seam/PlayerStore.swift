import Foundation
import Observation

/// 歌词模块可见的精简曲目模型，提供曲目标识、标题歌手与分享链接。
public struct Song: Hashable, Sendable {
    public let id: String
    public let name: String
    public let artistText: String
    public let album: Album?

    /// 分享面板附带的曲目文件或网页链接地址。
    public let shareURL: URL

    public init(
        id: String,
        name: String,
        artistText: String,
        album: Album? = nil,
        shareURL: URL
    ) {
        self.id = id
        self.name = name
        self.artistText = artistText
        self.album = album
        self.shareURL = shareURL
    }
}

public struct Album: Hashable, Sendable {
    public let artworkURL: URL?

    public init(artworkURL: URL?) {
        self.artworkURL = artworkURL
    }
}

/// 面向歌词视图暴露的可观察播放状态镜像，隔离外部播放器高频通知并支持帧间进度外推。
@MainActor
@Observable
public final class PlayerStore {
    public var currentSong: Song?
    public var isPlaying = false

    /// 记录最近一次采样时刻的歌曲播放秒数。
    public var progress: TimeInterval = 0 {
        didSet { sampledAt = .now }
    }

    /// 每次手动跳转进度时递增的修订号，用于区分用户跳转与自然播放推进。
    public var seekRevision = 0

    /// 当前音频播放倍速（每秒真实时间对应的歌曲推进秒数）。
    public var rate: Double = 0

    /// 点击歌词行触发跳转播放位置时的回调闭包。
    public var onSeek: ((TimeInterval) -> Void)?

    @ObservationIgnored private var sampledAt = Date()

    public init() {}

    /// 根据最近采样点与当前播放倍速线性外推指定时刻的精确歌曲进度。
    public func estimatedProgress(at date: Date = .now) -> TimeInterval {
        guard isPlaying, rate > 0 else { return progress }
        return progress + date.timeIntervalSince(sampledAt) * rate
    }

    public func seek(to time: TimeInterval) {
        onSeek?(time)
    }
}

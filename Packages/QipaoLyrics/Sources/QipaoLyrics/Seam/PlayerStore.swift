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

    /// 记录最近一次显式同步时刻的歌曲播放秒数。
    public var progress: TimeInterval = 0 {
        didSet {
            let now = Date.now
            anchorProgress = progress
            anchorDate = now
        }
    }

    /// 每次手动跳转进度时递增的修订号，用于区分用户跳转与自然播放推进。
    public var seekRevision = 0

    /// 当前音频播放倍速（每秒真实时间对应的歌曲推进秒数）。
    public var rate: Double = 0 {
        didSet {
            guard oldValue != rate else { return }
            let now = Date.now
            anchorProgress = estimatedProgress(at: now)
            anchorDate = now
        }
    }

    /// 点击歌词行触发跳转播放位置时的回调闭包。
    public var onSeek: ((TimeInterval) -> Void)?

    @ObservationIgnored private var anchorProgress: TimeInterval = 0
    @ObservationIgnored private var anchorDate = Date()

    public init() {}

    /// 平滑锁相校准连续播放时钟，微小漂移渐进收敛且不触发可观察视图重建。
    public func syncClock(
        targetProgress: TimeInterval,
        at date: Date = .now,
        forceSnap: Bool = false
    ) {
        if forceSnap || !isPlaying || rate <= 0 {
            anchorProgress = targetProgress
            anchorDate = date
            if abs(progress - targetProgress) > 0.0005 {
                progress = targetProgress
            }
            return
        }
        let currentEstimate = estimatedProgress(at: date)
        let error = targetProgress - currentEstimate
        if abs(error) > 0.22 {
            anchorProgress = targetProgress
            anchorDate = date
            progress = targetProgress
            seekRevision += 1
        } else {
            // 将采样抖动按比例平滑吸收到非观察锚点，消除逐字扫光跳帧。
            anchorProgress = currentEstimate + error * 0.22
            anchorDate = date
        }
    }

    /// 根据锁相锚点与当前播放倍速外推指定垂直同步时刻的亚毫秒歌曲进度。
    public func estimatedProgress(at date: Date = .now) -> TimeInterval {
        guard isPlaying, rate > 0 else { return anchorProgress }
        return anchorProgress + max(0, date.timeIntervalSince(anchorDate)) * rate
    }

    public func seek(to time: TimeInterval) {
        onSeek?(time)
    }
}

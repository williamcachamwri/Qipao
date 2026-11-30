import QipaoLyrics
import Foundation
import Observation
import SwiftUI

/// 桌面歌词列与宿主状态之间的轻量可观察桥接模型，零拷贝共享播放器、歌词与设置引用。
@Observable
public final class DesktopAppModel {
    /// 可外推帧间精确播放进度的播放器状态镜像引用。
    public var player: PlayerStore

    /// 当前播放曲目的桌面歌词数据模型引用。
    public var lyrics: DesktopLyricsModel

    /// 跨组件共享的歌词视觉与交互偏好设置引用。
    public var settings: AppSettings

    /// 歌词列打开时的初始焦点行标识，避免外层播放器栏订阅高频进度。
    public var currentLyricsFocusID: LyricLine.ID?

    /// 显式传入主线程已构建的状态实例，避免默认参数在非主线程求值触发隔离错误。
    public init(player: PlayerStore,
                lyrics: DesktopLyricsModel,
                settings: AppSettings) {
        self.player = player
        self.lyrics = lyrics
        self.settings = settings
    }
}

/// 桌面歌词列读取的可观察歌词列表、加载态、错误提示与曲目唯一标识容器。
@Observable
public final class DesktopLyricsModel {
    public var lyrics: [LyricLine] = []
    public var isLoading = false
    public var errorMessage: String?
    public var songID: String?

    public init() {}
}

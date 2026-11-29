import Foundation
import Observation
import QipaoCore

enum DesktopSection: String, CaseIterable, Identifiable, Hashable {
    case search
    case home
    case stream
    case listenDouyin
    case discover
    case liked
    case playlists
    case downloaded
    case recent

    var id: Self { self }

    var title: String {
        switch self {
        case .search: tr("搜索")
        case .home: tr("推荐")
        case .stream: tr("漫游")
        case .listenDouyin: tr("听抖音")
        case .discover: tr("发现")
        case .liked: tr("我喜欢的音乐")
        case .playlists: tr("歌单")
        case .downloaded: tr("下载与本地")
        case .recent: tr("历史播放")
        }
    }

    var systemImage: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .stream: "waveform"
        case .listenDouyin: "play.tv"
        case .discover: "sparkles.rectangle.stack"
        case .liked: "heart"
        case .playlists: "music.note.list"
        case .downloaded: "arrow.down.circle"
        case .recent: "clock"
        }
    }

    var alwaysVisible: Bool {
        switch self {
        case .search, .home, .stream, .listenDouyin, .discover, .liked, .playlists, .downloaded: true
        case .recent: false
        }
    }
}

enum DesktopRoute: Hashable {
    case cloudPlaylist(QipaoPlaylist)
    case localPlaylist(Int64)
    case album(QipaoAlbum)
    case artist(QipaoArtist)
    case user(QipaoUserProfile)
    case chart(id: String, title: String, subtitle: String?, tracks: [QipaoTrack])
    case hashtag(id: String?, title: String)
}

struct DesktopPlaylistTarget: Identifiable, Equatable {
    let track: any Playable
    var id: String { track.uniqueId }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct DesktopPosterTarget: Identifiable, Equatable {
    let track: any Playable
    var id: String { track.uniqueId }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

enum DesktopInspector: String, CaseIterable, Identifiable, Hashable {
    case lyrics
    case comments
    case queue

    var id: Self { self }

    var title: String {
        switch self {
        case .lyrics: tr("歌词")
        case .comments: tr("评论")
        case .queue: tr("播放队列")
        }
    }

    var systemImage: String {
        switch self {
        case .lyrics: "text.quote"
        case .comments: "bubble.left.and.bubble.right"
        case .queue: "list.bullet"
        }
    }
}

enum DesktopSheet: Identifiable {
    case account

    var id: String {
        switch self {
        case .account: "account"
        }
    }
}

enum DesktopSettingsTab: String, CaseIterable, Identifiable, Hashable {
    case general = "通用"
    case playback = "播放与歌词"
    case shortcuts = "快捷键"
    case privacy = "隐私"
    case storage = "存储"
    case about = "关于"

    var id: String { rawValue }
    var displayTitle: String { tr(rawValue) }
}

@MainActor
@Observable
final class DesktopUIState {
    var selection: DesktopSection = .home {
        didSet {
            path.removeAll()
            isProfilePresented = false
            profilePath.removeAll()
            isSettingsPresented = false
        }
    }
    var path: [DesktopRoute] = []
    var isProfilePresented = false
    var profilePath: [DesktopRoute] = []
    var isSettingsPresented = false
    var settingsTab: DesktopSettingsTab = .general
    var inspector: DesktopInspector?
    var sheet: DesktopSheet?
    var showsOpenLinkSheet = false
    var showsAIAssistantSheet = false
    var showsAICreationStudioSheet = false
    var showsSongRecognizerSheet = false
    var showsListeningReportSheet = false
    var playlistTarget: DesktopPlaylistTarget?
    var posterTarget: DesktopPosterTarget?
    private(set) var retainedInspector: DesktopInspector = .lyrics
    var isNowPlayingPresented = false
    var isMainWindowOccluded = false
    var isWindowFullScreen = false
    var isSidebarCollapsed = false
    private(set) var tabLeadingInset: CGFloat = 0

    func openLyricPoster(for track: any Playable) {
        posterTarget = DesktopPosterTarget(track: track)
    }

    func setTabLeadingInset(_ inset: CGFloat) {
        guard abs(tabLeadingInset - inset) > 0.5 else { return }
        tabLeadingInset = inset
    }

    func openProfile() {
        isNowPlayingPresented = false
        isSettingsPresented = false
        if isProfilePresented {
            profilePath.removeAll()
        } else {
            isProfilePresented = true
        }
    }

    func dismissProfile() {
        guard isProfilePresented else { return }
        isProfilePresented = false
        profilePath.removeAll()
    }

    func openSettings(tab: DesktopSettingsTab? = nil) {
        isNowPlayingPresented = false
        isProfilePresented = false
        profilePath.removeAll()
        if let tab {
            settingsTab = tab
        }
        isSettingsPresented = true
    }

    func dismissSettings() {
        guard isSettingsPresented else { return }
        isSettingsPresented = false
    }

    func navigate(to route: DesktopRoute) {
        if isSettingsPresented {
            isSettingsPresented = false
        }
        if isProfilePresented {
            profilePath.append(route)
        } else {
            path.append(route)
        }
    }

    func toggleInspector(_ requested: DesktopInspector) {
        if inspector == requested {
            inspector = nil
        } else {
            retainedInspector = requested
            inspector = requested
        }
    }
}

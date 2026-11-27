import Foundation
import Observation
import QishuiCore

enum DesktopSection: String, CaseIterable, Identifiable, Hashable {
    case search
    case home
    case stream
    case discover
    case liked
    case playlists
    case downloaded
    case recent

    var id: Self { self }

    var title: String {
        switch self {
        case .search: "搜索"
        case .home: "推荐"
        case .stream: "漫游"
        case .discover: "发现"
        case .liked: "我喜欢的音乐"
        case .playlists: "歌单"
        case .downloaded: "下载管理"
        case .recent: "历史播放"
        }
    }

    var systemImage: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .stream: "waveform"
        case .discover: "sparkles.rectangle.stack"
        case .liked: "heart"
        case .playlists: "music.note.list"
        case .downloaded: "arrow.down.circle"
        case .recent: "clock"
        }
    }

    var alwaysVisible: Bool {
        switch self {
        case .search, .home, .stream, .discover, .liked, .playlists: true
        case .recent, .downloaded: false
        }
    }
}

enum DesktopRoute: Hashable {
    case cloudPlaylist(QishuiPlaylist)
    case localPlaylist(Int64)
    case album(QishuiAlbum)
    case artist(QishuiArtist)
    case chart(id: String, title: String, subtitle: String?, tracks: [QishuiTrack])
}

struct DesktopPlaylistTarget: Identifiable, Equatable {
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
        case .lyrics: "歌词"
        case .comments: "评论"
        case .queue: "播放队列"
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
    case settings

    var id: String {
        switch self {
        case .account: "account"
        case .settings: "settings"
        }
    }
}

@MainActor
@Observable
final class DesktopUIState {
    var selection: DesktopSection = .home {
        didSet {
            path.removeAll()
            isProfilePresented = false
            profilePath.removeAll()
            if selection == .stream {
                isStreamSidebarHidden = true
            }
        }
    }
    var isStreamSidebarHidden = true
    var path: [DesktopRoute] = []
    var isProfilePresented = false
    var profilePath: [DesktopRoute] = []
    var inspector: DesktopInspector?
    var sheet: DesktopSheet?
    var openSettingsAtAbout = false
    var playlistTarget: DesktopPlaylistTarget?
    private(set) var retainedInspector: DesktopInspector = .lyrics
    var isNowPlayingPresented = false
    private(set) var tabLeadingInset: CGFloat = 0

    var isStreamStageMounted: Bool {
        selection == .stream && !isProfilePresented && path.isEmpty
    }

    var isStreamFullWindow: Bool {
        isStreamStageMounted && isStreamSidebarHidden
    }

    func toggleStreamSidebar() {
        isStreamSidebarHidden.toggle()
    }

    func setTabLeadingInset(_ inset: CGFloat) {
        guard abs(tabLeadingInset - inset) > 0.5 else { return }
        tabLeadingInset = inset
    }

    func openProfile() {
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

    func navigate(to route: DesktopRoute) {
        if isProfilePresented {
            profilePath.append(route)
        } else {
            if selection == .stream {
                isStreamSidebarHidden = false
            }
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

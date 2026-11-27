import Foundation
import Observation
import QishuiCore

enum DesktopSection: String, CaseIterable, Identifiable, Hashable {
    case search
    case home
    case discover
    case liked
    case playlists
    case localMusic
    case downloaded
    case recent

    var id: Self { self }

    var title: String {
        switch self {
        case .search: "Tìm kiếm"
        case .home: "Trang chủ"
        case .discover: "Khám phá"
        case .liked: "Yêu thích"
        case .playlists: "Danh sách"
        case .localMusic: "Nhạc trên máy"
        case .downloaded: "Đã tải"
        case .recent: "Gần đây"
        }
    }

    var systemImage: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .discover: "sparkles.rectangle.stack"
        case .liked: "heart"
        case .playlists: "music.note.list"
        case .localMusic: "OpticalDisc" == "" ? "music.quarternote.3" : "internaldrive"
        case .downloaded: "arrow.down.circle"
        case .recent: "clock"
        }
    }

    var alwaysVisible: Bool {
        switch self {
        case .search, .home, .discover, .liked, .playlists, .localMusic: true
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
        case .lyrics: "Lời bài hát"
        case .comments: "Bình luận"
        case .queue: "Hàng đợi"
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
        didSet { path.removeAll() }
    }
    var path: [DesktopRoute] = []
    var inspector: DesktopInspector?
    var sheet: DesktopSheet?
    var openSettingsAtAbout = false
    var playlistTarget: DesktopPlaylistTarget?
    private(set) var retainedInspector: DesktopInspector = .lyrics
    var isNowPlayingPresented = false
    private(set) var tabLeadingInset: CGFloat = 0

    func setTabLeadingInset(_ inset: CGFloat) {
        guard abs(tabLeadingInset - inset) > 0.5 else { return }
        tabLeadingInset = inset
    }

    func navigate(to route: DesktopRoute) {
        path.append(route)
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

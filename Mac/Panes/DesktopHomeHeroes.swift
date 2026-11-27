import SwiftUI
import TelegramDesignSystem

enum DesktopHomeAction: String, CaseIterable, Identifiable {
    case dailyRadio, resume, liked, discover, playlists, downloaded

    var id: Self { self }

    var eyebrow: String {
        switch self {
        case .dailyRadio: "Cá nhân hoá"
        case .resume: "Tiếp tục"
        case .liked: "Đã giữ"
        case .discover: "Bảng xếp hạng"
        case .playlists: "Của bạn"
        case .downloaded: "Offline"
        }
    }

    var title: String {
        switch self {
        case .dailyRadio: "Đài phát Qishui"
        case .resume: "Nghe tiếp"
        case .liked: "Yêu thích"
        case .discover: "Khám phá"
        case .playlists: "Danh sách"
        case .downloaded: "Đã tải về máy"
        }
    }

    var subtitle: String {
        switch self {
        case .dailyRadio: "Gợi ý bài hát theo gu nghe nhạc của bạn"
        case .resume: "Phát tiếp những bài vừa nghe gần đây"
        case .liked: "Trọn bộ 我喜欢的音乐 trên Qishui"
        case .discover: "Top bảng xếp hạng & tuyển tập mới"
        case .playlists: "Danh sách phát cá nhân & đã lưu"
        case .downloaded: "Nghe Lossless / AAC không cần mạng"
        }
    }

    var systemImage: String {
        switch self {
        case .dailyRadio: "dot.radiowaves.left.and.right"
        case .resume: "play.circle"
        case .liked: "heart.fill"
        case .discover: "sparkles"
        case .playlists: "music.note.list"
        case .downloaded: "arrow.down.circle.fill"
        }
    }

    var backgroundColors: [Color] {
        switch self {
        case .dailyRadio: [Color(rgb: 0x059669), Color(rgb: 0x0F766E), Color(rgb: 0x111827)]
        case .resume: [.indigo, .blue, .mint]
        case .liked: [.orange, .red]
        case .discover: [.purple, .blue]
        case .playlists: [.teal, .indigo]
        case .downloaded: [.black, .indigo, .gray]
        }
    }

    var tint: Color {
        switch self {
        case .dailyRadio: QishuiBrandTokens.sodaMint
        case .resume: .blue
        case .liked: .orange
        case .discover: .purple
        case .playlists: .teal
        case .downloaded: .indigo
        }
    }

    var startsPlayback: Bool {
        self == .dailyRadio || self == .resume
    }
}

struct DesktopHomeHeroes: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var player: Player

    private static let minimumCardWidth: CGFloat = 200
    private static let spacing: CGFloat = 20

    var body: some View {
        let actions = visible
        if !actions.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Dành cho bạn")
                    .font(.system(size: 17, weight: .bold))

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: Self.minimumCardWidth, maximum: 260), spacing: Self.spacing)],
                    alignment: .leading,
                    spacing: Self.spacing
                ) {
                    ForEach(actions) { action in
                        DesktopHeroCard(action: action, width: nil) {
                            perform(action)
                        }
                    }
                }
            }
        }
    }

    private var visible: [DesktopHomeAction] {
        DesktopHomeAction.allCases.filter { action in
            switch action {
            case .dailyRadio, .discover: true
            case .resume: !DesktopPanes.recent(model).isEmpty
            case .liked: !DesktopPanes.favorites(model).isEmpty
            case .playlists: !catalog.cloudPlaylists.isEmpty || !library.playlists.isEmpty
            case .downloaded: library.downloadedCount > 0
            }
        }
    }

    private func perform(_ action: DesktopHomeAction) {
        switch action {
        case .dailyRadio:
            let tracks = catalog.feedTracks
            if let first = tracks.first {
                player.play(first, in: tracks)
            } else {
                Task {
                    await catalog.refreshDailyRadio(into: library)
                    if let first = catalog.feedTracks.first {
                        player.play(first, in: catalog.feedTracks)
                    }
                }
            }
        case .resume:
            let tracks = DesktopPanes.recent(model)
            guard let first = tracks.first else { return }
            player.play(first, in: tracks)
        case .liked:
            model.ui.selection = .liked
        case .discover:
            model.ui.selection = .discover
        case .playlists:
            model.ui.selection = .playlists
        case .downloaded:
            model.ui.selection = .downloaded
        }
    }
}

struct DesktopHeroCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let action: DesktopHomeAction
    let width: CGFloat?
    let perform: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: perform) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { box in
                    background(height: box.size.height)
                }
                .aspectRatio(3 / 4, contentMode: .fit)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Spacer()
                        Label("汽水音乐", systemImage: "music.note")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                    }

                    Spacer()

                    VStack(alignment: .leading, spacing: 5) {
                        Text(LocalizedStringKey(action.eyebrow))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.68))

                        Text(LocalizedStringKey(action.title))
                            .font(.system(size: 25, weight: .bold))
                            .foregroundStyle(.white)

                        Text(LocalizedStringKey(action.subtitle))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(2)
                    }
                }
                .padding(24)
            }
            .contentShape(.rect(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered ? 1.012 : 1)
        .shadow(color: .black.opacity(isHovered ? 0.22 : 0.10),
                radius: isHovered ? 18 : 6, y: isHovered ? 9 : 3)
        .clipShape(.rect(cornerRadius: 15, style: .continuous))
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
    }

    private func background(height: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: action.backgroundColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: action.systemImage)
                .font(.system(size: min(height * 0.34, 150)))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white.opacity(0.22))
                .offset(y: -height * 0.08)

            LinearGradient(
                colors: [action.tint.opacity(0.06), .clear, .black.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

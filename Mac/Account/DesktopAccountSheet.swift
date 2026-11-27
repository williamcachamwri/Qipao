import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopAccountMark: View {
    @EnvironmentObject private var session: QishuiSession
    let size: CGFloat

    var body: some View {
        Group {
            if let photo = session.accountPhoto {
                Image(doni: photo)
                    .resizable()
                    .scaledToFill()
                    .clipShape(Circle())
            } else if let url = session.profile?.bestAvatarURL {
                DesktopArtworkView(url: url, side: size, cornerRadius: size / 2)
                    .clipShape(Circle())
            } else {
                ZStack {
                    Circle().fill(MusicTint.accent.gradient)
                    Text(session.profile?.nickname.first.map { String($0).uppercased() } ?? "Q")
                        .font(.system(size: max(11, size * 0.45), weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct DesktopAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @State private var confirmsLogout = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                DesktopAccountMark(size: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text(session.profile?.nickname ?? localized("Chưa đăng nhập"))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)

                    if let douyinID = session.profile?.douyinID, !douyinID.isEmpty {
                        Text("抖音号: \(douyinID)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                count("Yêu thích", DesktopPanes.favorites(model).count)
                count("Danh sách Qishui", catalog.cloudPlaylists.count)
                count("Đã tải offline", library.downloadedCount)
            }
            .font(.system(size: 12.5))
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            HStack {
                Button("Huỷ") { dismiss() }
                Button("Đăng xuất", role: .destructive) { confirmsLogout = true }
            }
        }
        .padding(20)
        .frame(width: 340)
        .confirmationDialog(
            "Đăng xuất khỏi Qishui Music?",
            isPresented: $confirmsLogout,
            titleVisibility: .visible
        ) {
            Button("Đăng xuất", role: .destructive) {
                dismiss()
                let appModel = model
                Task { await appModel.signOut() }
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Phiên đăng nhập, bộ nhớ đệm âm thanh và cache ảnh bìa trên máy Mac sẽ được dọn sạch.")
        }
    }

    private func count(_ label: String, _ value: Int) -> some View {
        GridRow {
            Text(localized(label)).foregroundStyle(.secondary)
            Text(value.formatted()).gridColumnAlignment(.trailing)
        }
    }
}

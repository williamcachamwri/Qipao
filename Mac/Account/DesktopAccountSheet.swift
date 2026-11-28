import QishuiCore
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
                    Text(session.profile?.displayName.first.map { String($0).uppercased() } ?? tr("汽"))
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

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(session.profile?.displayName ?? tr("未登录"))
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)

                        if session.vipTier != .none {
                            QishuiProfileVIPBadge(tier: session.vipTier, size: .small)
                        }
                    }

                    if let douyinID = session.profile?.douyinID, !douyinID.isEmpty {
                        Text(tr("抖音号：\(douyinID)"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 24) {
                statPill(title: "关注", value: session.stats?.countFollowing ?? 0)
                statPill(title: "粉丝", value: session.stats?.countFollower ?? 0)
                statPill(title: "获赞", value: session.stats?.allCommentsLikedDetail?.count ?? 0)
                Spacer()
            }
            .padding(.top, 2)

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                count("我喜欢的音乐", DesktopPanes.favorites(model).count)
                count("创建的歌单", catalog.cloudPlaylists.count)
                count("已下载歌曲", library.downloadedCount)
            }
            .font(.system(size: 12.5))
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            HStack {
                Button(tr("取消")) { dismiss() }
                Spacer()
                Button(tr("退出登录"), role: .destructive) { confirmsLogout = true }
            }
        }
        .padding(20)
        .frame(width: 348)
        .confirmationDialog(
            tr("确定要退出汽水音乐登录吗？"),
            isPresented: $confirmsLogout,
            titleVisibility: .visible
        ) {
            Button(tr("退出登录"), role: .destructive) {
                dismiss()
                let appModel = model
                Task { await appModel.signOut() }
            }
            Button(tr("取消"), role: .cancel) {}
        } message: {
            Text(tr("当前账号的登录凭证、音频缓存与封面缓存将被清理。"))
        }
    }

    private func statPill(title: String, value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value.formatted())
                .font(.system(size: 13.5, weight: .bold).monospacedDigit())
            Text(tr(title))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func count(_ label: String, _ value: Int) -> some View {
        GridRow {
            Text(tr(label)).foregroundStyle(.secondary)
            Text(value.formatted()).gridColumnAlignment(.trailing)
        }
    }
}

import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopAccountMark: View {
    @EnvironmentObject private var session: QipaoSession
    let size: CGFloat

    var body: some View {
        Group {
            if let photo = session.accountPhoto {
                Image(qipao: photo)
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
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @State private var confirmsLogout = false
    @State private var isClaimingFreeVIP = false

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
                            QipaoProfileVIPBadge(tier: session.vipTier, size: .small)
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

            vipStatusRow

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                count("我喜欢的音乐", DesktopPanes.favorites(model).count)
                count("收藏的视频", catalog.savedVideoTracks(library: library).count)
                count("AI 创作歌曲", catalog.aiCreations.count)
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
        .frame(width: 356)
        .task {
            if catalog.freeVIPStatus == nil {
                await catalog.refreshVIPBenefits()
            }
        }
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

    @ViewBuilder
    private var vipStatusRow: some View {
        let vip = catalog.freeVIPStatus
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.vipTier != .none || vip?.isVIP == true ? tr("汽水 VIP 会员已开通") : tr("汽水会员权益"))
                    .font(.system(size: 12.5, weight: .semibold))

                if let exp = vip?.formattedExpiryDate {
                    Text(tr("有效期至 \(exp)") + ((vip?.totalDownloadQuota ?? 0) > 0 ? " · \(tr("剩余下载")) \(vip?.remainingDownloadQuota ?? 0)" : ""))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if let days = vip?.totalRedeemDays, days > 0 {
                    Text(tr("累计已领取 \(days) 天免费畅听会员"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(tr("可尝试领取汽水每日免费 VIP 畅听权益"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 6)

            Button {
                guard !isClaimingFreeVIP else { return }
                isClaimingFreeVIP = true
                Task {
                    await catalog.claimFreeDailyVIP(session: session)
                    isClaimingFreeVIP = false
                }
            } label: {
                Text(tr(isClaimingFreeVIP ? "领取中…" : "领取免费 VIP"))
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isClaimingFreeVIP)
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

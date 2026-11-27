import AppKit
import DoniLyrics
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopSettingsView: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences

    @State private var showsReset = false
    @State private var path: [Page] = []

    enum Page: Hashable {
        case about
        case storage
        case lyrics
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack(path: $path) {
                ScrollView { scrollContent }
                    .onAppear {
                        guard model.ui.openSettingsAtAbout else { return }
                        model.ui.openSettingsAtAbout = false
                        path = [.about]
                    }
                    .navigationDestination(for: Page.self) { page in
                        switch page {
                        case .about:
                            DesktopAboutPage()
                        case .storage:
                            DesktopStoragePage()
                        case .lyrics:
                            DesktopLyricsPage()
                        }
                    }
            }

            if path.isEmpty {
                Divider()

                HStack(spacing: 12) {
                    Button("恢复默认设置…", role: .destructive) { showsReset = true }

                    Spacer()

                    Button("完成") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .tint(MusicTint.accent)
                }
                .controlSize(.large)
                .padding(.horizontal, 24)
                .frame(height: 62)
            }
        }
        .frame(width: 620, height: 640)
        .alert("恢复默认设置？", isPresented: $showsReset) {
            Button("恢复默认", role: .destructive) { resetPreferences() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("在线播放音质、歌词时间偏移与桌面歌词外观将恢复为初始设置。")
        }
    }

    private var scrollContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            if session.isAuthorized {
                accountCard
                audioAndDesktopLyricsCard
                libraryCard
                lyricsCard
                aboutCard
            } else {
                Text("尚未登录汽水音乐")
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .padding(24)
        .frame(maxWidth: 560, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var accountCard: some View {
        SettingsCard(title: "账号与会员") {
            SettingsRow(
                symbol: "person.crop.circle",
                title: session.profile?.displayName ?? "汽水音乐用户",
                subtitle: session.profile?.douyinID.map { "抖音号：\($0)" }
            ) {
                HStack(spacing: 8) {
                    if session.vipTier != .none {
                        QishuiProfileVIPBadge(tier: session.vipTier, size: .small)
                    }
                    DesktopAccountMark(size: 38)
                }
            }

            SettingsDivider()

            SettingsRow(
                symbol: "music.note.list",
                title: "我的音乐资产",
                subtitle: "喜欢 \(DesktopPanes.favorites(model).count) 首 · 歌单 \(catalog.cloudPlaylists.count) 个"
            ) {
                EmptyView()
            }

            SettingsDivider()

            SettingsRow(
                symbol: "rectangle.portrait.and.arrow.right",
                title: "退出登录",
                destructive: true,
                action: { model.ui.sheet = .account }
            ) {
                Chevron()
            }
        }
    }

    private var audioAndDesktopLyricsCard: some View {
        SettingsCard(title: "播放音质与桌面歌词") {
            SettingsRow(
                symbol: "hifispeaker.2.fill",
                title: "在线播放音质",
                subtitle: "原生 CENC 实时解密 AAC / 无损 FLAC / 录音室音质"
            ) {
                Picker("", selection: $player.preferredQuality) {
                    ForEach(QishuiAudioQuality.allCases) { q in
                        Text(q.displayTitle).tag(q)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
            }

            SettingsDivider()

            SettingsRow(
                symbol: "captions.bubble.fill",
                title: "开启桌面歌词",
                subtitle: "置顶显示逐字卡拉 OK 歌词，支持全屏空间（⌘⇧D）"
            ) {
                Toggle("", isOn: Binding(
                    get: { lyricsPrefs.desktopLyricsEnabled },
                    set: { enabled in
                        lyricsPrefs.desktopLyricsEnabled = enabled
                        model.floatingLyrics.syncVisibility()
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            SettingsDivider()

            SettingsRow(
                symbol: "lock.shield",
                title: "锁定桌面歌词",
                subtitle: "开启鼠标点击穿透，避免遮挡桌面操作（⌘⌥L）"
            ) {
                Toggle("", isOn: Binding(
                    get: { lyricsPrefs.desktopLyricsLocked },
                    set: { locked in
                        model.floatingLyrics.setLocked(locked)
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
    }

    private var libraryCard: some View {
        SettingsCard(title: "存储与离线管理") {
            SettingsRow(
                symbol: "arrow.down.circle",
                title: "已下载到本地",
                subtitle: "离线状态下可直接无损播放"
            ) {
                SettingsValue("\(library.downloadedCount) 首")
            }

            SettingsDivider()

            SettingsRow(
                symbol: "internaldrive",
                title: "缓存与存储空间",
                subtitle: "管理试听缓存、封面缓存与离线下载文件",
                action: { path.append(.storage) }
            ) {
                HStack(spacing: 8) {
                    SettingsValue(library.disk.map { DataSize.string($0.managedBytes) } ?? "…")
                    Chevron()
                }
            }
        }
        .task { await library.remeasureDisk() }
    }

    private var lyricsCard: some View {
        SettingsCard(title: "歌词设置") {
            SettingsRow(
                symbol: "text.quote",
                title: "歌词源与时间轴微调",
                subtitle: "汽水逐字 KRC · AMLL · 网易云音乐 · QQ 音乐 · LRCLIB",
                action: { path.append(.lyrics) }
            ) {
                Chevron()
            }
        }
    }

    private var aboutCard: some View {
        SettingsCard(title: "关于") {
            SettingsRow(
                symbol: "info.circle",
                title: "关于汽水音乐 macOS 版",
                subtitle: "版本信息、原生架构说明与开源许可协议",
                action: { path.append(.about) }
            ) {
                Chevron()
            }
        }
    }

    private func resetPreferences() {
        player.preferredQuality = .highest
        lyricsPrefs.networkAllowed = true
        lyricsPrefs.offset = 0
        lyricsPrefs.showPlain = true
        lyricsPrefs.desktopLyricsLocked = false
        lyricsPrefs.desktopLyricsFontSize = 28
        lyricsPrefs.desktopLyricsPaletteRaw = "classicCrimson"
        model.floatingLyrics.setLocked(false)
    }
}

// MARK: - Shared Card Furniture

struct SettingsCard<Content: View>: View {
    let title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)
            }

            VStack(spacing: 0) {
                content()
            }
            .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var subtitle: String?
    var destructive = false
    var action: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    init(
        symbol: String,
        title: String,
        subtitle: String? = nil,
        destructive: Bool = false,
        action: @escaping () -> Void = {},
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.destructive = destructive
        self.action = action
        self.trailing = trailing
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(MusicTint.accent)
                    .frame(width: 30, height: 30)
                    .background(MusicTint.accent.opacity(0.13), in: .rect(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(destructive ? MusicTint.accent : Color.primary)
                        .lineLimit(2)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 10)

                trailing()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 54, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct SettingsDivider: View {
    var body: some View {
        Divider().padding(.leading, 56)
    }
}

struct SettingsValue: View {
    let text: String
    var isBold = false

    init(_ text: String, bold: Bool = false) {
        self.text = text
        isBold = bold
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: isBold ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(isBold ? .primary : .secondary)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.tertiary)
    }
}

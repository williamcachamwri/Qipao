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
                    Button("Khôi phục cài đặt…", role: .destructive) { showsReset = true }

                    Spacer()

                    Button("Hoàn tất") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .tint(MusicTint.accent)
                }
                .controlSize(.large)
                .padding(.horizontal, 24)
                .frame(height: 62)
            }
        }
        .frame(width: 620, height: 660)
        .alert("Khôi phục cài đặt?", isPresented: $showsReset) {
            Button("Khôi phục", role: .destructive) { resetPreferences() }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Chất lượng phát, lời bài hát và tuỳ chọn lời nổi trên màn hình sẽ trở lại mặc định.")
        }
    }

    private var scrollContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            if session.isAuthorized {
                accountCard
                audioAndDesktopLyricsCard
                appCard
                libraryCard
                lyricsCard
                aboutCard
            } else {
                Text("Chưa đăng nhập Qishui Music")
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .padding(24)
        .frame(maxWidth: 560, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var accountCard: some View {
        SettingsCard(title: nil) {
            SettingsRow(
                symbol: "person.crop.circle",
                title: session.profile?.nickname ?? "Người dùng Qishui",
                subtitle: session.profile?.douyinID.map { "Douyin ID: \($0)" }
            ) {
                DesktopAccountMark(size: 38)
            }

            SettingsDivider()

            SettingsRow(
                symbol: "music.note.list",
                title: "Thư viện Qishui",
                subtitle: "\(DesktopPanes.favorites(model).count) bài thích · \(catalog.cloudPlaylists.count) danh sách"
            ) {
                EmptyView()
            }

            SettingsDivider()

            SettingsRow(
                symbol: "rectangle.portrait.and.arrow.right",
                title: "Đăng xuất",
                destructive: true,
                action: { model.ui.sheet = .account }
            ) {
                Chevron()
            }
        }
    }

    private var audioAndDesktopLyricsCard: some View {
        SettingsCard(title: "Âm thanh & Lời nổi Desktop") {
            SettingsRow(
                symbol: "hifispeaker.2.fill",
                title: "Chất lượng phát ưu tiên",
                subtitle: "Tự động giải mã CENC sang AAC / FLAC Lossless"
            ) {
                Picker("", selection: $player.preferredQuality) {
                    ForEach(QishuiAudioQuality.allCases) { q in
                        Text(q.displayTitle).tag(q)
                    }
                }
                .labelsHidden()
                .frame(width: 210)
            }

            SettingsDivider()

            SettingsRow(
                symbol: "captions.bubble.fill",
                title: "Lời bài hát nổi trên Desktop",
                subtitle: "Luôn nổi trên mọi ứng dụng & toàn màn hình (⌘⇧D)"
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
                title: "Khoá xuyên chuột lời nổi",
                subtitle: "Cho phép nhấp xuyên qua cửa sổ lời nổi (⌘⌥L)"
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

    private var appCard: some View {
        SettingsCard(title: "Ứng dụng") {
            SettingsRow(
                symbol: "globe",
                title: "Ngôn ngữ",
                subtitle: "Đổi ngôn ngữ có hiệu lực khi mở lại ứng dụng."
            ) {
                DesktopLanguagePicker()
            }
        }
    }

    private var libraryCard: some View {
        SettingsCard(title: "Bộ nhớ & Offline") {
            SettingsRow(
                symbol: "arrow.down.circle",
                title: "Đã tải offline về máy",
                subtitle: "Nghe được ngay khi không có mạng"
            ) {
                SettingsValue("\(library.downloadedCount) bài")
            }

            SettingsDivider()

            SettingsRow(
                symbol: "internaldrive",
                title: "Quản lý bộ nhớ",
                subtitle: "Ảnh bìa, bộ đệm stream CENC, nhạc đã tải",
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
        SettingsCard(title: nil) {
            SettingsRow(
                symbol: "text.quote",
                title: "Nguồn lời & Đồng bộ thời gian",
                subtitle: "Qishui KRC Karaoke · AMLL · NetEase · QQ Music · LRCLIB",
                action: { path.append(.lyrics) }
            ) {
                Chevron()
            }
        }
    }

    private var aboutCard: some View {
        SettingsCard(title: "Giới thiệu") {
            SettingsRow(
                symbol: "info.circle",
                title: "Giới thiệu Qishui Music (Doni Mac)",
                subtitle: "Phiên bản, kiến trúc CENC & giấy phép mã nguồn mở",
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
                Text(LocalizedStringKey(title))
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
                    Text(LocalizedStringKey(title))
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

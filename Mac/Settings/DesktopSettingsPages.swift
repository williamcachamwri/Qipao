import DoniLyrics
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopStoragePage: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var artwork: CoverArtwork

    @State private var usage: DoniStorage?
    @State private var cleaning: StorageCleanup?
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsCard(title: nil) {
                    SettingsRow(
                        symbol: "waveform.path.ecg",
                        title: "Bộ đệm phát trực tuyến Qishui",
                        subtitle: "Luồng AAC / FLAC đã giải mã tạm trong Caches"
                    ) {
                        SettingsValue(DataSize.string(usage?.streamCacheBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(
                        symbol: "arrow.down.circle.fill",
                        title: "Nhạc đã tải offline & nhập từ máy",
                        subtitle: "Lưu lâu dài trên ổ đĩa để phát không cần mạng"
                    ) {
                        SettingsValue(DataSize.string(usage?.offlineBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(
                        symbol: "photo.stack",
                        title: "Cache ảnh bìa & avatar",
                        subtitle: "Tự tải lại từ CDN p3-luna khi cần"
                    ) {
                        SettingsValue(DataSize.string(usage?.pictureBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(
                        symbol: "heart.text.square",
                        title: "Cơ sở dữ liệu thư viện SQLite",
                        subtitle: "Bài hát yêu thích, lịch sử nghe và danh sách phát"
                    ) {
                        SettingsValue(DataSize.string(usage?.libraryBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(symbol: "internaldrive", title: "Tổng dung lượng") {
                        SettingsValue(DataSize.string(usage?.managedBytes ?? 0), bold: true)
                    }

                    ForEach(StorageCleanup.allCases) { action in
                        SettingsDivider()
                        SettingsRow(
                            symbol: action == .pictures ? "photo" : "trash",
                            title: action.title,
                            destructive: true,
                            action: { cleaning = action }
                        ) {
                            Chevron()
                        }
                    }
                }

                if let message {
                    Text(message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle("Bộ nhớ")
        .task { await measure() }
        .confirmationDialog(
            LocalizedStringKey(cleaning?.title ?? ""),
            isPresented: confirming,
            titleVisibility: .visible
        ) {
            if let action = cleaning {
                Button(LocalizedStringKey(action.confirmTitle), role: .destructive) {
                    Task { await perform(action) }
                }
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text(LocalizedStringKey(cleaning?.confirmMessage ?? ""))
        }
    }

    private var confirming: Binding<Bool> {
        Binding(get: { cleaning != nil }, set: { shown in if !shown { cleaning = nil } })
    }

    private func measure() async {
        await library.remeasureDisk()
        usage = library.disk
    }

    private func perform(_ action: StorageCleanup) async {
        cleaning = nil
        switch action {
        case .pictures:
            let freed = StorageTally.clearPictures(artwork)
            message = "Đã giải phóng \(DataSize.string(freed)) cache ảnh bìa."
        case .streamCache:
            let freed = StorageTally.clearStreamCache()
            message = "Đã giải phóng \(DataSize.string(freed)) bộ đệm phát trực tuyến."
        case .downloads:
            let count = library.clearOfflineDownloads()
            message = "Đã xoá \(count) bài hát offline khỏi máy."
        }
        await measure()
    }
}

struct DesktopLyricsPage: View {
    @ObservedObject private var prefs = LyricsPreferences.shared
    @Bindable private var settings = Lyrics.settings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsCard(title: "Nguồn lời bài hát") {
                    ForEach(Array(LyricSourcePreference.allCases.enumerated()), id: \.element) { idx, source in
                        if idx > 0 { SettingsDivider() }
                        SettingsRow(
                            symbol: "text.quote",
                            title: sourceTitle(source),
                            action: { settings.lyricsSourcePreference = source }
                        ) {
                            if settings.lyricsSourcePreference == source {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(MusicTint.accent)
                            }
                        }
                    }
                }

                Text("Chế độ Tự động ưu tiên lời karaoke từng chữ gốc KRC + bản dịch từ Qishui Music (`track_v2`), sau đó mới hỏi AMLL TTML, NetEase YRC, QQ Music QRC và LRCLIB.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                SettingsCard(title: "Hiển thị & Bù thời gian") {
                    SettingsRow(
                        symbol: "network",
                        title: "Tải lời bài hát trực tuyến"
                    ) {
                        Toggle("", isOn: $prefs.networkAllowed)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "clock.arrow.2.circlepath",
                        title: "Độ trễ lời bài hát",
                        subtitle: String(format: "%+.1f giây", prefs.offset)
                    ) {
                        Stepper("", value: $prefs.offset, in: -5.0...5.0, step: 0.2)
                            .labelsHidden()
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "text.alignleft",
                        title: "Hiện lời tĩnh khi chưa có mốc thời gian"
                    ) {
                        Toggle("", isOn: $prefs.showPlain)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle("Lời bài hát")
    }

    private func sourceTitle(_ pref: LyricSourcePreference) -> String {
        switch pref {
        case .automatic: "Tự động (Ưu tiên Qishui KRC)"
        case .amll: "AMLL TTML"
        case .netease: "NetEase Cloud Music (YRC)"
        case .qqMusic: "QQ Music (QRC)"
        case .lrclib: "LRCLIB"
        }
    }
}

struct DesktopLanguagePicker: View {
    @State private var selected = DoniLanguage.current

    var body: some View {
        Picker("", selection: $selected) {
            ForEach(DoniLanguage.allCases) { lang in
                Text(lang.nativeName).tag(lang)
            }
        }
        .labelsHidden()
        .frame(width: 150)
        .onChange(of: selected) { _, newLang in
            DoniLanguage.apply(newLang)
        }
    }
}

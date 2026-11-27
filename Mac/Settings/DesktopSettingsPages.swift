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
                        title: "在线试听缓存",
                        subtitle: "已解密的临时 AAC / FLAC 音频流缓存"
                    ) {
                        SettingsValue(DataSize.string(usage?.streamCacheBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(
                        symbol: "arrow.down.circle.fill",
                        title: "已下载与本地导入音乐",
                        subtitle: "持久保存在磁盘中，支持无网络离线播放"
                    ) {
                        SettingsValue(DataSize.string(usage?.offlineBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(
                        symbol: "photo.stack",
                        title: "专辑封面与头像缓存",
                        subtitle: "清理后将在下次浏览时自动从 CDN 重新获取"
                    ) {
                        SettingsValue(DataSize.string(usage?.pictureBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(
                        symbol: "heart.text.square",
                        title: "本地资料库索引",
                        subtitle: "红心歌曲、播放历史与本地歌单数据库"
                    ) {
                        SettingsValue(DataSize.string(usage?.libraryBytes ?? 0))
                    }
                    SettingsDivider()
                    SettingsRow(symbol: "internaldrive", title: "总占用空间") {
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
        .navigationTitle("存储空间")
        .task { await measure() }
        .confirmationDialog(
            cleaning?.title ?? "",
            isPresented: confirming,
            titleVisibility: .visible
        ) {
            if let action = cleaning {
                Button(action.confirmTitle, role: .destructive) {
                    Task { await perform(action) }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(cleaning?.confirmMessage ?? "")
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
            message = "已释放 \(DataSize.string(freed)) 封面与头像缓存。"
        case .streamCache:
            let freed = StorageTally.clearStreamCache()
            message = "已释放 \(DataSize.string(freed)) 在线试听缓存。"
        case .downloads:
            let count = library.clearOfflineDownloads()
            message = "已删除 \(count) 首本地离线歌曲。"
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
                SettingsCard(title: "歌词数据源") {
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

                Text("「自动」模式优先使用汽水音乐官方逐字 KRC 歌词与双语翻译（`track_v2`），缺失时自动匹配 AMLL TTML、网易云 YRC、QQ 音乐 QRC 与 LRCLIB。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                SettingsCard(title: "显示与时间偏移") {
                    SettingsRow(
                        symbol: "network",
                        title: "允许在线获取歌词"
                    ) {
                        Toggle("", isOn: $prefs.networkAllowed)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "clock.arrow.2.circlepath",
                        title: "歌词时间轴偏移",
                        subtitle: String(format: "%+.1f 秒", prefs.offset)
                    ) {
                        Stepper("", value: $prefs.offset, in: -5.0...5.0, step: 0.2)
                            .labelsHidden()
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "text.alignleft",
                        title: "无时间轴时显示纯文本歌词"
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
        .navigationTitle("歌词设置")
    }

    private func sourceTitle(_ pref: LyricSourcePreference) -> String {
        switch pref {
        case .automatic: "自动（优先汽水音乐逐字 KRC）"
        case .amll: "AMLL TTML"
        case .netease: "网易云音乐（YRC）"
        case .qqMusic: "QQ 音乐（QRC）"
        case .lrclib: "LRCLIB"
        }
    }
}

import AppKit
import Carbon.HIToolbox
import DoniLyrics
import QishuiCore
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
                        title: "已下载离线歌曲",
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
                    Text(tr(message))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle(tr("存储空间"))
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
            Button(tr("取消"), role: .cancel) {}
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

                Text(tr("「自动」模式优先使用汽水音乐官方逐字 KRC 歌词与双语翻译（`track_v2`），缺失时自动匹配 AMLL TTML、网易云 YRC、QQ 音乐 QRC 与 LRCLIB。"))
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
                        subtitle: localized("%+.1f 秒", prefs.offset)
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
        .navigationTitle(tr("歌词设置"))
    }

    private func sourceTitle(_ pref: LyricSourcePreference) -> String {
        switch pref {
        case .automatic: tr("自动（优先汽水音乐逐字 KRC）")
        case .amll: "AMLL TTML"
        case .netease: tr("网易云音乐（YRC）")
        case .qqMusic: tr("QQ 音乐（QRC）")
        case .lrclib: "LRCLIB"
        }
    }
}

// MARK: - Global Media Shortcut Recorder Page (`ShortcutEditor`)

struct DesktopShortcutsPage: View {
    @Environment(DesktopAppModel.self) private var model
    @State private var recordingAction: QishuiHotKeyAction?
    @State private var keyMonitor: Any?

    var body: some View {
        @Bindable var mbPrefs = model.menuBarPrefs

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsCard(title: "系统级全局快捷键") {
                    ForEach(Array(QishuiHotKeyAction.allCases.enumerated()), id: \.element.id) { idx, action in
                        if idx > 0 { SettingsDivider() }
                        let binding = mbPrefs.binding(for: action)
                        let isRecording = recordingAction == action

                        SettingsRow(
                            symbol: action.symbol,
                            title: action.title,
                            subtitle: isRecording ? "请按下包含 ⌘ / ⌥ / ⌃ 的新组合键（Esc 取消）" : nil
                        ) {
                            HStack(spacing: 10) {
                                Button {
                                    if isRecording {
                                        stopRecording()
                                    } else {
                                        startRecording(for: action)
                                    }
                                } label: {
                                    Text(isRecording ? tr("正在录制…") : binding.displayString)
                                        .font(.system(size: 12.5, weight: .semibold).monospaced())
                                        .foregroundStyle(isRecording ? MusicTint.accent : Color.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .frame(minWidth: 88)
                                        .background(
                                            isRecording
                                                ? MusicTint.accent.opacity(0.15)
                                                : Color.primary.opacity(0.07),
                                            in: .rect(cornerRadius: 7, style: .continuous)
                                        )
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(
                                                    isRecording ? MusicTint.accent : Color.primary.opacity(0.12),
                                                    lineWidth: 0.75
                                                )
                                        }
                                }
                                .buttonStyle(.plain)

                                Toggle("", isOn: Binding(
                                    get: { binding.isEnabled },
                                    set: { newEnabled in
                                        var updated = binding
                                        updated.isEnabled = newEnabled
                                        mbPrefs.setBinding(updated, for: action)
                                    }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                HStack {
                    Text(tr("全局快捷键在后台工作或全屏使用其他应用时均可触发，无需切回主窗口。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(tr("恢复默认快捷键")) {
                        stopRecording()
                        mbPrefs.resetDefaultHotKeys()
                        model.catalog.showToast("已恢复默认全局快捷键")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle(tr("全局快捷键"))
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording(for action: QishuiHotKeyAction) {
        stopRecording()
        recordingAction = action
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let cleanFlags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = QishuiHotKeyBinding.carbonModifiers(from: cleanFlags)
            // Require at least Control, Option, or Command so normal typing keys are never hijacked
            guard (carbonMods & UInt32(controlKey | optionKey | cmdKey)) != 0 else {
                NSSound.beep()
                return nil
            }
            let existing = model.menuBarPrefs.binding(for: action)
            let updated = QishuiHotKeyBinding(
                keyCode: Int(event.keyCode),
                carbonModifiers: carbonMods,
                isEnabled: existing.isEnabled
            )
            model.menuBarPrefs.setBinding(updated, for: action)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        recordingAction = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

// MARK: - Cloud Privacy Visibility & Blacklist Management Page (`SettingPrivacyMenu` + `Blacklist`)

struct DesktopPrivacyAndBlacklistPage: View {
    @EnvironmentObject private var catalog: QishuiCatalogController

    @State private var privacy = QishuiPrivacySetting()
    @State private var isLoadingPrivacy = true
    @State private var isSavingPrivacy = false

    @State private var blockedItems: [QishuiBlockItem] = []
    @State private var blockCursor = ""
    @State private var blockHasMore = false
    @State private var isLoadingBlocks = true

    private let accountService = QishuiAccountService()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsCard(title: "个人主页与听歌隐私") {
                    SettingsRow(
                        symbol: "person.2.fill",
                        title: "公开我的关注与粉丝列表",
                        subtitle: "关闭后，其他用户访问你的主页将无法查看你的关注与粉丝"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { privacy.isFollowPublic },
                            set: { val in
                                privacy.isFollowPublic = val
                                pushPrivacyUpdate()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(isLoadingPrivacy || isSavingPrivacy)
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "heart.fill",
                        title: "公开「我喜欢的音乐」",
                        subtitle: "允许其他用户在你的个人主页浏览你红心收藏的歌曲"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { privacy.isFavoritePublic },
                            set: { val in
                                privacy.isFavoritePublic = val
                                pushPrivacyUpdate()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(isLoadingPrivacy || isSavingPrivacy)
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "chart.bar.fill",
                        title: "公开我的听歌排行",
                        subtitle: "在个人主页展示常听歌曲排行与音乐品味标签"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { privacy.isMusicWallPublic },
                            set: { val in
                                privacy.isMusicWallPublic = val
                                pushPrivacyUpdate()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(isLoadingPrivacy || isSavingPrivacy)
                    }

                    SettingsDivider()

                    SettingsRow(
                        symbol: "arrow.triangle.2.circlepath",
                        title: "抖音音乐与视频同步",
                        subtitle: "同步你在抖音收藏与点赞的音乐视频到汽水音乐"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { privacy.isSyncDouyinEnabled },
                            set: { val in
                                privacy.isSyncDouyinEnabled = val
                                pushPrivacyUpdate()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(isLoadingPrivacy || isSavingPrivacy)
                    }
                }

                SettingsCard(title: "黑名单管理（\(blockedItems.count)）") {
                    if isLoadingBlocks && blockedItems.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView().controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, 22)
                    } else if blockedItems.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.shield")
                                .foregroundStyle(.secondary)
                            Text(tr("当前黑名单为空。可在歌曲评论右键菜单或用户主页拉黑打扰账号。"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    } else {
                        ForEach(Array(blockedItems.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { SettingsDivider() }
                            HStack(spacing: 12) {
                                DesktopArtworkView(url: item.avatarURL, side: 36, cornerRadius: 18)
                                    .frame(width: 36, height: 36)
                                    .clipShape(.circle)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .lineLimit(1)
                                    Text(tr(item.itemType == "artist" ? "已拉黑音乐人" : "已拉黑用户"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button(tr("解除拉黑")) {
                                    Task { await unblock(item) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        }

                        if blockHasMore {
                            SettingsDivider()
                            Button {
                                Task { await loadMoreBlocks() }
                            } label: {
                                Text(tr(isLoadingBlocks ? "加载中…" : "加载更多"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(MusicTint.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoadingBlocks)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle(tr("隐私与黑名单"))
        .task {
            await loadInitialData()
        }
    }

    private func loadInitialData() async {
        isLoadingPrivacy = true
        isLoadingBlocks = true
        async let privTask = try? accountService.getPrivacySetting()
        async let blkTask = try? accountService.getBlockUserList(cursor: "", count: 50)
        let (fetchedPriv, fetchedBlk) = await (privTask, blkTask)
        if let fetchedPriv {
            privacy = fetchedPriv
        }
        if let fetchedBlk {
            blockedItems = fetchedBlk.items
            blockCursor = fetchedBlk.nextCursor
            blockHasMore = fetchedBlk.hasMore
        }
        isLoadingPrivacy = false
        isLoadingBlocks = false
    }

    private func loadMoreBlocks() async {
        guard blockHasMore, !isLoadingBlocks else { return }
        isLoadingBlocks = true
        defer { isLoadingBlocks = false }
        guard let resp = try? await accountService.getBlockUserList(cursor: blockCursor, count: 50) else { return }
        let existing = Set(blockedItems.map(\.id))
        blockedItems.append(contentsOf: resp.items.filter { !existing.contains($0.id) })
        blockCursor = resp.nextCursor
        blockHasMore = resp.hasMore
    }

    private func pushPrivacyUpdate() {
        let snapshot = privacy
        isSavingPrivacy = true
        Task {
            defer { isSavingPrivacy = false }
            do {
                try await accountService.updatePrivacySetting(snapshot)
                catalog.showToast("隐私设置已同步至云端")
            } catch {
                catalog.showToast("保存隐私设置失败，请稍后重试")
            }
        }
    }

    private func unblock(_ item: QishuiBlockItem) async {
        let targetID = item.targetID
        guard !targetID.isEmpty else { return }
        blockedItems.removeAll { $0.id == item.id }
        await catalog.setAccountBlocked(
            id: targetID,
            itemType: item.itemType,
            name: item.displayName,
            blocked: false
        )
    }
}

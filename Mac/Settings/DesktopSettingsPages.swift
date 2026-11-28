import AppKit
import Carbon.HIToolbox
import DoniLyrics
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - Storage & Cache Section (`存储`)

struct DesktopStorageSection: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var artwork: CoverArtwork

    @State private var usage: DoniStorage?
    @State private var cleaning: StorageCleanup?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            storageSummaryHeader

            SettingsSection(title: "缓存与离线空间") {
                SettingsRow(
                    title: "在线试听缓存",
                    subtitle: "已解密的临时 AAC / FLAC 音频流缓存"
                ) {
                    HStack(spacing: 12) {
                        SettingsValue(DataSize.string(usage?.streamCacheBytes ?? 0))
                        Button(tr("清除试听缓存")) {
                            cleaning = .streamCache
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled((usage?.streamCacheBytes ?? 0) == 0)
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "专辑封面与头像缓存",
                    subtitle: "清理后将在下次浏览时自动从 CDN 重新获取"
                ) {
                    HStack(spacing: 12) {
                        SettingsValue(DataSize.string(usage?.pictureBytes ?? 0))
                        Button(tr("清除图片缓存")) {
                            cleaning = .pictures
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled((usage?.pictureBytes ?? 0) == 0)
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "已下载离线歌曲",
                    subtitle: "持久保存在磁盘中，支持无网络离线播放"
                ) {
                    HStack(spacing: 12) {
                        SettingsValue("\(tr("\(library.downloadedCount) 首")) · \(DataSize.string(usage?.offlineBytes ?? 0))")
                        Button(tr("删除下载歌曲")) {
                            cleaning = .downloads
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(library.downloadedCount == 0 && (usage?.offlineBytes ?? 0) == 0)
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "本地资料库索引",
                    subtitle: "红心歌曲、播放历史与本地歌单数据库"
                ) {
                    SettingsValue(DataSize.string(usage?.libraryBytes ?? 0))
                }
            }

            if let message {
                Text(tr(message))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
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

    private var storageSummaryHeader: some View {
        let total = max(Int64(1), usage?.managedBytes ?? 0)
        let streamFrac = CGFloat(usage?.streamCacheBytes ?? 0) / CGFloat(total)
        let offlineFrac = CGFloat(usage?.offlineBytes ?? 0) / CGFloat(total)
        let picFrac = CGFloat(usage?.pictureBytes ?? 0) / CGFloat(total)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("总占用空间"))
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(DataSize.string(usage?.managedBytes ?? 0))
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.07))
                        .frame(height: 5)

                    if (usage?.managedBytes ?? 0) > 0 {
                        HStack(spacing: 1.5) {
                            if streamFrac > 0.005 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.78))
                                    .frame(width: max(4, w * streamFrac))
                            }
                            if offlineFrac > 0.005 {
                                Rectangle()
                                    .fill(MusicTint.accent)
                                    .frame(width: max(4, w * offlineFrac))
                            }
                            if picFrac > 0.005 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.35))
                                    .frame(width: max(4, w * picFrac))
                            }
                        }
                        .frame(height: 5)
                        .clipShape(.capsule)
                    }
                }
            }
            .frame(height: 5)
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

// MARK: - Global Media Shortcut Recorder Section (`快捷键`)

struct DesktopShortcutsSection: View {
    @Environment(DesktopAppModel.self) private var model
    @State private var recordingAction: QishuiHotKeyAction?
    @State private var keyMonitor: Any?

    var body: some View {
        @Bindable var mbPrefs = model.menuBarPrefs

        VStack(alignment: .leading, spacing: 28) {
            SettingsSection(title: "全局控制") {
                SettingsRow(
                    title: "启用全局媒体快捷键",
                    subtitle: "后台工作时也可一键切歌、红心喜欢、切换桌面歌词与状态栏歌词"
                ) {
                    Toggle("", isOn: $mbPrefs.isGlobalHotKeysEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }

            SettingsSection(
                title: "系统级全局快捷键",
                footer: "全局快捷键在后台工作或全屏使用其他应用时均可触发，无需切回主窗口。"
            ) {
                ForEach(Array(QishuiHotKeyAction.allCases.enumerated()), id: \.element.id) { idx, action in
                    if idx > 0 { SettingsDivider() }
                    let binding = mbPrefs.binding(for: action)
                    let isRecording = recordingAction == action

                    SettingsRow(
                        title: action.title,
                        subtitle: isRecording ? "请按下包含 ⌘ / ⌥ / ⌃ 的新组合键（Esc 取消）" : nil
                    ) {
                        HStack(spacing: 12) {
                            Button {
                                if isRecording {
                                    stopRecording()
                                } else {
                                    startRecording(for: action)
                                }
                            } label: {
                                Text(isRecording ? tr("正在录制…") : binding.displayString)
                                    .font(.system(size: 12, weight: .medium).monospaced())
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(isRecording ? MusicTint.accent : Color.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .frame(minWidth: 84)
                                    .background(
                                        isRecording
                                            ? MusicTint.accent.opacity(0.12)
                                            : Color.primary.opacity(0.05),
                                        in: .rect(cornerRadius: 6, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(
                                                isRecording ? MusicTint.accent : Color.primary.opacity(0.10),
                                                lineWidth: 0.5
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                            .disabled(!mbPrefs.isGlobalHotKeysEnabled)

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
                            .disabled(!mbPrefs.isGlobalHotKeysEnabled)
                        }
                    }
                }
            }

            HStack {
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

// MARK: - Cloud Privacy Visibility & Blacklist Section (`隐私`)

struct DesktopPrivacyAndBlacklistSection: View {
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
        VStack(alignment: .leading, spacing: 32) {
            SettingsSection(title: "个人主页与听歌隐私") {
                SettingsRow(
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
                    .controlSize(.small)
                    .disabled(isLoadingPrivacy || isSavingPrivacy)
                }

                SettingsDivider()

                SettingsRow(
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
                    .controlSize(.small)
                    .disabled(isLoadingPrivacy || isSavingPrivacy)
                }

                SettingsDivider()

                SettingsRow(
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
                    .controlSize(.small)
                    .disabled(isLoadingPrivacy || isSavingPrivacy)
                }

                SettingsDivider()

                SettingsRow(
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
                    .controlSize(.small)
                    .disabled(isLoadingPrivacy || isSavingPrivacy)
                }
            }

            SettingsSection(title: "黑名单管理（\(blockedItems.count)）") {
                if isLoadingBlocks && blockedItems.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().controlSize(.small)
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else if blockedItems.isEmpty {
                    Text(tr("当前黑名单为空。可在歌曲评论右键菜单或用户主页拉黑打扰账号。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 16)
                } else {
                    ForEach(Array(blockedItems.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { SettingsDivider() }
                        HStack(spacing: 12) {
                            DesktopArtworkView(url: item.avatarURL, side: 34, cornerRadius: 17)
                                .frame(width: 34, height: 34)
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
                        .padding(.vertical, 10)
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

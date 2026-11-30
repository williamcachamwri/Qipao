import AppKit
import QipaoLyrics
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Inline, open-canvas Settings view (`设置`) upgraded with Coda / Apple Music Liquid Glass
/// tab capsule choreography, concentric grouped glass sections, and tactile spring buttons.
struct DesktopSettingsView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var settingsTabNamespace
    @State private var showsReset = false

    var body: some View {
        @Bindable var ui = model.ui
        let activeLang = AppLocalization.shared.language

        settingsScrollContainer(ui: $ui)
            .environment(\.locale, activeLang.locale)
            .navigationTitle(Text(tr("设置")))
            .alert(tr("恢复默认设置？"), isPresented: $showsReset) {
                Button(tr("恢复默认"), role: .destructive) { resetPreferences() }
                Button(tr("取消"), role: .cancel) {}
            } message: {
                Text(tr("在线播放音质、歌词时间偏移与桌面歌词外观将恢复为初始设置。"))
            }
    }

    @ViewBuilder
    private func settingsScrollContainer(ui: Bindable<DesktopUIState>) -> some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                headerBar
                    .padding(.bottom, 18)

                tabBar(selection: ui.settingsTab)
                    .padding(.bottom, 26)

                tabContent(for: ui.wrappedValue.settingsTab)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            scroll.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            scroll
        }
        #else
        scroll
        #endif
    }

    // MARK: - Open Canvas Header & Liquid Glass Capsule Tab Strip

    private var headerBar: some View {
        HStack(alignment: .center) {
            Text(tr("设置"))
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.primary)

            Spacer(minLength: 16)

            Button {
                showsReset = true
            } label: {
                Label(tr("恢复默认设置…"), systemImage: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 13, verticalPadding: 6, minHeight: 29))
        }
    }

    private func tabBar(selection: Binding<DesktopSettingsTab>) -> some View {
        SurfaceGlassContainer(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(DesktopSettingsTab.allCases) { tab in
                        let isSelected = selection.wrappedValue == tab
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
                                selection.wrappedValue = tab
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: Self.tabSymbol(for: tab))
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(tab.displayTitle)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(
                            SurfaceGlassChipButtonStyle(
                                isSelected: isSelected,
                                tint: MusicTint.accent,
                                horizontalPadding: 14,
                                verticalPadding: 6.5
                            )
                        )
                        .matchedGeometryEffect(
                            id: tab.id,
                            in: settingsTabNamespace,
                            isSource: false
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private static func tabSymbol(for tab: DesktopSettingsTab) -> String {
        switch tab {
        case .general: return "gearshape"
        case .playback: return "waveform.badge.magnifyingglass"
        case .shortcuts: return "command"
        case .privacy: return "hand.raised"
        case .storage: return "internaldrive"
        case .about: return "info.circle"
        }
    }

    @ViewBuilder
    private func tabContent(for tab: DesktopSettingsTab) -> some View {
        switch tab {
        case .general:
            generalSection
        case .playback:
            playbackAndLyricsSection
        case .shortcuts:
            DesktopShortcutsSection()
        case .privacy:
            DesktopPrivacyAndBlacklistSection()
        case .storage:
            DesktopStorageSection()
        case .about:
            DesktopAboutSection()
        }
    }

    // MARK: - General (`通用`)

    private var generalSection: some View {
        @Bindable var appLoc = AppLocalization.shared
        @Bindable var mbPrefs = model.menuBarPrefs
        @Bindable var dockPrefs = model.dockPlayerPrefs

        return VStack(alignment: .leading, spacing: 26) {
            SettingsSection(title: "语言与外观") {
                SettingsRow(
                    title: "界面语言",
                    subtitle: "切换简体中文、繁体中文或英文界面（实时生效，无需重启）"
                ) {
                    Picker("", selection: $appLoc.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.nativeTitle)
                                .lineLimit(1)
                                .tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

            SettingsSection(title: "菜单栏控制") {
                SettingsRow(
                    title: "显示菜单栏迷你播放器",
                    subtitle: "在 macOS 顶部状态栏常驻汽水音乐快捷控制弹窗"
                ) {
                    Toggle("", isOn: $mbPrefs.isMenuBarEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if mbPrefs.isMenuBarEnabled {
                    SettingsDivider()

                    SettingsRow(
                        title: "状态栏实时显示当前歌词",
                        subtitle: "播放时在顶部状态栏实时跟随当前演唱句，零后台空转开销（⌃⌥M）"
                    ) {
                        Toggle("", isOn: $mbPrefs.showsLyricsInMenuBar)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: "无歌词或暂停时显示歌名与歌手",
                        subtitle: "在状态栏图标旁同步显示正在播放的歌曲与歌手名称"
                    ) {
                        Toggle("", isOn: $mbPrefs.showsSongTitleInMenuBar)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
            }

            SettingsSection(
                title: "程序坞内嵌播放器",
                footer: "启用后将在 macOS 程序坞预留专属槽位并嵌入 Liquid Glass 迷你播放器胶囊，实时跟随程序坞缩放与自动隐藏；关闭后自动恢复原始程序坞布局。"
            ) {
                SettingsRow(
                    title: "在程序坞内嵌迷你播放器",
                    subtitle: "在 Dock 栏内直接显示封面、歌名、切歌控制与动态音浪（⌘⌥⇧D）"
                ) {
                    Toggle("", isOn: $dockPrefs.isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if dockPrefs.isEnabled {
                    SettingsDivider()

                    SettingsRow(
                        title: "左侧图标样式",
                        subtitle: "在胶囊左侧显示当前播放歌曲封面或固定应用图标"
                    ) {
                        Picker("", selection: $dockPrefs.iconStyle) {
                            Text(tr("歌曲封面")).tag(DockMiniPlayerIconStyle.albumArtwork)
                            Text(tr("气泡音图标")).tag(DockMiniPlayerIconStyle.appIcon)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: "胶囊宽度槽位",
                        subtitle: "调整程序坞内预留的宽度跨度"
                    ) {
                        Picker("", selection: $dockPrefs.widthPreset) {
                            Text(tr("紧凑槽位")).tag(DockMiniPlayerWidthPreset.compact)
                            Text(tr("标准槽位")).tag(DockMiniPlayerWidthPreset.standard)
                            Text(tr("宽敞槽位")).tag(DockMiniPlayerWidthPreset.wide)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if !model.dockPlayer.isAccessibilityTrusted {
                        SettingsDivider()

                        SettingsRow(
                            title: "辅助功能精准对齐",
                            subtitle: "授权辅助功能后可实时像素级跟随程序坞缩放、位移与自动隐藏"
                        ) {
                            Button {
                                model.dockPlayer.requestAccessibilityPermission()
                            } label: {
                                Label(tr("前往授权…"), systemImage: "lock.open.display")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .buttonStyle(
                                SurfaceGlassPillButtonStyle(
                                    prominent: true,
                                    tint: MusicTint.accent,
                                    horizontalPadding: 12,
                                    verticalPadding: 5,
                                    minHeight: 27
                                )
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Playback & Lyrics (`播放与歌词`)

    private var playbackAndLyricsSection: some View {
        @Bindable var lyricSettings = Lyrics.settings

        return VStack(alignment: .leading, spacing: 26) {
            SettingsSection(title: "音频与播放") {
                SettingsRow(
                    title: "在线播放音质",
                    subtitle: "原生 CENC 实时解密 AAC / 无损 FLAC / 录音室音质"
                ) {
                    Picker("", selection: $player.preferredQuality) {
                        ForEach(QipaoAudioQuality.allCases) { q in
                            Text(q.displayTitle).tag(q)
                        }
                    }
                    .labelsHidden()
                    .fixedSize(horizontal: true, vertical: false)
                }

                SettingsDivider()

                SettingsRow(
                    title: "原生采样率直通（Bit-Perfect）",
                    subtitle: "根据无损音源自动切换有线耳机或外置 DAC 硬件时钟（44.1 – 384 kHz），消除系统重采样损耗"
                ) {
                    HStack(spacing: 10) {
                        if let rateSummary = bitPerfectRateSummary {
                            Text(rateSummary)
                                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(
                                    player.isBitPerfectSampleRateEnabled && !player.isCurrentOutputBluetooth
                                        ? MusicTint.accent
                                        : .secondary
                                )
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .surfaceLiquidGlass(in: Capsule(), shadowRadius: 2, shadowY: 1)
                        }

                        Toggle("", isOn: $player.isBitPerfectSampleRateEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "无限漫游续播",
                    subtitle: "歌单或队列播放完毕后，自动根据你的听歌口味续播相似好歌"
                ) {
                    Toggle("", isOn: $player.isAutoplayEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "无缝淡入淡出切歌",
                    subtitle: "歌曲尾声双引擎等功率平滑交叉过渡，消除曲间突兀停顿"
                ) {
                    Picker("", selection: Binding(
                        get: { Int(player.crossfadeSeconds.rounded()) },
                        set: { player.crossfadeSeconds = Double($0) }
                    )) {
                        Text(tr("关闭")).tag(0)
                        Text("2s").tag(2)
                        Text("4s").tag(4)
                        Text("6s").tag(6)
                        Text("8s").tag(8)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize(horizontal: true, vertical: false)
                }

                SettingsDivider()

                SettingsRow(
                    title: "智能音量均衡",
                    subtitle: "实时分析音频采样响度并温和补偿增益，避免不同歌曲忽大忽小"
                ) {
                    Toggle("", isOn: $player.isLoudnessNormalizationEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "黑胶唱机封面模式",
                    subtitle: "播放页采用 33⅓ RPM 物理微纹黑胶转盘与循迹金属唱臂"
                ) {
                    Toggle("", isOn: $player.isVinylTurntableMode)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "播放页气氛弹幕",
                    subtitle: "在播放页顶部轻盈漂浮歌曲精选热评，悬停可暂停并一键点赞"
                ) {
                    Toggle("", isOn: $player.isDanmakuEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }

            SettingsSection(title: "桌面悬浮歌词") {
                SettingsRow(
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
                    .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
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
                    .controlSize(.small)
                }
            }

            SettingsSection(
                title: "歌词数据源与同步",
                footer: "「自动」模式优先使用汽水音乐官方逐字 KRC 歌词与双语翻译（`track_v2`），缺失时自动匹配 AMLL TTML、网易云 YRC、QQ 音乐 QRC 与 LRCLIB。"
            ) {
                SettingsRow(
                    title: "歌词数据源",
                    subtitle: "汽水逐字 KRC · AMLL · 网易云音乐 · QQ 音乐 · LRCLIB"
                ) {
                    Picker("", selection: $lyricSettings.lyricsSourcePreference) {
                        ForEach(LyricSourcePreference.allCases, id: \.self) { src in
                            Text(lyricSourceTitle(src)).tag(src)
                        }
                    }
                    .labelsHidden()
                    .fixedSize(horizontal: true, vertical: false)
                }

                SettingsDivider()

                SettingsRow(
                    title: "允许在线获取歌词"
                ) {
                    Toggle("", isOn: $lyricsPrefs.networkAllowed)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "无时间轴时显示纯文本歌词"
                ) {
                    Toggle("", isOn: $lyricsPrefs.showPlain)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "歌词拼音 / 罗马音注音",
                    subtitle: "基于系统原生分词在中日韩歌词上方逐字显示精准多音字拼音与罗马音"
                ) {
                    Toggle("", isOn: $lyricSettings.lyricsRomanizationEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if lyricSettings.lyricsRomanizationEnabled {
                    SettingsDivider()

                    SettingsRow(
                        title: "注音显示范围"
                    ) {
                        Picker("", selection: $lyricSettings.lyricsRomanizationDisplayMode) {
                            Text(tr("全部歌词行")).tag(LyricsTranslationDisplayMode.allLines)
                            Text(tr("仅当前演唱行")).tag(LyricsTranslationDisplayMode.focusedLine)
                        }
                        .labelsHidden()
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "播放页歌词字号",
                    subtitle: "\(Int(lyricSettings.lyricsFontSize.rounded())) pt"
                ) {
                    HStack(spacing: 8) {
                        if Int(lyricSettings.lyricsFontSize.rounded()) != 26 {
                            Button {
                                lyricSettings.lyricsFontSize = 26
                            } label: {
                                Text("26pt")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 9, verticalPadding: 3.5))
                        }

                        Stepper("", value: $lyricSettings.lyricsFontSize, in: 16...44, step: 2)
                            .labelsHidden()
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "桌面悬浮歌词字号",
                    subtitle: "\(Int(lyricsPrefs.desktopLyricsFontSize.rounded())) pt"
                ) {
                    HStack(spacing: 8) {
                        if Int(lyricsPrefs.desktopLyricsFontSize.rounded()) != 28 {
                            Button {
                                lyricsPrefs.desktopLyricsFontSize = 28
                            } label: {
                                Text("28pt")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 9, verticalPadding: 3.5))
                        }

                        Stepper("", value: $lyricsPrefs.desktopLyricsFontSize, in: 18...48, step: 2)
                            .labelsHidden()
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "歌词时间轴偏移",
                    subtitle: localized("%+.1f 秒", lyricsPrefs.offset)
                ) {
                    HStack(spacing: 8) {
                        if abs(lyricsPrefs.offset) > 0.01 {
                            Button {
                                lyricsPrefs.offset = 0
                            } label: {
                                Text("0.0s")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                            .buttonStyle(SurfaceGlassChipButtonStyle(horizontalPadding: 9, verticalPadding: 3.5))
                        }

                        Stepper("", value: $lyricsPrefs.offset, in: -5.0...5.0, step: 0.2)
                            .labelsHidden()
                    }
                }
            }
        }
    }

    private func lyricSourceTitle(_ pref: LyricSourcePreference) -> String {
        switch pref {
        case .automatic: tr("自动（优先汽水音乐逐字 KRC）")
        case .amll: "AMLL TTML"
        case .netease: tr("网易云音乐（YRC）")
        case .qqMusic: tr("QQ 音乐（QRC）")
        case .lrclib: "LRCLIB"
        }
    }

    private var bitPerfectRateSummary: String? {
        let dacHz = player.activeHardwareSampleRateHz
        let srcHz = player.activeSourceSampleRateHz
        if player.isCurrentOutputBluetooth, dacHz >= 8_000 {
            return "\(tr("蓝牙固定时钟")) · \(BitPerfectSampleRateMatcher.formatKHz(dacHz))"
        }
        if srcHz >= 8_000, dacHz >= 8_000 {
            return "\(BitPerfectSampleRateMatcher.formatKHz(srcHz)) → DAC \(BitPerfectSampleRateMatcher.formatKHz(dacHz))"
        }
        if dacHz >= 8_000 {
            return "DAC \(BitPerfectSampleRateMatcher.formatKHz(dacHz))"
        }
        return nil
    }

    private func resetPreferences() {
        player.preferredQuality = .highest
        player.isBitPerfectSampleRateEnabled = false
        player.crossfadeSeconds = 0
        player.isLoudnessNormalizationEnabled = true
        player.isVinylTurntableMode = false
        player.isDanmakuEnabled = false
        Lyrics.settings.lyricsFontSize = 26
        Lyrics.settings.lyricsRomanizationEnabled = true
        Lyrics.settings.lyricsRomanizationDisplayMode = .allLines
        lyricsPrefs.networkAllowed = true
        lyricsPrefs.offset = 0
        lyricsPrefs.showPlain = true
        lyricsPrefs.desktopLyricsRomanization = true
        lyricsPrefs.desktopLyricsLocked = false
        lyricsPrefs.desktopLyricsFontSize = 28
        lyricsPrefs.desktopLyricsPaletteRaw = "classicCrimson"
        model.floatingLyrics.setLocked(false)
        model.menuBarPrefs.resetDefaultHotKeys()
        model.dockPlayerPrefs.iconStyle = .albumArtwork
        model.dockPlayerPrefs.widthPreset = .compact
    }
}

// MARK: - Concentric Liquid Glass Section & Row Primitives

struct SettingsSection<Content: View>: View {
    let title: String?
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(tr(title))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 9)
            }

            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, 16)
            .background(
                Color.primary.opacity(0.032),
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
            }

            if let footer {
                Text(tr(footer))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 9)
            }
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var destructive: Bool = false
    var action: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        let rowBody = HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr(title))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(destructive ? MusicTint.accent : Color.primary)
                    .lineLimit(2)

                if let subtitle, !subtitle.isEmpty {
                    Text(tr(subtitle))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 16)

            trailing()
        }
        .padding(.vertical, 13)
        .frame(minHeight: 48, alignment: .leading)
        .contentShape(.rect)

        if let action {
            Button(action: action) {
                rowBody
                    .padding(.horizontal, 6)
            }
            .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 9))
            .padding(.horizontal, -6)
        } else {
            rowBody
        }
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.065))
            .frame(height: 0.5)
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
        Text(tr(text))
            .font(.system(size: 13, weight: isBold ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(isBold ? .primary : .secondary)
            .lineLimit(1)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.tertiary)
    }
}

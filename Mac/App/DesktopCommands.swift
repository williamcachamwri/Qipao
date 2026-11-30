import AppKit
import QipaoCore
import Support
import SwiftUI

/// 应用主菜单栏命令集合，涵盖播放控制、音效音质、侧栏与页面快捷跳转。
struct DesktopCommands: Commands {
    let model: DesktopAppModel

    var body: some Commands {
        let lang = AppLocalization.shared.language
        let aboutLabel = lang == .en ? "About 气泡音" : (lang == .zhHant ? "關於 气泡音" : "关于 气泡音")
        CommandGroup(replacing: .appInfo) {
            Button(aboutLabel) {
                NSApp.activate(ignoringOtherApps: true)
                model.ui.openSettings(tab: .about)
            }
            Button(tr("检查更新…")) {
                model.updater.checkForUpdates()
            }
            .disabled(!model.updater.canCheckForUpdates)
        }
        CommandGroup(replacing: .appSettings) {
            Button(tr("设置…")) {
                NSApp.activate(ignoringOtherApps: true)
                model.ui.openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .help) {
            Button(tr("键盘快捷键…")) {
                NSApp.activate(ignoringOtherApps: true)
                model.ui.openSettings(tab: .shortcuts)
            }
            Divider()
            Button(aboutLabel) {
                NSApp.activate(ignoringOtherApps: true)
                model.ui.openSettings(tab: .about)
            }
        }
        DesktopSystemCommands()
        DesktopPlaybackCommands(model: model)
        DesktopNavigationCommands(model: model)
    }
}

private struct DesktopSystemCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .systemServices) {}
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .toolbar) {}
        CommandGroup(replacing: .sidebar) {}
        CommandGroup(replacing: .windowArrangement) {}
    }
}

private struct DesktopPlaybackCommands: Commands {
    let model: DesktopAppModel

    var body: some Commands {
        let _ = AppLocalization.shared.language
        CommandMenu(tr("控制")) {
            Button(tr("播放 / 暂停")) {
                model.player.toggle()
            }
            .keyboardShortcut(DesktopPlaybackKeyboardShortcuts.togglePlayback)

            Button(tr("上一首")) {
                model.player.previous()
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)

            Button(tr("下一首")) {
                model.player.next()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)

            Divider()

            Button(tr("随机播放")) {
                let player = model.player
                player.setShuffled(!player.isShuffled)
            }
            .keyboardShortcut("s", modifiers: [.command, .option])

            Button(tr("循环模式")) {
                model.player.cycleRepeatMode()
            }
            .keyboardShortcut("r", modifiers: [.command, .option])

            Menu(tr("汽水音效")) {
                ForEach(QipaoAudioEffect.allCases) { preset in
                    Button(preset.displayTitle) {
                        model.player.audioEffect = preset
                    }
                }
            }

            Menu(tr("音质选择")) {
                ForEach(QipaoAudioQuality.allCases) { quality in
                    Button(quality.displayTitle) {
                        model.player.preferredQuality = quality
                    }
                }
            }

            Menu(tr("倍速播放")) {
                ForEach(QipaoPlaybackSpeed.allCases) { speed in
                    Button(speed.menuTitle) {
                        model.player.playbackRate = speed.rawValue
                    }
                }
            }

            Menu(tr("音频输出设备")) {
                ForEach(OutputDeviceMonitor.availableOutputDevices()) { dev in
                    Button(dev.isCurrentDefault ? "✓ \(dev.name)" : dev.name) {
                        model.player.selectAudioOutputDevice(dev.id)
                    }
                }
            }

            Button(tr("跳至副歌高潮")) {
                model.player.seekToChorus()
            }
            .keyboardShortcut("g", modifiers: [.command, .option])
            .disabled(model.player.effectiveChorus == nil)

            Button(tr("K歌伴奏模式")) {
                model.player.toggleVocalSingMode()
            }
            .keyboardShortcut("v", modifiers: [.command, .option])

            Button(tr("喜欢 / 取消喜欢当前歌曲")) {
                if let current = model.player.current {
                    model.library.toggleFavorite(current)
                }
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(model.player.current == nil)

            Divider()

            Button(tr("歌词")) { model.ui.toggleInspector(.lyrics) }
                .keyboardShortcut("l", modifiers: [.command, .shift])

            Button(tr("歌曲评论")) { model.ui.toggleInspector(.comments) }
                .keyboardShortcut("k", modifiers: [.command, .shift])

            Button(tr("播放队列")) { model.ui.toggleInspector(.queue) }
                .keyboardShortcut("q", modifiers: [.command, .shift])

            Divider()

            Button(tr("开启 / 关闭桌面歌词")) {
                model.floatingLyrics.toggle()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Button(tr("锁定 / 解锁桌面歌词")) {
                model.floatingLyrics.setLocked(!model.lyricsPrefs.desktopLyricsLocked)
            }
            .keyboardShortcut("l", modifiers: [.command, .option])

            Button(tr("开启 / 关闭程序坞迷你播放器")) {
                model.dockPlayer.toggle()
            }
            .keyboardShortcut("d", modifiers: [.command, .option, .shift])
        }
    }
}

private struct DesktopNavigationCommands: Commands {
    let model: DesktopAppModel

    var body: some Commands {
        let _ = AppLocalization.shared.language
        CommandMenu(tr("浏览")) {
            Button(tr("搜索")) { model.ui.selection = .search }
                .keyboardShortcut("f", modifiers: .command)
            Button(tr("推荐")) { model.ui.selection = .home }
                .keyboardShortcut("1", modifiers: .command)
            Button(tr("发现")) { model.ui.selection = .discover }
                .keyboardShortcut("2", modifiers: .command)
            Button(tr("听抖音")) { model.ui.selection = .listenDouyin }
                .keyboardShortcut("5", modifiers: .command)

            Divider()

            Button(tr("我喜欢的音乐")) { model.ui.selection = .liked }
                .keyboardShortcut("3", modifiers: .command)
            Button(tr("歌单")) { model.ui.selection = .playlists }
                .keyboardShortcut("4", modifiers: .command)

            Divider()

            Button(tr("导入本地音乐…")) {
                Task {
                    let count = await model.library.promptImportAudioFiles()
                    if count > 0 {
                        model.ui.isNowPlayingPresented = false
                        model.ui.selection = .downloaded
                        model.catalog.showToast("已导入 \(count) 首本地音乐")
                    }
                }
            }
            .keyboardShortcut("i", modifiers: .command)

            Button(tr("打开汽水分享口令 / 链接…")) {
                model.ui.showsOpenLinkSheet = true
            }
            .keyboardShortcut("u", modifiers: .command)

            Button(tr("听歌识曲…")) {
                model.ui.showsSongRecognizerSheet = true
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button(tr("AI 创作音乐…")) {
                model.ui.showsAICreationStudioSheet = true
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])

            Divider()

            Button(tr("个人主页")) { model.ui.openProfile() }
                .keyboardShortcut("0", modifiers: .command)
        }
    }
}

enum DesktopPlaybackKeyboardShortcuts {
    static let togglePlayback = KeyboardShortcut(" ", modifiers: [])
}

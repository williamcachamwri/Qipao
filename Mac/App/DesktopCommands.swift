import QishuiCore
import SwiftUI

struct DesktopCommands: Commands {
    let model: DesktopAppModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Giới thiệu về Qishui Music") {
                model.ui.openSettingsAtAbout = true
                model.ui.sheet = .settings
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
        CommandGroup(replacing: .help) {}
    }
}

private struct DesktopPlaybackCommands: Commands {
    let model: DesktopAppModel

    var body: some Commands {
        CommandMenu("Điều khiển") {
            Button("Phát / Tạm dừng") {
                model.player.toggle()
            }
            .keyboardShortcut(DesktopPlaybackKeyboardShortcuts.togglePlayback)

            Button("Bài trước") {
                model.player.previous()
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)

            Button("Bài tiếp theo") {
                model.player.next()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)

            Divider()

            Button("Phát ngẫu nhiên") {
                let player = model.player
                player.setShuffled(!player.isShuffled)
            }
            .keyboardShortcut("s", modifiers: [.command, .option])

            Button("Lặp lại") {
                model.player.cycleRepeatMode()
            }
            .keyboardShortcut("r", modifiers: [.command, .option])

            Menu("Chất lượng âm thanh") {
                ForEach(QishuiAudioQuality.allCases) { quality in
                    Button(quality.displayTitle) {
                        model.player.preferredQuality = quality
                    }
                }
            }

            Divider()

            Button("Lời bài hát") { model.ui.toggleInspector(.lyrics) }
                .keyboardShortcut("l", modifiers: [.command, .shift])

            Button("Bình luận bài hát") { model.ui.toggleInspector(.comments) }
                .keyboardShortcut("k", modifiers: [.command, .shift])

            Button("Hàng đợi") { model.ui.toggleInspector(.queue) }
                .keyboardShortcut("q", modifiers: [.command, .shift])

            Divider()

            Button("Bật / Tắt lời bài hát nổi trên Desktop") {
                model.floatingLyrics.toggle()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Button("Khoá / Mở khoá chuột lời bài hát nổi") {
                model.floatingLyrics.setLocked(!model.lyricsPrefs.desktopLyricsLocked)
            }
            .keyboardShortcut("l", modifiers: [.command, .option])
        }
    }
}

private struct DesktopNavigationCommands: Commands {
    let model: DesktopAppModel

    var body: some Commands {
        CommandMenu("Điều hướng") {
            Button("Tìm kiếm") { model.ui.selection = .search }
                .keyboardShortcut("f", modifiers: .command)
            Button("Trang chủ") { model.ui.selection = .home }
                .keyboardShortcut("1", modifiers: .command)
            Button("Khám phá & Bảng xếp hạng") { model.ui.selection = .discover }
                .keyboardShortcut("2", modifiers: .command)

            Divider()

            Button("Yêu thích") { model.ui.selection = .liked }
                .keyboardShortcut("3", modifiers: .command)
            Button("Danh sách") { model.ui.selection = .playlists }
                .keyboardShortcut("4", modifiers: .command)
            Button("Nhạc trên máy") { model.ui.selection = .localMusic }
                .keyboardShortcut("5", modifiers: .command)
        }
    }
}

enum DesktopPlaybackKeyboardShortcuts {
    static let togglePlayback = KeyboardShortcut(" ", modifiers: [])
}

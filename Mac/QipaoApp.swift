import AppKit
import Support
import SwiftUI

/// 应用启动入口，初始化首选界面语言后挂载主窗口场景。
@main
enum QipaoBootstrap {
    static func main() {
        let saved = UserDefaults.standard.string(forKey: "qipao.app.language") ?? "zh-Hans"
        UserDefaults.standard.set([saved], forKey: "AppleLanguages")
        QipaoApp.main()
    }
}

struct QipaoApp: App {
    @NSApplicationDelegateAdaptor(DesktopAppDelegate.self) private var appDelegate

    private var model: DesktopAppModel { appDelegate.model }

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        let _ = AppLocalization.shared.language
        WindowGroup("气泡音") {
            DesktopRootView()
                .environment(model)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(model.library)
                .environmentObject(model.player)
                .environmentObject(model.lyrics)
                .environmentObject(model.lyricsPrefs)
                .environmentObject(model.artwork)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowToolbarLabelStyle(fixed: .iconOnly)
        .defaultSize(width: 1_085, height: 651)
        .commands {
            DesktopCommands(model: model)
        }
    }
}

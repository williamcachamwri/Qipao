import AppKit
import Support
import SwiftUI

@main
enum QipaoBootstrap {
    static func main() {
        let saved = UserDefaults.standard.string(forKey: "qishui.app.language") ?? "zh-Hans"
        UserDefaults.standard.set([saved], forKey: "AppleLanguages")
        QishuiMacApp.main()
    }
}

struct QishuiMacApp: App {
    @NSApplicationDelegateAdaptor(DesktopAppDelegate.self) private var appDelegate

    private var model: DesktopAppModel { appDelegate.model }

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        let _ = AppLocalization.shared.language
        WindowGroup(tr("气泡音")) {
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

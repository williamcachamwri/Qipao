import AppKit
import Support
import SwiftUI

@main
struct QishuiMacApp: App {
    @NSApplicationDelegateAdaptor(DesktopAppDelegate.self) private var appDelegate

    private var model: DesktopAppModel { appDelegate.model }

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    var body: some Scene {
        WindowGroup(tr("汽水音乐")) {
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
        .defaultSize(width: 1_272, height: 680)
        .commands {
            DesktopCommands(model: model)
        }

        Settings {
            DesktopSettingsView()
                .environment(model)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(model.library)
                .environmentObject(model.player)
                .environmentObject(model.lyricsPrefs)
                .environmentObject(model.artwork)
        }
        .windowResizability(.contentSize)
    }
}

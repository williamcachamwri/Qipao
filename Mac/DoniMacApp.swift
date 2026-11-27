import AppKit
import SwiftUI

@main
struct QishuiMacApp: App {
    @NSApplicationDelegateAdaptor(DesktopAppDelegate.self) private var appDelegate

    private var model: DesktopAppModel { appDelegate.model }

    init() {
        NSWindow.allowsAutomaticWindowTabbing = false
        if !DoniLanguage.isChosen {
            DoniLanguage.followDevice()
        }
    }

    var body: some Scene {
        WindowGroup("Qishui Music") {
            DesktopRootView()
                .environment(model)
                .environmentObject(model.session)
                .environmentObject(model.catalog)
                .environmentObject(model.library)
                .environmentObject(model.player)
                .environmentObject(model.lyrics)
                .environmentObject(model.lyricsPrefs)
                .environmentObject(model.artwork)
                .frame(
                    minWidth: DesktopMainWindowMetrics.minimumContentWidth,
                    minHeight: DesktopMainWindowMetrics.minimumContentHeight
                )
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

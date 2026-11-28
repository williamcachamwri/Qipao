import AppKit
import QishuiCore
import SwiftUI

extension View {
    func desktopLaunchExperience() -> some View {
        modifier(DesktopLaunchExperienceModifier())
    }
}

private struct DesktopLaunchExperienceModifier: ViewModifier {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    @State private var hasInspectedClipboard = false
    @State private var hasCheckedUpdatesOnLaunch = false
    @State private var detectedTrackID: String?
    @State private var update: UpdateAlert?

    func body(content: Content) -> some View {
        content
            .task {
                inspectClipboardIfNeeded()
                await checkUpdatesSilentlyIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                inspectClipboardIfNeeded()
            }
            .alert(tr("检测到剪贴板中的汽水音乐分享链接"), isPresented: detectedPresented) {
                Button(tr("立即播放")) { playDetectedTrack() }
                Button(tr("忽略"), role: .cancel) { detectedTrackID = nil }
            } message: {
                Text(localized("剪贴板中包含汽水音乐歌曲 ID（%@），是否立即播放？", detectedTrackID ?? ""))
            }
            .updateAlert($update)
    }

    private var detectedPresented: Binding<Bool> {
        Binding(
            get: { detectedTrackID != nil },
            set: { if !$0 { detectedTrackID = nil } }
        )
    }

    private func inspectClipboardIfNeeded() {
        guard !hasInspectedClipboard, scenePhase == .active,
              model.session.isAuthorized else {
            return
        }
        hasInspectedClipboard = true
        guard let text = NSPasteboard.general.string(forType: .string),
              let trackID = Self.extractQishuiTrackID(from: text) else {
            return
        }
        detectedTrackID = trackID
    }

    private func checkUpdatesSilentlyIfNeeded() async {
        guard !hasCheckedUpdatesOnLaunch, AppUpdateSettings.checksOnLaunch else { return }
        hasCheckedUpdatesOnLaunch = true
        let current = AppVersion.displayName(AppVersion.current)
        if let result = try? await AppUpdateService.check(currentVersion: current), result.hasUpdate {
            update = .available(result, version: current)
        }
    }

    private func playDetectedTrack() {
        guard let id = detectedTrackID else { return }
        detectedTrackID = nil
        let placeholder = QishuiTrack(id: id, name: tr("汽水单曲 #\(id.suffix(6))"))
        model.player.play(placeholder, in: [placeholder])
    }

    private static func extractQishuiTrackID(from text: String) -> String? {
        guard text.contains("qishui") || text.contains("douyin.com") else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"track_id=(\d{15,22})"#),
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else {
            return nil
        }
        return (text as NSString).substring(with: match.range(at: 1))
    }
}

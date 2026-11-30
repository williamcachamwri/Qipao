import AppKit
import QipaoCore
import SwiftUI

extension View {
    func desktopLaunchExperience() -> some View {
        modifier(DesktopLaunchExperienceModifier())
    }
}

/// 首次激活窗口时检测剪贴板中的汽水分享链接并提示播放。
private struct DesktopLaunchExperienceModifier: ViewModifier {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    @State private var hasInspectedClipboard = false
    @State private var detectedTrackID: String?

    func body(content: Content) -> some View {
        content
            .task {
                inspectClipboardIfNeeded()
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
              let trackID = Self.extractQipaoTrackID(from: text) else {
            return
        }
        detectedTrackID = trackID
    }

    private func playDetectedTrack() {
        guard let id = detectedTrackID else { return }
        detectedTrackID = nil
        let placeholder = QipaoTrack(id: id, name: tr("汽水单曲 #\(id.suffix(6))"))
        model.player.play(placeholder, in: [placeholder])
    }

    private static let trackIDRegex = try? NSRegularExpression(pattern: #"track_id=(\d{15,22})"#)

    private static func extractQipaoTrackID(from text: String) -> String? {
        guard text.contains("qishui.com") || text.contains("douyin.com") else { return nil }
        guard let regex = trackIDRegex,
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else {
            return nil
        }
        return (text as NSString).substring(with: match.range(at: 1))
    }
}

import Foundation
import SwiftUI

struct UpdateAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    let releaseURL: URL?
    let downloadURL: URL?

    static func available(_ result: AppUpdateResult, version: String) -> UpdateAlert {
        let baseMessage = localized(
            "当前版本 %@，最新版本 %@。可前往发布页查看更新详情。",
            version,
            AppVersion.displayName(result.latestVersion)
        )
        let fullMessage: String
        if let notes = result.releaseNotes, !notes.isEmpty {
            fullMessage = "\(baseMessage)\n\n\(notes)"
        } else {
            fullMessage = baseMessage
        }
        return UpdateAlert(
            title: tr("发现新版本"),
            message: fullMessage,
            releaseURL: result.releaseURL,
            downloadURL: result.downloadURL
        )
    }

    static func current(version: String) -> UpdateAlert {
        UpdateAlert(
            title: tr("已是最新版本"),
            message: localized("当前版本 %@ 已是最新。", version),
            releaseURL: nil,
            downloadURL: nil
        )
    }

    static func failed(_ error: Error) -> UpdateAlert {
        UpdateAlert(
            title: tr("检查更新失败"),
            message: (error as? AppUpdateError).map(\.message) ?? error.localizedDescription,
            releaseURL: nil,
            downloadURL: nil
        )
    }
}

extension View {
    func updateAlert(_ alert: Binding<UpdateAlert?>) -> some View {
        modifier(UpdateAlertModifier(alert: alert))
    }
}

private struct UpdateAlertModifier: ViewModifier {
    @Binding var alert: UpdateAlert?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.alert(alert?.title ?? "",
                      isPresented: presented, presenting: alert) { shown in
            if let direct = shown.downloadURL {
                Button(tr("下载更新包")) { openURL(direct) }
            }
            if let url = shown.releaseURL {
                Button(tr("前往发布页")) { openURL(url) }
                Button(tr("稍后再说"), role: .cancel) {}
            } else {
                Button(tr("知道了"), role: .cancel) {}
            }
        } message: { shown in
            Text(shown.message)
        }
    }

    private var presented: Binding<Bool> {
        Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })
    }
}

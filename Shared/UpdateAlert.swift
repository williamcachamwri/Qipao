import Foundation
import SwiftUI

struct UpdateAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
    let releaseURL: URL?

    static func available(_ result: AppUpdateResult, version: String) -> UpdateAlert {
        UpdateAlert(
            title: tr("发现新版本"),
            message: localized("当前版本 %@，最新版本 %@。可前往发布页查看更新详情。",
                               version, AppVersion.displayName(result.latestVersion)),
            releaseURL: result.releaseURL
        )
    }

    static func current(version: String) -> UpdateAlert {
        UpdateAlert(
            title: tr("已是最新版本"),
            message: localized("当前版本 %@ 已是最新。", version),
            releaseURL: nil
        )
    }

    static func failed(_ error: Error) -> UpdateAlert {
        UpdateAlert(
            title: tr("检查更新失败"),
            message: (error as? AppUpdateError).map(\.message) ?? "\(error)",
            releaseURL: nil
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

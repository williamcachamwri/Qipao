import AppKit
import Foundation
import Observation
import Sparkle

// 封装原生自动更新框架、数字签名校验与原地无缝重启的更新控制器
@MainActor
@Observable
final class SparkleUpdaterController: NSObject, SPUUpdaterDelegate {
    static let repositoryURL = URL(string: "https://github.com/williamcachamwri/Qipao")!
    static let defaultAppcastURL = URL(string: "https://github.com/williamcachamwri/Qipao/releases/latest/download/appcast.xml")!

    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var autoCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var autoDownloadObservation: NSKeyValueObservation?

    private(set) var canCheckForUpdates = false
    private(set) var automaticallyChecksForUpdates = true
    private(set) var automaticallyDownloadsUpdates = false

    override init() {
        super.init()
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        self.controller = controller

        let updater = controller.updater
        // 清理用户配置中残留的历史更新源覆盖地址
        _ = updater.clearFeedURLFromUserDefaults()
        updater.httpHeaders = [
            "Cache-Control": "no-cache",
            "Pragma": "no-cache"
        ]

        self.canCheckForUpdates = updater.canCheckForUpdates
        self.automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates

        canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            guard let next = change.newValue else { return }
            Task { @MainActor [weak self] in
                guard let self, self.canCheckForUpdates != next else { return }
                self.canCheckForUpdates = next
            }
        }
        autoCheckObservation = updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) { [weak self] _, change in
            guard let next = change.newValue else { return }
            Task { @MainActor [weak self] in
                guard let self, self.automaticallyChecksForUpdates != next else { return }
                self.automaticallyChecksForUpdates = next
            }
        }
        autoDownloadObservation = updater.observe(\.automaticallyDownloadsUpdates, options: [.initial, .new]) { [weak self] _, change in
            guard let next = change.newValue else { return }
            Task { @MainActor [weak self] in
                guard let self, self.automaticallyDownloadsUpdates != next else { return }
                self.automaticallyDownloadsUpdates = next
            }
        }
    }

    // 唤起原生软件更新检查窗口
    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
        if automaticallyChecksForUpdates != enabled {
            automaticallyChecksForUpdates = enabled
        }
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        controller.updater.automaticallyDownloadsUpdates = enabled
        if automaticallyDownloadsUpdates != enabled {
            automaticallyDownloadsUpdates = enabled
        }
    }

    // MARK: - 更新源代理

    func feedURLString(for updater: SPUUpdater) -> String? {
        if let customFeed = ProcessInfo.processInfo.environment["QIPAO_TEST_SUFEED_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !customFeed.isEmpty {
            return customFeed
        }
        return nil
    }
}

import AppKit
import Foundation
import Observation
import Sparkle

/// Wraps Sparkle 2's native `SPUStandardUpdaterController` (`SUUpdateAlert` window, EdDSA + code-signature verification,
/// automatic download/install, and seamless in-place relaunch preserving macOS TCC permissions).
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
        // Ensure any stale legacy feed URL override in UserDefaults never shadows Info.plist / delegate feed URL.
        _ = updater.clearFeedURLFromUserDefaults()
        updater.httpHeaders = [
            "Cache-Control": "no-cache",
            "Pragma": "no-cache"
        ]

        self.canCheckForUpdates = updater.canCheckForUpdates
        self.automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates

        canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] upd, _ in
            let next = upd.canCheckForUpdates
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = next
            }
        }
        autoCheckObservation = updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) { [weak self] upd, _ in
            let next = upd.automaticallyChecksForUpdates
            Task { @MainActor [weak self] in
                self?.automaticallyChecksForUpdates = next
            }
        }
        autoDownloadObservation = updater.observe(\.automaticallyDownloadsUpdates, options: [.initial, .new]) { [weak self] upd, _ in
            let next = upd.automaticallyDownloadsUpdates
            Task { @MainActor [weak self] in
                self?.automaticallyDownloadsUpdates = next
            }
        }
    }

    /// Opens Sparkle's genuine native AppKit update window (`SUUpdateAlert`).
    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
        automaticallyChecksForUpdates = enabled
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        controller.updater.automaticallyDownloadsUpdates = enabled
        automaticallyDownloadsUpdates = enabled
    }

    // MARK: - SPUUpdaterDelegate

    func feedURLString(for updater: SPUUpdater) -> String? {
        if let customFeed = ProcessInfo.processInfo.environment["QIPAO_TEST_SUFEED_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !customFeed.isEmpty {
            return customFeed
        }
        return nil
    }
}

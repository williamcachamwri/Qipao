import AppKit
import Foundation
import QishuiCore
import Support

/// Reactive Qishui Music authentication & user session coordinator (`@EnvironmentObject`).
@MainActor
final class QishuiSession: ObservableObject {
    @Published private(set) var hasAnswered = false
    @Published private(set) var isAuthorized = false
    @Published private(set) var profile: QishuiUserProfile?
    @Published private(set) var stats: QishuiUserStats?
    @Published private(set) var accountPhoto: DoniImage?
    @Published private(set) var isBusy = false
    @Published var lastError: String?

    let qrController: QishuiPassportQRController
    let client: QishuiHTTPClient
    let accountService: QishuiAccountService
    var onSessionEnded: (@MainActor () async -> Void)?

    private var started = false
    nonisolated(unsafe) private var expiryObserver: NSObjectProtocol?

    init(client: QishuiHTTPClient = .shared) {
        self.client = client
        self.accountService = QishuiAccountService(client: client)
        self.qrController = QishuiPassportQRController(
            cookieJar: client.cookieJar,
            identity: client.identity
        )
        self.qrController.onAuthenticated = { [weak self] in
            await self?.verifySessionAndLoadProfile()
        }
        self.expiryObserver = NotificationCenter.default.addObserver(
            forName: .qishuiSessionDidExpire,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.handleRemoteExpiry()
            }
        }
    }

    deinit {
        if let expiryObserver {
            NotificationCenter.default.removeObserver(expiryObserver)
        }
    }

    func start() {
        guard !started else { return }
        started = true

        Task {
            if client.cookieJar.hasAuthenticatedSession {
                await verifySessionAndLoadProfile()
            } else {
                hasAnswered = true
                isAuthorized = false
                qrController.startQRSession()
            }
        }
    }

    func verifySessionAndLoadProfile() async {
        isBusy = true
        lastError = nil
        defer {
            isBusy = false
            hasAnswered = true
        }

        do {
            let resp = try await accountService.getMyInfo()
            if let me = resp.myInfo, !me.id.isEmpty {
                profile = me
                stats = resp.myStats
                isAuthorized = true
                qrController.stopPolling()
                await loadAvatar(from: me.bestAvatarURL)
            } else {
                isAuthorized = false
                lastError = "Phiên đăng nhập không hợp lệ hoặc đã hết hạn."
                client.cookieJar.clear()
                qrController.startQRSession()
            }
        } catch {
            // If network temporarily failed while cookies exist, only invalidate on explicit auth failure
            if case QishuiAPIError.sessionExpired = error {
                client.cookieJar.clear()
                isAuthorized = false
                qrController.startQRSession()
            } else if client.cookieJar.hasAuthenticatedSession {
                lastError = error.localizedDescription
                isAuthorized = false
                qrController.startQRSession()
            } else {
                isAuthorized = false
                qrController.startQRSession()
            }
        }
    }

    /// Imports a raw `Cookie:` string (or JSON session map) and verifies against `GET /luna/pc/me`.
    func signInWithCookieString(_ rawCookie: String) async -> Bool {
        lastError = nil
        guard client.cookieJar.importRawCookieString(rawCookie, persistChanges: true) else {
            lastError = "Chuỗi cookie không chứa khóa phiên Qishui hợp lệ (`sessionid` / `sid_tt` / `ssid_ucp_v1`)."
            return false
        }
        await verifySessionAndLoadProfile()
        return isAuthorized
    }

    func logOut() {
        qrController.stopPolling()
        client.cookieJar.clear()
        profile = nil
        stats = nil
        accountPhoto = nil
        isAuthorized = false
        lastError = nil
        qrController.startQRSession()
    }

    func shutdown() {
        qrController.stopPolling()
    }

    private func handleRemoteExpiry() async {
        guard isAuthorized else { return }
        await onSessionEnded?()
        logOut()
        lastError = "Phiên đăng nhập Qishui đã hết hạn, vui lòng quét mã QR để đăng nhập lại."
    }

    private func loadAvatar(from url: URL?) async {
        guard let url else { return }
        await CoverArtwork.shared.load(url: url, side: 96)
        accountPhoto = CoverArtwork.shared.image(forURL: url, side: 96)
    }
}

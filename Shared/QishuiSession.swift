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
    @Published private(set) var listenStats: QishuiMyListenStatsResponse?
    @Published private(set) var vipTier: QishuiVIPTier = .none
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
            async let meTask = accountService.getMyInfo()
            async let commerceTask = try? accountService.getCommerceInfo()
            async let listenStatsTask = try? accountService.getMyListenStats()
            let (resp, commerce, listenStats) = await (try meTask, commerceTask, listenStatsTask)

            if let me = resp.myInfo, !me.id.isEmpty {
                profile = me
                self.listenStats = listenStats
                var mergedStats = resp.myStats ?? QishuiUserStats()
                if let dur = listenStats?.resolvedListenDuration {
                    if let totalSecs = dur.totalDuration, totalSecs > 0 {
                        mergedStats.listenDurationSeconds = max(mergedStats.listenDurationSeconds ?? 0, totalSecs)
                        Library.shared.noteServerListenSeconds(totalSecs)
                    }
                    if let weekSecs = dur.weekDuration, weekSecs >= 0 {
                        mergedStats.weekListenDurationSeconds = weekSecs
                    }
                    if let sub = dur.subTitle, !sub.isEmpty {
                        mergedStats.listenDurationSubtitle = sub
                    }
                }
                stats = mergedStats
                let commerceTier = commerce?.membership?.vipTier ?? .none
                vipTier = commerceTier != .none ? commerceTier : me.vipTier
                isAuthorized = true
                qrController.stopPolling()
                await loadAvatar(from: me.bestAvatarURL)
            } else {
                isAuthorized = false
                vipTier = .none
                lastError = tr("登录状态无效或已过期，请重新扫码登录")
                client.cookieJar.clear()
                qrController.startQRSession()
            }
        } catch {
            if case QishuiAPIError.sessionExpired = error {
                client.cookieJar.clear()
                isAuthorized = false
                vipTier = .none
                qrController.startQRSession()
            } else if client.cookieJar.hasAuthenticatedSession {
                lastError = error.localizedDescription
                isAuthorized = false
                vipTier = .none
                qrController.startQRSession()
            } else {
                isAuthorized = false
                vipTier = .none
                qrController.startQRSession()
            }
        }
    }

    func logOut() {
        qrController.stopPolling()
        client.cookieJar.clear()
        profile = nil
        stats = nil
        listenStats = nil
        vipTier = .none
        accountPhoto = nil
        isAuthorized = false
        lastError = nil
        qrController.startQRSession()
    }

    func toggleFriendListenDurationLike(userID: String) async {
        guard !userID.isEmpty, var rankings = listenStats?.friendRankings?.rankings else { return }
        guard let idx = rankings.firstIndex(where: { $0.userBrief?.id == userID || $0.id == userID }) else { return }
        let newLiked = !(rankings[idx].likedByMe ?? false)
        rankings[idx].likedByMe = newLiked
        let prevCount = rankings[idx].likedCount ?? 0
        rankings[idx].likedCount = max(0, prevCount + (newLiked ? 1 : -1))
        listenStats?.friendRankings?.rankings = rankings
        try? await accountService.setFriendListenDurationLiked(userID: userID, liked: newLiked)
    }

    func shutdown() {
        qrController.stopPolling()
    }

    private func handleRemoteExpiry() async {
        guard isAuthorized else { return }
        await onSessionEnded?()
        logOut()
        lastError = tr("汽水音乐登录已过期，请重新扫码登录")
    }

    private func loadAvatar(from url: URL?) async {
        guard let url else { return }
        await CoverArtwork.shared.load(url: url, side: 96)
        accountPhoto = CoverArtwork.shared.image(forURL: url, side: 96)
    }
}

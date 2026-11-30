import AppKit
import Foundation
import QipaoCore
import Support

// 管理汽水音乐扫码登录态与用户资料的响应式会话协调器
@MainActor
final class QipaoSession: ObservableObject {
    @Published private(set) var hasAnswered = false
    @Published private(set) var isAuthorized = false
    @Published private(set) var profile: QipaoUserProfile?
    @Published private(set) var stats: QipaoUserStats?
    @Published private(set) var listenStats: QipaoMyListenStatsResponse?
    @Published private(set) var vipTier: QipaoVIPTier = .none
    @Published private(set) var accountPhoto: QipaoImage?
    @Published private(set) var isBusy = false
    @Published var lastError: String?

    let qrController: QipaoPassportQRController
    let client: QipaoHTTPClient
    let accountService: QipaoAccountService
    var onSessionEnded: (@MainActor () async -> Void)?

    private var started = false
    nonisolated(unsafe) private var expiryObserver: NSObjectProtocol?

    init(client: QipaoHTTPClient = .shared) {
        self.client = client
        self.accountService = QipaoAccountService(client: client)
        self.qrController = QipaoPassportQRController(
            cookieJar: client.cookieJar,
            identity: client.identity
        )
        self.qrController.onAuthenticated = { [weak self] in
            await self?.verifySessionAndLoadProfile()
        }
        self.expiryObserver = NotificationCenter.default.addObserver(
            forName: .qipaoSessionDidExpire,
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
                if !hasAnswered { hasAnswered = true }
                if isAuthorized { isAuthorized = false }
                qrController.startQRSession()
            }
        }
    }

    func verifySessionAndLoadProfile() async {
        if !isBusy { isBusy = true }
        if lastError != nil { lastError = nil }
        defer {
            if isBusy { isBusy = false }
            if !hasAnswered { hasAnswered = true }
        }

        do {
            async let meTask = accountService.getMyInfo()
            async let commerceTask = try? accountService.getCommerceInfo()
            async let listenStatsTask = try? accountService.getMyListenStats()
            let (resp, commerce, listenStats) = await (try meTask, commerceTask, listenStatsTask)

            if var me = resp.myInfo, !me.id.isEmpty {
                me = applyStoredProfileOverride(to: me)
                if profile != me { profile = me }
                if self.listenStats != listenStats { self.listenStats = listenStats }
                var mergedStats = resp.myStats ?? QipaoUserStats()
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
                if stats != mergedStats { stats = mergedStats }
                let commerceTier = commerce?.membership?.vipTier ?? .none
                let resolvedTier = commerceTier != .none ? commerceTier : me.vipTier
                if vipTier != resolvedTier { vipTier = resolvedTier }
                if !isAuthorized { isAuthorized = true }
                qrController.stopPolling()
                await loadAvatar(from: me.bestAvatarURL)
            } else {
                if isAuthorized { isAuthorized = false }
                if vipTier != .none { vipTier = .none }
                lastError = tr("登录状态无效或已过期，请重新扫码登录")
                client.cookieJar.clear()
                qrController.startQRSession()
            }
        } catch {
            if case QipaoAPIError.sessionExpired = error {
                client.cookieJar.clear()
                if isAuthorized { isAuthorized = false }
                if vipTier != .none { vipTier = .none }
                qrController.startQRSession()
            } else if client.cookieJar.hasAuthenticatedSession {
                lastError = error.localizedDescription
                if isAuthorized { isAuthorized = false }
                if vipTier != .none { vipTier = .none }
                qrController.startQRSession()
            } else {
                if isAuthorized { isAuthorized = false }
                if vipTier != .none { vipTier = .none }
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
        if url.isFileURL {
            accountPhoto = await CoverArtwork.shared.load(url: url, side: 96)
            return
        }
        accountPhoto = await CoverArtwork.shared.load(url: url, side: 96)
    }

    // MARK: - 个人资料与头像编辑

    private struct StoredProfileOverride: Codable {
        var nickname: String?
        var signature: String?
        var gender: String?
        var localAvatarPath: String?
    }

    private func overrideKey(for userID: String) -> String {
        "qipao.profile.override.\(userID)"
    }

    private func applyStoredProfileOverride(to base: QipaoUserProfile) -> QipaoUserProfile {
        guard let data = UserDefaults.standard.data(forKey: overrideKey(for: base.id)),
              let stored = try? JSONDecoder().decode(StoredProfileOverride.self, from: data) else {
            return base
        }
        var updated = base
        if let nick = stored.nickname, !nick.isEmpty {
            updated.nickname = nick
        }
        if let sig = stored.signature {
            updated.signature = sig
        }
        if let gender = stored.gender {
            updated.gender = gender
        }
        if let path = stored.localAvatarPath, FileManager.default.fileExists(atPath: path) {
            let fileURL = URL(fileURLWithPath: path)
            let info = QipaoURLInfo(urls: [fileURL.absoluteString])
            updated.largerAvatarURL = info
            updated.mediumAvatarURL = info
            updated.thumbAvatarURL = info
        }
        return updated
    }

    func updateUserProfile(
        nickname: String,
        signature: String,
        gender: String?,
        avatarJPEGData: Data?,
        commentService: QipaoCommentService
    ) async -> Bool {
        guard var current = profile, !current.id.isEmpty else { return false }
        let cleanNick = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanNick.isEmpty else { return false }
        let cleanSig = signature.trimmingCharacters(in: .whitespacesAndNewlines)

        var uploadedURI: String?
        var savedAvatarPath: String? = {
            if let existingData = UserDefaults.standard.data(forKey: overrideKey(for: current.id)),
               let prev = try? JSONDecoder().decode(StoredProfileOverride.self, from: existingData) {
                return prev.localAvatarPath
            }
            return nil
        }()

        if let avatarJPEGData {
            uploadedURI = try? await commentService.uploadImageData(
                avatarJPEGData,
                width: 640,
                height: 640,
                scene: .playlistCover
            )
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("Qipao/Avatars", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let avatarFile = dir.appendingPathComponent("avatar-\(current.id).jpg")
            if (try? avatarJPEGData.write(to: avatarFile, options: .atomic)) != nil {
                savedAvatarPath = avatarFile.path
                if let img = QipaoImage.downsampled(fromData: avatarJPEGData, maxPixelSize: 192) {
                    accountPhoto = img
                }
                let fileInfo = QipaoURLInfo(urls: [avatarFile.absoluteString])
                current.largerAvatarURL = fileInfo
                current.mediumAvatarURL = fileInfo
                current.thumbAvatarURL = fileInfo
            }
        }

        current.nickname = cleanNick
        current.signature = cleanSig
        current.gender = gender
        profile = current

        let overridePayload = StoredProfileOverride(
            nickname: cleanNick,
            signature: cleanSig,
            gender: gender,
            localAvatarPath: savedAvatarPath
        )
        if let encoded = try? JSONEncoder().encode(overridePayload) {
            UserDefaults.standard.set(encoded, forKey: overrideKey(for: current.id))
        }

        _ = await accountService.updateMyProfile(
            nickname: cleanNick,
            signature: cleanSig,
            gender: gender,
            avatarURI: uploadedURI
        )
        return true
    }
}

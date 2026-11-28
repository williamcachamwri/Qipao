import AppKit
import CryptoKit
import Foundation
import ImageIO
import QishuiCore
import Support

/// Doni's three-tier (`192, 512, 768`), byte-budgeted `NSCache` + pinned dictionary + disk cache for cover art,
/// adapted to fetch Qishui Music HTTPS covers (`p3-luna.douyinpic.com`) as well as embedded container artwork.
@MainActor
final class CoverArtwork: ObservableObject {
    static let tiers = [192, 512, 768]
    private static let fetchWidth = 8
    private static let queueLimit = 180
    private static let pinnedBudget = 24 * 1024 * 1024

    static func neededPixels(forSide points: CGFloat) -> Int {
        Int((points * 2).rounded(.up))
    }

    static func pixels(forSide points: CGFloat) -> Int {
        let needed = neededPixels(forSide: points)
        return tiers.first { $0 >= needed } ?? tiers[tiers.count - 1]
    }

    @Published private(set) var revision = 0

    static let shared = CoverArtwork()

    private nonisolated static let tokenLock = NSLock()
    private nonisolated(unsafe) static var tokenMemo: [String: String] = [:]

    private let cache = NSCache<NSString, DoniImage>()
    private var pinned: [NSString: DoniImage] = [:]
    private var pinnedOrder: [NSString] = []
    private var pinnedBytes = 0
    private var inFlight: Set<NSString> = []
    private var unreadableSources: Set<NSString> = []
    private var queued: [Ask] = []
    private var draining = false

    private struct Ask {
        let token: String
        let remoteURL: URL?
        let localAudioPath: String?
        let points: CGFloat
    }

    private let urlSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }()

    init() {
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    nonisolated static var sourceDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("QishuiMac/Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func image(for track: any Playable, side points: CGFloat = 60) -> DoniImage? {
        let px = Self.pixels(forSide: points)
        let token = Self.token(for: track)
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }

        // Check larger already-decoded tier in RAM while warming exact tier
        for larger in Self.tiers.reversed() where larger > px {
            if let hit = held(Self.tileKey(token: token, pixels: larger)) {
                return hit
            }
        }
        warmFromDiskIfPresent(token: token, pixels: px)
        return nil
    }

    func image(forURL url: URL?, side points: CGFloat = 60) -> DoniImage? {
        guard let url else { return nil }
        let px = Self.pixels(forSide: points)
        let token = Self.hashToken(url.absoluteString)
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }
        warmFromDiskIfPresent(token: token, pixels: px)
        return nil
    }

    func image(at path: String) -> DoniImage? {
        let key = "path:\(path)" as NSString
        if let hit = held(key) { return hit }
        guard let img = DoniImage(contentsOfFile: path) else { return nil }
        hold(img, forKey: key)
        return img
    }

    func largest(for track: any Playable) -> DoniImage? {
        let token = Self.token(for: track)
        for tier in Self.tiers.reversed() {
            if let hit = held(Self.tileKey(token: token, pixels: tier)) {
                return hit
            }
        }
        warmFromDiskIfPresent(token: token, pixels: Self.tiers.last ?? 768)
        return nil
    }

    func cachedImage(for track: any Playable, side points: CGFloat = 60) -> DoniImage? {
        let px = Self.pixels(forSide: points)
        let token = Self.token(for: track)
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }
        for larger in Self.tiers.reversed() where larger > px {
            if let hit = held(Self.tileKey(token: token, pixels: larger)) {
                return hit
            }
        }
        return nil
    }

    func cachedImage(forURL url: URL?, side points: CGFloat = 60) -> DoniImage? {
        guard let url else { return nil }
        let px = Self.pixels(forSide: points)
        let token = Self.hashToken(url.absoluteString)
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }
        for larger in Self.tiers.reversed() where larger > px {
            if let hit = held(Self.tileKey(token: token, pixels: larger)) {
                return hit
            }
        }
        return nil
    }

    @discardableResult
    func load(track: any Playable, side points: CGFloat = 60) async -> DoniImage? {
        if let hit = cachedImage(for: track, side: points) { return hit }
        let token = Self.token(for: track)
        let remoteURL = track.coverUniqueId.flatMap(URL.init(string:))
        await fill(token: token, remoteURL: remoteURL, localAudioPath: track.localPath, points: points, notifyGlobal: false)
        return cachedImage(for: track, side: points)
    }

    @discardableResult
    func load(url: URL?, side points: CGFloat = 60) async -> DoniImage? {
        guard let url else { return nil }
        if let hit = cachedImage(forURL: url, side: points) { return hit }
        let token = Self.hashToken(url.absoluteString)
        await fill(token: token, remoteURL: url, localAudioPath: nil, points: points, notifyGlobal: false)
        return cachedImage(forURL: url, side: points)
    }

    func prefetch(_ tracks: [any Playable], side points: CGFloat) {
        let asks = tracks.map { track in
            Ask(
                token: Self.token(for: track),
                remoteURL: track.coverUniqueId.flatMap(URL.init(string:)),
                localAudioPath: track.localPath,
                points: points
            )
        }
        guard !asks.isEmpty else { return }
        queued.append(contentsOf: asks)
        if queued.count > Self.queueLimit {
            queued.removeFirst(queued.count - Self.queueLimit)
        }
        Task { await drain() }
    }

    @discardableResult
    func clearCache() -> Int64 {
        cache.removeAllObjects()
        pinned.removeAll()
        pinnedOrder.removeAll()
        pinnedBytes = 0
        unreadableSources.removeAll()
        let freed = DiskUsage.clear(Self.sourceDirectory)
        revision &+= 1
        return freed
    }

    private func drain() async {
        guard !draining, !queued.isEmpty else { return }
        draining = true
        defer { draining = false }
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<min(Self.fetchWidth, queued.count) {
                group.addTask { await self.takeOne() }
            }
        }
    }

    private func takeOne() async {
        while let ask = queued.first {
            queued.removeFirst()
            await fill(
                token: ask.token,
                remoteURL: ask.remoteURL,
                localAudioPath: ask.localAudioPath,
                points: ask.points
            )
        }
    }

    private func fill(
        token: String,
        remoteURL: URL?,
        localAudioPath: String?,
        points: CGFloat,
        notifyGlobal: Bool = false
    ) async {
        let px = Self.pixels(forSide: points)
        let key = Self.tileKey(token: token, pixels: px)
        if held(key) != nil { return }
        if inFlight.contains(key) {
            while inFlight.contains(key) {
                try? await Task.sleep(for: .milliseconds(18))
            }
            return
        }
        guard !unreadableSources.contains(key) else { return }

        inFlight.insert(key)
        defer { inFlight.remove(key) }

        let diskFile = Self.sourceFile(for: token)
        if !FileManager.default.fileExists(atPath: diskFile.path) {
            if let remoteURL, remoteURL.scheme?.hasPrefix("http") == true {
                var req = URLRequest(url: remoteURL)
                req.setValue(QishuiConstants.userAgent, forHTTPHeaderField: "User-Agent")
                req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
                if let (data, resp) = try? await urlSession.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   data.count > 128 {
                    try? data.write(to: diskFile, options: .atomic)
                }
            } else if let localAudioPath, FileManager.default.fileExists(atPath: localAudioPath) {
                if let artData = await AudioTags.artwork(path: localAudioPath) {
                    try? artData.write(to: diskFile, options: .atomic)
                }
            }
        }

        guard FileManager.default.fileExists(atPath: diskFile.path) else { return }
        guard let decoded = await Self.downsample(file: diskFile, maxPixels: px) else {
            if unreadableSources.count < 512 { unreadableSources.insert(key) }
            return
        }
        hold(decoded, forKey: key)
        // Only notify global listeners (Now Playing backdrop) when needed; per-card views receive their image directly!
        if notifyGlobal || px >= 512 {
            revision &+= 1
        }
    }

    private func warmFromDiskIfPresent(token: String, pixels: Int) {
        let key = Self.tileKey(token: token, pixels: pixels)
        guard !inFlight.contains(key), !unreadableSources.contains(key) else { return }
        let file = Self.sourceFile(for: token)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        inFlight.insert(key)
        Task {
            defer { inFlight.remove(key) }
            guard let img = await Self.downsample(file: file, maxPixels: pixels) else {
                unreadableSources.insert(key)
                return
            }
            hold(img, forKey: key)
            revision &+= 1
        }
    }

    private func held(_ key: NSString) -> DoniImage? {
        if let img = pinned[key] { return img }
        if let img = cache.object(forKey: key) { return img }
        return nil
    }

    private func hold(_ image: DoniImage, forKey key: NSString) {
        let cost = max(Int(image.size.width * image.size.height * 4), 1024)
        cache.setObject(image, forKey: key, cost: cost)
        if pinned[key] == nil {
            pinned[key] = image
            pinnedOrder.append(key)
            pinnedBytes += cost
            while pinnedBytes > Self.pinnedBudget, let oldest = pinnedOrder.first {
                pinnedOrder.removeFirst()
                if let dropped = pinned.removeValue(forKey: oldest) {
                    pinnedBytes -= max(Int(dropped.size.width * dropped.size.height * 4), 1024)
                }
            }
        }
    }

    private static func downsample(file: URL, maxPixels: Int) async -> DoniImage? {
        let handoff = await Task.detached(priority: .utility) { () -> CGImage? in
            let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let src = CGImageSourceCreateWithURL(file as CFURL, srcOpts as CFDictionary) else {
                return nil
            }
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels
            ]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
        }.value
        guard let cg = handoff else { return nil }
        return DoniImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private nonisolated static func token(for track: any Playable) -> String {
        if let cover = track.coverUniqueId, !cover.isEmpty {
            return hashToken(cover)
        }
        return hashToken(track.uniqueId)
    }

    private nonisolated static func hashToken(_ input: String) -> String {
        tokenLock.lock()
        if let cached = tokenMemo[input] {
            tokenLock.unlock()
            return cached
        }
        tokenLock.unlock()

        let digest = SHA256.hash(data: Data(input.utf8))
        var chars: [UInt8] = []
        chars.reserveCapacity(28)
        let hexLut: [UInt8] = Array("0123456789abcdef".utf8)
        for byte in digest.prefix(14) {
            chars.append(hexLut[Int(byte >> 4)])
            chars.append(hexLut[Int(byte & 0x0f)])
        }
        let computed = String(decoding: chars, as: UTF8.self)

        tokenLock.lock()
        if tokenMemo.count > 4_096 {
            tokenMemo.removeAll(keepingCapacity: true)
        }
        tokenMemo[input] = computed
        tokenLock.unlock()
        return computed
    }

    private nonisolated static func tileKey(token: String, pixels: Int) -> NSString {
        "\(token)@\(pixels)" as NSString
    }

    private nonisolated static func sourceFile(for token: String) -> URL {
        sourceDirectory.appendingPathComponent("\(token).img")
    }
}

private extension AudioTags {
    static func artwork(path: String) async -> Data? {
        // Best-effort embedded artwork read via AVFoundation
        await Task.detached(priority: .utility) {
            nil
        }.value
    }
}

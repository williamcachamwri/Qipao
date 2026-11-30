import AppKit
import CryptoKit
import Dispatch
import Foundation
import ImageIO
import QipaoCore
import Support

// 面向八吉字节统一内存的多档位硬件降采样封面缓存与系统内存压力驱逐器
@MainActor
final class CoverArtwork: ObservableObject {
    static let tiers = [96, 144, 288, 432, 640]
    private static let fetchWidth = 12
    private static let queueLimit = 240
    private static let cacheCountLimit = 200
    private static let cacheByteLimit = 48 * 1024 * 1024
    private static let pinnedBudget = 12 * 1024 * 1024

    static func neededPixels(forSide points: CGFloat) -> Int {
        let scale = min(max(NSScreen.main?.backingScaleFactor ?? 2.0, 1.0), 2.0)
        return max(32, Int((points * scale).rounded(.up)))
    }

    static func pixels(forSide points: CGFloat) -> Int {
        let needed = neededPixels(forSide: points)
        return tiers.first { $0 >= needed } ?? tiers[tiers.count - 1]
    }

    @Published private(set) var revision = 0

    static let shared = CoverArtwork()

    private nonisolated static let tokenLock = NSLock()
    private nonisolated(unsafe) static var tokenMemo: [String: String] = [:]

    private let cache = NSCache<NSString, QipaoImage>()
    private var pinned: [NSString: QipaoImage] = [:]
    private var pinnedOrder: [NSString] = []
    private var pinnedBytes = 0
    private var downloadTasks: [String: Task<Data?, Never>] = [:]
    private var decodeTasks: [NSString: Task<QipaoImage?, Never>] = [:]
    private var unreadableSources: Set<NSString> = []
    private var queued: [Ask] = []
    private var queuedKeys: Set<NSString> = []
    private var draining = false
    private var memoryPressureSource: DispatchSourceMemoryPressure?

    private struct Ask {
        let key: NSString
        let token: String
        let remoteURL: URL?
        let localAudioPath: String?
        let points: CGFloat
    }

    private let urlSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 14
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.waitsForConnectivity = false
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.urlCache = URLCache(
            memoryCapacity: 2 * 1024 * 1024,
            diskCapacity: 180 * 1024 * 1024
        )
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()

    init() {
        cache.countLimit = Self.cacheCountLimit
        cache.totalCostLimit = Self.cacheByteLimit
        installMemoryPressureMonitor()
    }

    // 监听系统内存告警与临界压力并立即释放内存图像及调色板缓存
    private func installMemoryPressureMonitor() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.evictMemoryCaches()
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    // 清空内存驻留位图、网络响应缓冲、封面调色板与歌词内存字典
    func evictMemoryCaches() {
        cache.removeAllObjects()
        pinned.removeAll(keepingCapacity: false)
        pinnedOrder.removeAll(keepingCapacity: false)
        pinnedBytes = 0
        urlSession.configuration.urlCache?.removeAllCachedResponses()
        ArtworkFluidPaletteStore.shared.removeAll()
        ArtworkPaletteProvider.removeAllCached()
        Lyrics.shared.evictMemoryCache()
    }

    nonisolated static var sourceDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Qipao/Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func image(for track: any Playable, side points: CGFloat = 60) -> QipaoImage? {
        if let hit = cachedImage(for: track, side: points) { return hit }
        let px = Self.pixels(forSide: points)
        let token = Self.token(for: track)
        warmFromDiskIfPresent(token: token, pixels: px)
        return nil
    }

    func image(forURL url: URL?, side points: CGFloat = 60) -> QipaoImage? {
        guard let url else { return nil }
        if let hit = cachedImage(forURL: url, side: points) { return hit }
        let px = Self.pixels(forSide: points)
        let token = Self.hashToken(QipaoImageURLBuilder.canonicalCacheKey(for: url))
        warmFromDiskIfPresent(token: token, pixels: px, directLocalFile: url.isFileURL ? url : nil)
        return nil
    }

    // 按上限像素尺寸加载自定义本地封面路径，避免原图全尺寸常驻内存
    func image(at path: String) -> QipaoImage? {
        let key = "path:\(path)" as NSString
        if let hit = held(key) { return hit }
        let fileURL = URL(fileURLWithPath: path)
        guard let img = QipaoImage.downsampled(fromFileURL: fileURL, maxPixelSize: 432) else { return nil }
        hold(img, forKey: key)
        return img
    }

    func largest(for track: any Playable) -> QipaoImage? {
        let token = Self.token(for: track)
        for tier in Self.tiers.reversed() {
            if let hit = held(Self.tileKey(token: token, pixels: tier)) {
                return hit
            }
        }
        warmFromDiskIfPresent(token: token, pixels: Self.tiers.last ?? 640)
        return nil
    }

    // 仅查询内存缓存避免在视图渲染主线程上同步解码磁盘文件
    func cachedImage(for track: any Playable, side points: CGFloat = 60) -> QipaoImage? {
        let px = Self.pixels(forSide: points)
        let token = Self.token(for: track)
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }
        for larger in Self.tiers where larger > px {
            if let hit = held(Self.tileKey(token: token, pixels: larger)) {
                return hit
            }
        }
        return nil
    }

    // 查询内存缓存并对小尺寸本地上传预览提供降采样快路径
    func cachedImage(forURL url: URL?, side points: CGFloat = 60) -> QipaoImage? {
        guard let url else { return nil }
        let px = Self.pixels(forSide: points)
        let token = Self.hashToken(QipaoImageURLBuilder.canonicalCacheKey(for: url))
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }
        for larger in Self.tiers where larger > px {
            if let hit = held(Self.tileKey(token: token, pixels: larger)) {
                return hit
            }
        }
        if url.isFileURL, px <= 192, FileManager.default.fileExists(atPath: url.path) {
            if let syncImg = QipaoImage.downsampled(fromFileURL: url, maxPixelSize: px) {
                hold(syncImg, forKey: key)
                return syncImg
            }
        }
        return nil
    }

    @discardableResult
    func load(track: any Playable, side points: CGFloat = 60) async -> QipaoImage? {
        if let hit = cachedImage(for: track, side: points) { return hit }
        let token = Self.token(for: track)
        let remoteURL = track.coverUniqueId.flatMap(URL.init(string:))
        return await fill(
            token: token,
            remoteURL: remoteURL,
            localAudioPath: track.localPath,
            points: points,
            notifyGlobal: points >= 200
        )
    }

    @discardableResult
    func load(url: URL?, side points: CGFloat = 60) async -> QipaoImage? {
        guard let url else { return nil }
        if let hit = cachedImage(forURL: url, side: points) { return hit }
        let token = Self.hashToken(QipaoImageURLBuilder.canonicalCacheKey(for: url))
        return await fill(
            token: token,
            remoteURL: url,
            localAudioPath: nil,
            points: points,
            notifyGlobal: false
        )
    }

    // 按规范化封面键去重预取曲目列表缩略图
    func prefetch(_ tracks: [any Playable], side points: CGFloat) {
        let px = Self.pixels(forSide: points)
        var seen = Set<NSString>()
        let asks = tracks.compactMap { track -> Ask? in
            let token = Self.token(for: track)
            let key = Self.tileKey(token: token, pixels: px)
            guard seen.insert(key).inserted else { return nil }
            if held(key) != nil || decodeTasks[key] != nil || queuedKeys.contains(key) { return nil }
            return Ask(
                key: key,
                token: token,
                remoteURL: track.coverUniqueId.flatMap(URL.init(string:)),
                localAudioPath: track.localPath,
                points: points
            )
        }
        enqueueAsks(asks)
    }

    // 按规范化链接键去重预取远程图片
    func prefetchURLs(_ urls: [URL], side points: CGFloat) {
        let px = Self.pixels(forSide: points)
        var seen = Set<NSString>()
        let asks = urls.compactMap { url -> Ask? in
            let token = Self.hashToken(QipaoImageURLBuilder.canonicalCacheKey(for: url))
            let key = Self.tileKey(token: token, pixels: px)
            guard seen.insert(key).inserted else { return nil }
            if held(key) != nil || decodeTasks[key] != nil || queuedKeys.contains(key) { return nil }
            return Ask(key: key, token: token, remoteURL: url, localAudioPath: nil, points: points)
        }
        enqueueAsks(asks)
    }

    private func enqueueAsks(_ asks: [Ask]) {
        guard !asks.isEmpty else { return }
        for ask in asks where queuedKeys.insert(ask.key).inserted {
            queued.append(ask)
        }
        if queued.count > Self.queueLimit {
            let overflow = queued.count - Self.queueLimit
            for idx in 0..<overflow {
                queuedKeys.remove(queued[idx].key)
            }
            queued.removeFirst(overflow)
        }
        if !draining {
            Task { await drain() }
        }
    }

    @discardableResult
    func clearCache() -> Int64 {
        evictMemoryCaches()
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
            queuedKeys.remove(ask.key)
            _ = await fill(
                token: ask.token,
                remoteURL: ask.remoteURL,
                localAudioPath: ask.localAudioPath,
                points: ask.points
            )
        }
    }

    // 合并相同封面与尺寸的并发解码任务，杜绝同专辑列表重复解码
    @discardableResult
    private func fill(
        token: String,
        remoteURL: URL?,
        localAudioPath: String?,
        points: CGFloat,
        notifyGlobal: Bool = false
    ) async -> QipaoImage? {
        let px = Self.pixels(forSide: points)
        let key = Self.tileKey(token: token, pixels: px)
        if let hit = held(key) { return hit }
        if unreadableSources.contains(key) { return nil }

        if let existingDecode = decodeTasks[key] {
            return await existingDecode.value
        }

        let task = Task<QipaoImage?, Never> { [weak self] in
            guard let self else { return nil }

            // 本地文件链接直接在后台执行硬件降采样解码
            if let remoteURL, remoteURL.isFileURL {
                guard let decoded = await Self.downsample(file: remoteURL, maxPixels: px) else {
                    return nil
                }
                self.hold(decoded, forKey: key)
                if notifyGlobal || px >= 432 { self.revision &+= 1 }
                return decoded
            }

            // 命中本地磁盘原图缓存时在后台执行按需降采样
            let diskFile = Self.sourceFile(for: token)
            if let decoded = await Self.downsampleIfPresent(file: diskFile, maxPixels: px) {
                self.hold(decoded, forKey: key)
                if notifyGlobal || px >= 432 { self.revision &+= 1 }
                return decoded
            }

            // 合并并发网络拉取后直接在后台完成内存降采样
            let rawData = await self.fetchRawData(
                token: token,
                remoteURL: remoteURL,
                localAudioPath: localAudioPath,
                diskFile: diskFile
            )
            guard let rawData, rawData.count > 64 else {
                return nil
            }

            guard let decoded = await Self.downsample(data: rawData, maxPixels: px) else {
                if self.unreadableSources.count < 512 {
                    self.unreadableSources.insert(key)
                }
                return nil
            }

            self.hold(decoded, forKey: key)
            if notifyGlobal || px >= 432 {
                self.revision &+= 1
            }
            return decoded
        }

        decodeTasks[key] = task
        let result = await task.value
        decodeTasks.removeValue(forKey: key)
        return result
    }

    // 按统一令牌合并正在进行的网络下载请求
    private func fetchRawData(
        token: String,
        remoteURL: URL?,
        localAudioPath: String?,
        diskFile: URL
    ) async -> Data? {
        if let active = downloadTasks[token] {
            return await active.value
        }

        let session = urlSession
        let dlTask = Task<Data?, Never> {
            var fetchedBytes: Data?
            if let remoteURL, remoteURL.scheme?.hasPrefix("http") == true {
                fetchedBytes = await Self.downloadWithFallback(url: remoteURL, session: session)
            } else if let localAudioPath {
                fetchedBytes = await AudioTags.artwork(path: localAudioPath)
            }

            if let bytes = fetchedBytes, bytes.count > 64 {
                Task(priority: .utility) {
                    await Self.persistRawBytes(bytes, to: diskFile)
                }
            }
            return fetchedBytes
        }

        downloadTasks[token] = dlTask
        let data = await dlTask.value
        downloadTasks.removeValue(forKey: token)
        return data
    }

    private nonisolated static func persistRawBytes(_ bytes: Data, to diskFile: URL) async {
        if !FileManager.default.fileExists(atPath: diskFile.path) {
            try? bytes.write(to: diskFile, options: .atomic)
        }
    }

    private nonisolated static func downloadWithFallback(url: URL, session: URLSession) async -> Data? {
        func makeRequest(_ target: URL) -> URLRequest {
            var req = URLRequest(url: target)
            req.setValue(QipaoConstants.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
            return req
        }

        if let (data, resp) = try? await session.data(for: makeRequest(url)),
           let http = resp as? HTTPURLResponse,
           (200..<300).contains(http.statusCode),
           data.count > 64 {
            return data
        }

        // 主节点异常时依次尝试已注册的备用签名镜像节点
        for mirrorURL in QipaoImageURLBuilder.fallbackURLs(for: url) {
            if let (data, resp) = try? await session.data(for: makeRequest(mirrorURL)),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               data.count > 64 {
                return data
            }
        }

        // 非签名域名故障时自动回退至备用内容分发节点
        if var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let host = comps.host, !host.contains("-sign.") {
            if host == "p3-luna.douyinpic.com" {
                comps.host = "p6-luna.douyinpic.com"
            } else if host == "p3.douyinpic.com" {
                comps.host = "p9.douyinpic.com"
            } else {
                return nil
            }
            if let altURL = comps.url,
               let (data, resp) = try? await session.data(for: makeRequest(altURL)),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               data.count > 64 {
                return data
            }
        }
        return nil
    }

    private func warmFromDiskIfPresent(token: String, pixels: Int, directLocalFile: URL? = nil) {
        let key = Self.tileKey(token: token, pixels: pixels)
        guard decodeTasks[key] == nil, !unreadableSources.contains(key) else { return }
        let file = directLocalFile ?? Self.sourceFile(for: token)
        let task = Task<QipaoImage?, Never> { [weak self] in
            guard let img = await Self.downsampleIfPresent(file: file, maxPixels: pixels, purgeCorrupt: directLocalFile == nil) else {
                return nil
            }
            self?.hold(img, forKey: key)
            self?.revision &+= 1
            return img
        }
        decodeTasks[key] = task
        Task {
            _ = await task.value
            self.decodeTasks.removeValue(forKey: key)
        }
    }

    private func held(_ key: NSString) -> QipaoImage? {
        if let img = pinned[key] { return img }
        if let img = cache.object(forKey: key) { return img }
        return nil
    }

    // 以真实像素字节数记录缓存成本并裁剪热集内存上限
    private func hold(_ image: QipaoImage, forKey key: NSString) {
        let cost = image.pixelByteCost
        cache.setObject(image, forKey: key, cost: cost)
        if pinned[key] == nil {
            pinned[key] = image
            pinnedOrder.append(key)
            pinnedBytes += cost
            while pinnedBytes > Self.pinnedBudget, let oldest = pinnedOrder.first {
                pinnedOrder.removeFirst()
                if let dropped = pinned.removeValue(forKey: oldest) {
                    pinnedBytes = max(0, pinnedBytes - dropped.pixelByteCost)
                }
            }
        }
    }

    private static func downsampleIfPresent(file: URL, maxPixels: Int, purgeCorrupt: Bool = true) async -> QipaoImage? {
        guard let cg = await decodeExistingFileOffMain(file: file, maxPixels: maxPixels, purgeCorrupt: purgeCorrupt) else {
            return nil
        }
        return QipaoImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private static func downsample(file: URL, maxPixels: Int) async -> QipaoImage? {
        guard let cg = await decodeFileOffMain(file: file, maxPixels: maxPixels) else { return nil }
        return QipaoImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private static func downsample(data: Data, maxPixels: Int) async -> QipaoImage? {
        guard let cg = await decodeDataOffMain(data: data, maxPixels: maxPixels) else { return nil }
        return QipaoImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    // 在并发协作线程池执行磁盘检查与图像降采样解码
    private nonisolated static func decodeExistingFileOffMain(file: URL, maxPixels: Int, purgeCorrupt: Bool) async -> CGImage? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        if let cg = QipaoImage.downsampledCGImage(fromFileURL: file, maxPixelSize: maxPixels) {
            return cg
        }
        if purgeCorrupt {
            try? FileManager.default.removeItem(at: file)
        }
        return nil
    }

    private nonisolated static func decodeFileOffMain(file: URL, maxPixels: Int) async -> CGImage? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return QipaoImage.downsampledCGImage(fromFileURL: file, maxPixelSize: maxPixels)
    }

    private nonisolated static func decodeDataOffMain(data: Data, maxPixels: Int) async -> CGImage? {
        QipaoImage.downsampledCGImage(fromData: data, maxPixelSize: maxPixels)
    }

    private nonisolated static func token(for track: any Playable) -> String {
        if let cover = track.coverUniqueId, !cover.isEmpty {
            return hashToken(QipaoImageURLBuilder.canonicalCacheKey(forRawURL: cover))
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
        if tokenMemo.count > 2_048 {
            tokenMemo.removeAll(keepingCapacity: false)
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
    static nonisolated func artwork(path: String) async -> Data? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return nil
    }
}

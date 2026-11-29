import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Official Qipao (`汽水音乐`) + Douyin (`抖音`) native sticker/emoji definition from `emoji-manifest.json`.
public struct QipaoEmojiItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let name: String
    public let resourceName: String
    public let ext: String
    public let aspectRatio: Double
    public let showInKeyboard: Bool

    public var id: String { "\(name):\(resourceName)" }

    /// Bracketed token inserted into comment text, e.g. `"[比心]"` or `"[尴尬流汗]"`.
    public var token: String { "[\(name)]" }

    public init(
        name: String,
        resourceName: String,
        ext: String = "png",
        aspectRatio: Double = 1.0,
        showInKeyboard: Bool = true
    ) {
        self.name = name
        self.resourceName = resourceName
        self.ext = ext
        self.aspectRatio = aspectRatio
        self.showInKeyboard = showInKeyboard
    }

    enum CodingKeys: String, CodingKey {
        case name
        case resourceName = "resource_name"
        case ext = "extension"
        case aspectRatio = "aspect_ratio"
        case showInKeyboard = "show_in_keyboard"
    }
}

private struct QipaoEmojiManifestFile: Codable {
    let version: Int?
    let availableEmojis: [QipaoEmojiItem]

    enum CodingKeys: String, CodingKey {
        case version
        case availableEmojis = "available_emojis"
    }
}

private struct DouyinWebEmojiListResponse: Decodable {
    struct RawEmoji: Decodable {
        struct EmojiURL: Decodable {
            var urlList: [String]?

            enum CodingKeys: String, CodingKey {
                case urlList = "url_list"
            }
        }
        var displayName: String?
        var hide: Int?
        var emojiURL: EmojiURL?

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case hide
            case emojiURL = "emoji_url"
        }
    }

    var emojiList: [RawEmoji]?

    enum CodingKeys: String, CodingKey {
        case emojiList = "emoji_list"
    }
}

/// Tokenized inline segment produced by Qipao's `renderComment` parser (`main.ts:28450-28483`).
public enum QipaoCommentSegment: Equatable, Sendable {
    case text(String)
    case mention(text: String, userID: String?, artistID: String?)
    case emoji(name: String, resourceName: String, aspectRatio: Double)
}

/// Thread-safe catalog and image loader for 100% of Qipao + Douyin native emojis (`277` bundled PNGs
/// including `[尴尬流汗]`, `[无语流汗]`, `[星星眼]`, `[发呆]`, `[哭哭]`, `[贴贴]`, `[666]`, etc., plus live runtime
/// auto-sync from Douyin's master emoji registry so zero `[表情]` tags ever go unmapped).
public final class QipaoEmojiCatalog: @unchecked Sendable {
    public static let shared = QipaoEmojiCatalog()

    private let cacheLock = NSLock()
    private var storedAllEmojis: [QipaoEmojiItem]
    private var storedKeyboardEmojis: [QipaoEmojiItem]
    private var storedAllUniqueEmojis: [QipaoEmojiItem]
    private var byName: [String: QipaoEmojiItem]
    private var rawImageCache: [String: NSImage] = [:]
    private var sizedImageCache: [String: NSImage] = [:]
    private var hasStartedDynamicSync = false

    private let emojiDirectory: URL?
    private let dynamicEmojiDirectory: URL

    public var allEmojis: [QipaoEmojiItem] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return storedAllEmojis
    }

    public var keyboardEmojis: [QipaoEmojiItem] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return storedKeyboardEmojis
    }

    /// Complete deduplicated list of every mapped emoji (both keyboard emojis and hidden/festival emojis).
    public var allUniqueEmojis: [QipaoEmojiItem] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return storedAllUniqueEmojis
    }

    public init() {
        let directory = Self.resolveEmojiDirectory()
        self.emojiDirectory = directory

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dynDir = appSupport.appendingPathComponent("Qipao/DynamicEmojis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dynDir, withIntermediateDirectories: true)
        self.dynamicEmojiDirectory = dynDir

        var loadedItems: [QipaoEmojiItem] = []
        if let manifestURL = directory?.appendingPathComponent("emoji-manifest.json"),
           let data = try? Data(contentsOf: manifestURL),
           let decoded = try? JSONDecoder().decode(QipaoEmojiManifestFile.self, from: data) {
            loadedItems.append(contentsOf: decoded.availableEmojis)
        }

        let dynamicManifestURL = dynDir.appendingPathComponent("dynamic-manifest.json")
        if let dynData = try? Data(contentsOf: dynamicManifestURL),
           let dynDecoded = try? JSONDecoder().decode([QipaoEmojiItem].self, from: dynData) {
            let existingNames = Set(loadedItems.map(\.name))
            for item in dynDecoded where !existingNames.contains(item.name) {
                loadedItems.append(item)
            }
        }

        let built = Self.buildIndexes(from: loadedItems)
        self.storedAllEmojis = loadedItems
        self.byName = built.byName
        self.storedKeyboardEmojis = built.keyboard
        self.storedAllUniqueEmojis = built.allUnique

        refreshDynamicDouyinEmojisIfNeeded()
    }

    /// Canonical Douyin live-room, e-commerce, and legacy comment `[...]` aliases mapped to bundled Douyin/Qipao stickers.
    private static let canonicalAliases: [String: String] = [
        "助威": "打call",
        "应援": "打call",
        "种草": "星星眼",
        "好想要": "星星眼",
        "期待": "星星眼",
        "求链接": "来看我",
        "上链接": "给力",
        "冲": "给力",
        "买买买": "红包",
        "yes": "耶",
        "YES": "耶",
        "Yes": "耶",
        "手花": "送花",
        "鲜花": "送花",
        "花": "玫瑰",
        "喜欢": "爱慕",
        "抱抱": "拥抱",
        "哭": "流泪",
        "大哭一场": "大哭",
        "狗头": "柴犬",
        "旺柴": "柴犬",
        "吃瓜": "吃瓜群众",
        "破涕为笑": "笑哭",
        "笑死": "笑哭",
        "捂脸哭": "泣不成声",
        "棒": "强",
        "大拇指": "赞",
        "合十": "祈祷",
        "双手合十": "祈祷",
        "爱心比心": "爱心手",
        "干饭": "干饭人",
        "开心": "好开心",
        "哇": "惊喜",
        "牛": "666",
        "牛逼": "666"
    ]

    private static func buildIndexes(from items: [QipaoEmojiItem]) -> (
        byName: [String: QipaoEmojiItem],
        keyboard: [QipaoEmojiItem],
        allUnique: [QipaoEmojiItem]
    ) {
        var map: [String: QipaoEmojiItem] = [:]
        var keyboard: [QipaoEmojiItem] = []
        var hiddenUnique: [QipaoEmojiItem] = []
        var seenKeyboard = Set<String>()
        var seenAll = Set<String>()

        for item in items {
            if map[item.name] == nil || item.showInKeyboard {
                map[item.name] = item
            }
            let lower = item.name.lowercased()
            if map[lower] == nil {
                map[lower] = item
            }
            if item.showInKeyboard, seenKeyboard.insert(item.name).inserted {
                keyboard.append(item)
                seenAll.insert(item.name)
            }
        }
        for item in items where !item.showInKeyboard {
            if seenAll.insert(item.name).inserted {
                hiddenUnique.append(item)
            }
        }
        for (alias, targetName) in canonicalAliases {
            if map[alias] == nil, let target = map[targetName] {
                let aliased = QipaoEmojiItem(
                    name: alias,
                    resourceName: target.resourceName,
                    ext: target.ext,
                    aspectRatio: target.aspectRatio,
                    showInKeyboard: false
                )
                map[alias] = aliased
                map[alias.lowercased()] = aliased
            }
        }
        return (map, keyboard, keyboard + hiddenUnique)
    }

    public func item(forName name: String) -> QipaoEmojiItem? {
        let clean = Self.stripBrackets(name)
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return byName[clean] ?? byName[clean.lowercased()]
    }

    public func search(_ query: String, includeHidden: Bool = true) -> [QipaoEmojiItem] {
        let trimmed = Self.stripBrackets(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let pool = includeHidden ? allUniqueEmojis : keyboardEmojis
        guard !trimmed.isEmpty else { return pool }
        return pool.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.resourceName.localizedCaseInsensitiveContains(trimmed)
        }
    }

    /// Loads the original native PNG for an emoji name (e.g. `"比心"` or `"[尴尬流汗]"`).
    public func image(forName rawName: String) -> NSImage? {
        guard let matched = item(forName: rawName) else { return nil }
        return image(forResourceName: matched.resourceName)
    }

    /// Decodes Frame 0 of any PNG/WebP file into an eager 32-bit premultiplied sRGB `NSImage` so Metal/SwiftUI
    /// never drops indexed-palette or multi-frame WebP textures inside `NSPopover` grids or `Text` attachments.
    private static func decodeEagerRGBAImage(from fileURL: URL) -> NSImage? {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let src = CGImageSourceCreateWithURL(fileURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let rawCG = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
            return nil
        }
        let w = max(rawCG.width, 1)
        let h = max(rawCG.height, 1)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            let fallback = NSImage(cgImage: rawCG, size: NSSize(width: w, height: h))
            fallback.isTemplate = false
            return fallback
        }
        ctx.interpolationQuality = .high
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let decodedCG = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: decodedCG)
        rep.size = NSSize(width: w, height: h)
        let img = NSImage(size: NSSize(width: w, height: h))
        img.addRepresentation(rep)
        img.isTemplate = false
        return img
    }

    private static func normalizeImageDataToRGBAPNG(_ data: Data, to destURL: URL) -> Double? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return nil
        }
        let w = max(cgImg.width, 1)
        let h = max(cgImg.height, 1)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let outCG = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(destURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, outCG, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        let r = Double(w) / Double(h)
        return (r > 0.2 && r < 5.0) ? (r * 1000).rounded() / 1000 : 1.0
    }

    public func image(forResourceName resourceName: String) -> NSImage? {
        cacheLock.lock()
        if let cached = rawImageCache[resourceName] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        var loaded: NSImage?
        if let dir = emojiDirectory {
            let bundledURL = dir.appendingPathComponent("\(resourceName).png")
            loaded = Self.decodeEagerRGBAImage(from: bundledURL)
        }
        if loaded == nil {
            let dynURL = dynamicEmojiDirectory.appendingPathComponent("\(resourceName).png")
            loaded = Self.decodeEagerRGBAImage(from: dynURL)
        }
        guard let loaded else { return nil }

        cacheLock.lock()
        rawImageCache[resourceName] = loaded
        cacheLock.unlock()
        return loaded
    }

    /// Background sync against Douyin's live web emoji catalog so any brand-new emoji released in the future
    /// is automatically cached and mapped without waiting for an app update.
    public func refreshDynamicDouyinEmojisIfNeeded() {
        cacheLock.lock()
        if hasStartedDynamicSync {
            cacheLock.unlock()
            return
        }
        hasStartedDynamicSync = true
        let knownNames = Set(byName.keys)
        cacheLock.unlock()

        let dynDir = dynamicEmojiDirectory
        Task.detached(priority: .background) { [weak self] in
            guard let endpoint = URL(string: "https://www.douyin.com/aweme/v1/web/emoji/list") else { return }
            var req = URLRequest(url: endpoint)
            req.timeoutInterval = 8
            req.setValue(
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36",
                forHTTPHeaderField: "User-Agent"
            )
            req.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")

            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let decoded = try? JSONDecoder().decode(DouyinWebEmojiListResponse.self, from: data),
                  let rawList = decoded.emojiList, !rawList.isEmpty else {
                return
            }

            var newlyDiscovered: [QipaoEmojiItem] = []
            var seenNew = knownNames

            for raw in rawList {
                guard let rawDisplay = raw.displayName else { continue }
                let cleanName = Self.stripBrackets(rawDisplay.trimmingCharacters(in: .whitespacesAndNewlines))
                guard !cleanName.isEmpty, seenNew.insert(cleanName).inserted else { continue }
                guard let urlStr = raw.emojiURL?.urlList?.first, let imgURL = URL(string: urlStr) else { continue }

                let hashHex = SHA256.hash(data: Data(cleanName.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
                let resName = "dy_dyn_\(hashHex)"
                let destFile = dynDir.appendingPathComponent("\(resName).png")

                var computedRatio: Double?
                if !FileManager.default.fileExists(atPath: destFile.path) {
                    guard let (imgData, _) = try? await URLSession.shared.data(from: imgURL),
                          !imgData.isEmpty,
                          let normalizedRatio = Self.normalizeImageDataToRGBAPNG(imgData, to: destFile) else {
                        continue
                    }
                    computedRatio = normalizedRatio
                }

                let ratio: Double = computedRatio ?? {
                    if let nsImg = Self.decodeEagerRGBAImage(from: destFile), nsImg.size.height > 0 {
                        let r = Double(nsImg.size.width / nsImg.size.height)
                        return (r > 0.2 && r < 5.0) ? (r * 1000).rounded() / 1000 : 1.0
                    }
                    return 1.0
                }()

                newlyDiscovered.append(
                    QipaoEmojiItem(
                        name: cleanName,
                        resourceName: resName,
                        ext: "png",
                        aspectRatio: ratio,
                        showInKeyboard: (raw.hide ?? 0) == 0
                    )
                )
            }

            guard !newlyDiscovered.isEmpty, let self else { return }
            self.mergeDynamicEmojis(newlyDiscovered)
        }
    }

    private func mergeDynamicEmojis(_ fresh: [QipaoEmojiItem]) {
        cacheLock.lock()
        let existingNames = Set(storedAllEmojis.map(\.name))
        let filtered = fresh.filter { !existingNames.contains($0.name) }
        guard !filtered.isEmpty else {
            cacheLock.unlock()
            return
        }
        storedAllEmojis.append(contentsOf: filtered)
        let rebuilt = Self.buildIndexes(from: storedAllEmojis)
        byName = rebuilt.byName
        storedKeyboardEmojis = rebuilt.keyboard
        storedAllUniqueEmojis = rebuilt.allUnique
        let dynToPersist = storedAllEmojis.filter { $0.resourceName.hasPrefix("dy_dyn_") }
        cacheLock.unlock()

        if let encoded = try? JSONEncoder().encode(dynToPersist) {
            let dynamicManifestURL = dynamicEmojiDirectory.appendingPathComponent("dynamic-manifest.json")
            try? encoded.write(to: dynamicManifestURL, options: .atomic)
        }
    }

    private static func resolveEmojiDirectory() -> URL? {
        if let manifest = Bundle.module.url(
            forResource: "emoji-manifest",
            withExtension: "json",
            subdirectory: "QipaoEmojis"
        ) {
            return manifest.deletingLastPathComponent()
        }
        if let resDir = Bundle.module.resourceURL?.appendingPathComponent("QipaoEmojis"),
           FileManager.default.fileExists(atPath: resDir.appendingPathComponent("emoji-manifest.json").path) {
            return resDir
        }
        return Bundle.module.url(forResource: "QipaoEmojis", withExtension: nil)
    }

    /// Returns a point-sized `NSImage` preserving full Retina bitmap representations for inline `Text("\(Image(nsImage:))")`.
    public func inlineImage(forName rawName: String, height: CGFloat) -> NSImage? {
        guard let item = item(forName: rawName) else { return nil }
        let cacheKey = "\(item.resourceName)@\(Int((height * 10).rounded()))"

        cacheLock.lock()
        if let cached = sizedImageCache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let base = image(forResourceName: item.resourceName),
              let copy = base.copy() as? NSImage else {
            return nil
        }
        let ratio = item.aspectRatio > 0 ? CGFloat(item.aspectRatio) : 1.0
        copy.size = NSSize(width: round(height * ratio), height: height)

        cacheLock.lock()
        sizedImageCache[cacheKey] = copy
        cacheLock.unlock()
        return copy
    }

    /// Tokenizes comment content into plain text, `@mention` links, and `[表情]` stickers using Qipao's exact `renderComment` rules.
    public func tokenize(
        _ content: String,
        textExtra: [QipaoCommentTextExtra]? = nil
    ) -> [QipaoCommentSegment] {
        guard !content.isEmpty else { return [] }
        cacheLock.lock()
        let lookup = byName
        cacheLock.unlock()

        let utf16 = Array(content.utf16)
        var extraByStart: [Int: QipaoCommentTextExtra] = [:]
        for extra in textExtra ?? [] {
            if let start = extra.start, start >= 0, extra.type != 65280 {
                extraByStart[start] = extra
            }
        }

        var segments: [QipaoCommentSegment] = []
        var buffer: [UInt16] = []

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            let text = String(utf16CodeUnits: buffer, count: buffer.count)
            if !text.isEmpty {
                segments.append(.text(text))
            }
            buffer.removeAll(keepingCapacity: true)
        }

        var i = 0
        while i < utf16.count {
            if let extra = extraByStart[i] {
                let end = min(max(extra.end ?? utf16.count, i), utf16.count)
                if end > i {
                    flushBuffer()
                    let slice = Array(utf16[i..<end])
                    let mentionText = String(utf16CodeUnits: slice, count: slice.count)
                    segments.append(
                        .mention(
                            text: mentionText,
                            userID: extra.userID,
                            artistID: extra.artistID
                        )
                    )
                    i = end
                    continue
                }
            }

            // 0x005B == '[', 0x005D == ']'
            if utf16[i] == 0x005B {
                var closeIdx: Int?
                let maxScan = min(i + 32, utf16.count)
                var j = i + 1
                while j < maxScan {
                    if utf16[j] == 0x005D {
                        closeIdx = j
                        break
                    }
                    if utf16[j] == 0x005B {
                        break
                    }
                    j += 1
                }
                if let closeIdx, closeIdx > i + 1 {
                    let nameUnits = Array(utf16[(i + 1)..<closeIdx])
                    let candidate = String(utf16CodeUnits: nameUnits, count: nameUnits.count)
                    if let matched = lookup[candidate] ?? lookup[candidate.lowercased()] {
                        flushBuffer()
                        segments.append(
                            .emoji(
                                name: matched.name,
                                resourceName: matched.resourceName,
                                aspectRatio: matched.aspectRatio
                            )
                        )
                        i = closeIdx + 1
                        continue
                    }
                }
            }

            buffer.append(utf16[i])
            i += 1
        }

        flushBuffer()
        return segments
    }

    private static func stripBrackets(_ raw: String) -> String {
        if raw.hasPrefix("[") && raw.hasSuffix("]") && raw.count >= 3 {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }
}

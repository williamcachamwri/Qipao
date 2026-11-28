import AppKit
import CryptoKit
import Foundation

/// Official Qishui Music (`汽水音乐`) + Douyin (`抖音`) native sticker/emoji definition from `emoji-manifest.json`.
public struct QishuiEmojiItem: Codable, Equatable, Hashable, Identifiable, Sendable {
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

private struct QishuiEmojiManifestFile: Codable {
    let version: Int?
    let availableEmojis: [QishuiEmojiItem]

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

/// Tokenized inline segment produced by Qishui's `renderComment` parser (`main.ts:28450-28483`).
public enum QishuiCommentSegment: Equatable, Sendable {
    case text(String)
    case mention(text: String, userID: String?, artistID: String?)
    case emoji(name: String, resourceName: String, aspectRatio: Double)
}

/// Thread-safe catalog and image loader for 100% of Qishui Music + Douyin native emojis (`277` bundled PNGs
/// including `[尴尬流汗]`, `[无语流汗]`, `[星星眼]`, `[发呆]`, `[哭哭]`, `[贴贴]`, `[666]`, etc., plus live runtime
/// auto-sync from Douyin's master emoji registry so zero `[表情]` tags ever go unmapped).
public final class QishuiEmojiCatalog: @unchecked Sendable {
    public static let shared = QishuiEmojiCatalog()

    private let cacheLock = NSLock()
    private var storedAllEmojis: [QishuiEmojiItem]
    private var storedKeyboardEmojis: [QishuiEmojiItem]
    private var storedAllUniqueEmojis: [QishuiEmojiItem]
    private var byName: [String: QishuiEmojiItem]
    private var rawImageCache: [String: NSImage] = [:]
    private var sizedImageCache: [String: NSImage] = [:]
    private var hasStartedDynamicSync = false

    private let emojiDirectory: URL?
    private let dynamicEmojiDirectory: URL

    public var allEmojis: [QishuiEmojiItem] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return storedAllEmojis
    }

    public var keyboardEmojis: [QishuiEmojiItem] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return storedKeyboardEmojis
    }

    /// Complete deduplicated list of every mapped emoji (both keyboard emojis and hidden/festival emojis).
    public var allUniqueEmojis: [QishuiEmojiItem] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return storedAllUniqueEmojis
    }

    public init() {
        let directory = Self.resolveEmojiDirectory()
        self.emojiDirectory = directory

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dynDir = appSupport.appendingPathComponent("QishuiMac/DynamicEmojis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dynDir, withIntermediateDirectories: true)
        self.dynamicEmojiDirectory = dynDir

        var loadedItems: [QishuiEmojiItem] = []
        if let manifestURL = directory?.appendingPathComponent("emoji-manifest.json"),
           let data = try? Data(contentsOf: manifestURL),
           let decoded = try? JSONDecoder().decode(QishuiEmojiManifestFile.self, from: data) {
            loadedItems.append(contentsOf: decoded.availableEmojis)
        }

        let dynamicManifestURL = dynDir.appendingPathComponent("dynamic-manifest.json")
        if let dynData = try? Data(contentsOf: dynamicManifestURL),
           let dynDecoded = try? JSONDecoder().decode([QishuiEmojiItem].self, from: dynData) {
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

    private static func buildIndexes(from items: [QishuiEmojiItem]) -> (
        byName: [String: QishuiEmojiItem],
        keyboard: [QishuiEmojiItem],
        allUnique: [QishuiEmojiItem]
    ) {
        var map: [String: QishuiEmojiItem] = [:]
        var keyboard: [QishuiEmojiItem] = []
        var hiddenUnique: [QishuiEmojiItem] = []
        var seenKeyboard = Set<String>()
        var seenAll = Set<String>()

        for item in items {
            if map[item.name] == nil || item.showInKeyboard {
                map[item.name] = item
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
        return (map, keyboard, keyboard + hiddenUnique)
    }

    public func item(forName name: String) -> QishuiEmojiItem? {
        let clean = Self.stripBrackets(name)
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return byName[clean]
    }

    public func search(_ query: String, includeHidden: Bool = true) -> [QishuiEmojiItem] {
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
            loaded = NSImage(contentsOf: bundledURL)
        }
        if loaded == nil {
            let dynURL = dynamicEmojiDirectory.appendingPathComponent("\(resourceName).png")
            loaded = NSImage(contentsOf: dynURL)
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

            var newlyDiscovered: [QishuiEmojiItem] = []
            var seenNew = knownNames

            for raw in rawList {
                guard let rawDisplay = raw.displayName else { continue }
                let cleanName = Self.stripBrackets(rawDisplay.trimmingCharacters(in: .whitespacesAndNewlines))
                guard !cleanName.isEmpty, seenNew.insert(cleanName).inserted else { continue }
                guard let urlStr = raw.emojiURL?.urlList?.first, let imgURL = URL(string: urlStr) else { continue }

                let hashHex = SHA256.hash(data: Data(cleanName.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
                let resName = "dy_dyn_\(hashHex)"
                let destFile = dynDir.appendingPathComponent("\(resName).png")

                if !FileManager.default.fileExists(atPath: destFile.path) {
                    guard let (imgData, _) = try? await URLSession.shared.data(from: imgURL),
                          !imgData.isEmpty,
                          NSImage(data: imgData) != nil else {
                        continue
                    }
                    try? imgData.write(to: destFile, options: .atomic)
                }

                let ratio: Double = {
                    if let nsImg = NSImage(contentsOf: destFile), nsImg.size.height > 0 {
                        let r = Double(nsImg.size.width / nsImg.size.height)
                        return (r > 0.2 && r < 5.0) ? (r * 1000).rounded() / 1000 : 1.0
                    }
                    return 1.0
                }()

                newlyDiscovered.append(
                    QishuiEmojiItem(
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

    private func mergeDynamicEmojis(_ fresh: [QishuiEmojiItem]) {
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
            subdirectory: "QishuiEmojis"
        ) {
            return manifest.deletingLastPathComponent()
        }
        if let resDir = Bundle.module.resourceURL?.appendingPathComponent("QishuiEmojis"),
           FileManager.default.fileExists(atPath: resDir.appendingPathComponent("emoji-manifest.json").path) {
            return resDir
        }
        return Bundle.module.url(forResource: "QishuiEmojis", withExtension: nil)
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

    /// Tokenizes comment content into plain text, `@mention` links, and `[表情]` stickers using Qishui's exact `renderComment` rules.
    public func tokenize(
        _ content: String,
        textExtra: [QishuiCommentTextExtra]? = nil
    ) -> [QishuiCommentSegment] {
        guard !content.isEmpty else { return [] }
        cacheLock.lock()
        let lookup = byName
        cacheLock.unlock()

        let utf16 = Array(content.utf16)
        var extraByStart: [Int: QishuiCommentTextExtra] = [:]
        for extra in textExtra ?? [] {
            if let start = extra.start, start >= 0, extra.type != 65280 {
                extraByStart[start] = extra
            }
        }

        var segments: [QishuiCommentSegment] = []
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
                    if let matched = lookup[candidate] {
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

import AppKit
import Foundation

/// Official Qishui Music (`汽水音乐`) native sticker/emoji definition from `emoji-manifest.json`.
public struct QishuiEmojiItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let name: String
    public let resourceName: String
    public let ext: String
    public let aspectRatio: Double
    public let showInKeyboard: Bool

    public var id: String { "\(name):\(resourceName)" }

    /// Bracketed token inserted into comment text, e.g. `"[比心]"`.
    public var token: String { "[\(name)]" }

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

/// Tokenized inline segment produced by Qishui's `renderComment` parser (`main.ts:28450-28483`).
public enum QishuiCommentSegment: Equatable, Sendable {
    case text(String)
    case mention(text: String, userID: String?, artistID: String?)
    case emoji(name: String, resourceName: String, aspectRatio: Double)
}

/// Thread-safe catalog and image loader for all 226 native Qishui Music emojis (`[比心]`, `[流泪]`, `[666]`, etc.).
public final class QishuiEmojiCatalog: @unchecked Sendable {
    public static let shared = QishuiEmojiCatalog()

    public let allEmojis: [QishuiEmojiItem]
    public let keyboardEmojis: [QishuiEmojiItem]
    private let byName: [String: QishuiEmojiItem]
    private let cacheLock = NSLock()
    private var rawImageCache: [String: NSImage] = [:]
    private var sizedImageCache: [String: NSImage] = [:]

    private let emojiDirectory: URL?

    public init() {
        let directory = Self.resolveEmojiDirectory()
        self.emojiDirectory = directory
        let manifestURL = directory?.appendingPathComponent("emoji-manifest.json")
        if let manifestURL,
           let data = try? Data(contentsOf: manifestURL),
           let decoded = try? JSONDecoder().decode(QishuiEmojiManifestFile.self, from: data) {
            self.allEmojis = decoded.availableEmojis
        } else {
            self.allEmojis = []
        }

        var map: [String: QishuiEmojiItem] = [:]
        var keyboard: [QishuiEmojiItem] = []
        var seenKeyboardNames = Set<String>()
        for item in self.allEmojis {
            map[item.name] = item
            if item.showInKeyboard, seenKeyboardNames.insert(item.name).inserted {
                keyboard.append(item)
            }
        }
        self.byName = map
        self.keyboardEmojis = keyboard
    }

    public func item(forName name: String) -> QishuiEmojiItem? {
        byName[name]
    }

    /// Loads the original native PNG for an emoji name (e.g. `"比心"` or `"[比心]"`).
    public func image(forName rawName: String) -> NSImage? {
        let clean = Self.stripBrackets(rawName)
        guard let item = byName[clean] else { return nil }
        return image(forResourceName: item.resourceName)
    }

    public func image(forResourceName resourceName: String) -> NSImage? {
        cacheLock.lock()
        if let cached = rawImageCache[resourceName] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let dir = emojiDirectory else {
            return nil
        }
        let fileURL = dir.appendingPathComponent("\(resourceName).png")
        guard let loaded = NSImage(contentsOf: fileURL) else { return nil }

        cacheLock.lock()
        rawImageCache[resourceName] = loaded
        cacheLock.unlock()
        return loaded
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
        let clean = Self.stripBrackets(rawName)
        guard let item = byName[clean] else { return nil }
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
        let utf16 = Array(content.utf16)
        var extraByStart: [Int: QishuiCommentTextExtra] = [:]
        for extra in textExtra ?? [] {
            if let start = extra.start, start >= 0 {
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
                let maxScan = min(i + 24, utf16.count)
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
                    if let matched = byName[candidate] {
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

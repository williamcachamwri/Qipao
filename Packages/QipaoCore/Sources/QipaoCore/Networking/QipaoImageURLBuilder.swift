import Foundation

/// Resolves Qipao `url_cover`, `url_avatar`, `medium_avatar_url`, and comment `image_list` descriptors into fast HTTPS or local `file://` image URLs.
public enum QipaoImageURLBuilder {
    private static let mirrorLock = NSLock()
    private nonisolated(unsafe) static var alternateMirrors: [String: [URL]] = [:]

    /// Produces a stable, signature-agnostic cache identity for ByteDance/Qishui CDN URLs
    /// so rotating `?x-expires=...&x-signature=...&l=...` params or mirror hosts (`p3-sign` vs `p26-sign`)
    /// never cause cache misses or SwiftUI view identity resets.
    public static func canonicalCacheKey(for url: URL) -> String {
        if url.isFileURL {
            return "file:\(url.path)"
        }
        let host = url.host?.lowercased() ?? ""
        let path = url.path
        if path.count > 4,
           (host.contains("douyinpic.com")
            || host.contains("byteimg.com")
            || host.contains("qishui.com")
            || host.contains("bdimgs.com")) {
            return "cdn:\(path)"
        }
        return url.absoluteString
    }

    public static func canonicalCacheKey(forRawURL raw: String) -> String {
        guard let url = URL(string: raw) else { return raw }
        return canonicalCacheKey(for: url)
    }

    public static func fallbackURLs(for primaryURL: URL) -> [URL] {
        let key = canonicalCacheKey(for: primaryURL)
        mirrorLock.lock()
        let list = alternateMirrors[key] ?? []
        mirrorLock.unlock()
        return list.filter { $0.absoluteString != primaryURL.absoluteString }
    }

    public static func coverURL(from info: QipaoURLInfo?, sidePixels: Int = 600) -> URL? {
        guard let info else { return nil }
        if let localFile = info.urls?.first(where: { $0.hasPrefix("file://") }),
           let fileURL = URL(string: localFile) {
            return fileURL
        }

        let clamped = max(96, min(sidePixels, 1080))

        if let uri = info.uri, !uri.isEmpty {
            // Prefer fastest global Anycast edges (`p3-sign`, `p11-sign`) & hardware-accelerated `.jpeg`/`.jpg` URLs
            if let preferredJPEG = preferredURL(from: info.urls, matching: {
                $0.contains(uri) && $0.hasPrefix("http") && ($0.contains(".jpeg") || $0.contains(".jpg"))
            }), let resolved = URL(string: rewriteFastHost(preferredJPEG)) {
                registerAlternates(from: info.urls, matching: { $0.contains(uri) && $0.hasPrefix("http") }, primary: resolved)
                return resolved
            }
            if let firstFull = preferredURL(from: info.urls, matching: { $0.contains(uri) && $0.hasPrefix("http") }),
               let resolved = URL(string: rewriteFastHost(firstFull)) {
                registerAlternates(from: info.urls, matching: { $0.contains(uri) && $0.hasPrefix("http") }, primary: resolved)
                return resolved
            }

            let basePrefix: String
            if let firstBase = preferredURL(from: info.urls, matching: { $0.hasPrefix("http") }) {
                basePrefix = rewriteFastHost(firstBase)
            } else {
                basePrefix = QipaoConstants.preferredCoverCDNPrefix
            }

            let suffix: String
            if let tpl = info.templatePrefix, !tpl.isEmpty {
                suffix = "\(tpl)-crop-center:\(clamped):\(clamped).jpg"
            } else {
                suffix = "c5_\(clamped)x\(clamped).jpg"
            }

            let joined = basePrefix.hasSuffix("/")
                ? "\(basePrefix)\(uri)~\(suffix)"
                : "\(basePrefix)/\(uri)~\(suffix)"
            return URL(string: joined)
        }

        if let preferredDirectJPEG = preferredURL(from: info.urls, matching: {
            $0.hasPrefix("http") && ($0.contains(".jpeg") || $0.contains(".jpg"))
        }), let resolved = URL(string: rewriteFastHost(preferredDirectJPEG)) {
            registerAlternates(from: info.urls, matching: { $0.hasPrefix("http") }, primary: resolved)
            return resolved
        }
        if let direct = preferredURL(from: info.urls, matching: { $0.hasPrefix("http") }),
           let resolved = URL(string: rewriteFastHost(direct)) {
            registerAlternates(from: info.urls, matching: { $0.hasPrefix("http") }, primary: resolved)
            return resolved
        }
        return nil
    }

    /// Resolves transparent PNG icon descriptors (`img-template-type="resize"` in Qipao `FeedModeItem`).
    public static func resizeIconURL(from info: QipaoURLInfo?, sidePixels: Int = 96) -> URL? {
        guard let info else { return nil }
        let clamped = max(48, min(sidePixels, 512))

        if let uri = info.uri, !uri.isEmpty {
            if let firstFull = preferredURL(from: info.urls, matching: { $0.contains(uri) && $0.hasPrefix("http") }) {
                return URL(string: rewriteFastHost(firstFull))
            }

            let basePrefix: String
            if let firstBase = preferredURL(from: info.urls, matching: { $0.hasPrefix("http") }) {
                basePrefix = rewriteFastHost(firstBase)
            } else {
                basePrefix = QipaoConstants.preferredCoverCDNPrefix
            }

            let suffix: String
            if let tpl = info.templatePrefix, !tpl.isEmpty {
                suffix = "\(tpl)-resize:\(clamped):\(clamped).png"
            } else {
                suffix = "c5_\(clamped)x\(clamped).png"
            }

            let joined = basePrefix.hasSuffix("/")
                ? "\(basePrefix)\(uri)~\(suffix)"
                : "\(basePrefix)/\(uri)~\(suffix)"
            return URL(string: joined)
        }

        if let direct = preferredURL(from: info.urls, matching: { $0.hasPrefix("http") }) {
            return URL(string: rewriteFastHost(direct))
        }
        return nil
    }

    private static func preferredURL(from urls: [String]?, matching predicate: (String) -> Bool) -> String? {
        guard let urls, !urls.isEmpty else { return nil }
        var best: String?
        var bestRank = Int.max
        for candidate in urls where predicate(candidate) {
            let rank = hostPriority(of: candidate)
            if rank < bestRank {
                bestRank = rank
                best = candidate
                if rank == 0 { break }
            }
        }
        return best
    }

    private static func registerAlternates(
        from urls: [String]?,
        matching predicate: (String) -> Bool,
        primary: URL
    ) {
        guard let urls, urls.count > 1 else { return }
        let sorted = urls
            .filter(predicate)
            .sorted { hostPriority(of: $0) < hostPriority(of: $1) }
            .compactMap { URL(string: rewriteFastHost($0)) }
            .filter { $0.absoluteString != primary.absoluteString }
        guard !sorted.isEmpty else { return }
        let key = canonicalCacheKey(for: primary)
        mirrorLock.lock()
        if alternateMirrors.count > 2_048 {
            alternateMirrors.removeAll(keepingCapacity: true)
        }
        alternateMirrors[key] = Array(sorted.prefix(3))
        mirrorLock.unlock()
    }

    private static func hostPriority(of rawURL: String) -> Int {
        guard let host = URLComponents(string: rawURL)?.host?.lowercased() else { return 50 }
        if host == "p3-luna.douyinpic.com" || host == "p3.douyinpic.com" || host == "p3-sign.douyinpic.com" {
            return 0
        }
        if host.hasPrefix("p11-") || host.hasPrefix("p11.") {
            return 1
        }
        if host.hasPrefix("p6-") || host.hasPrefix("p6.") {
            return 2
        }
        if host.contains("-ex-") || host.hasPrefix("p26") || host.hasPrefix("p9") {
            return 10
        }
        return 4
    }

    private static func rewriteFastHost(_ rawURL: String) -> String {
        guard var components = URLComponents(string: rawURL), let host = components.host else {
            return rawURL
        }
        // Regional `p5-ex-*`, `p26`, `p6-luna` edges occasionally throttle outside CN;
        // `p3-luna.douyinpic.com` and `p3.douyinpic.com` are ByteDance's fastest global Anycast edges.
        if host.hasSuffix("-luna.douyinpic.com") && host != "p3-luna.douyinpic.com" {
            components.host = "p3-luna.douyinpic.com"
        } else if (host.hasPrefix("p26.") || host.hasPrefix("p9.") || host.contains("-ex-"))
                    && host.hasSuffix(".douyinpic.com") && !host.contains("-sign.") {
            components.host = QipaoConstants.preferredAvatarCDNHost
        }
        return components.string ?? rawURL
    }
}

import Foundation

/// Resolves Qishui `url_cover`, `url_avatar`, `medium_avatar_url`, and comment `image_list` descriptors into fast HTTPS or local `file://` image URLs.
public enum QishuiImageURLBuilder {
    public static func coverURL(from info: QishuiURLInfo?, sidePixels: Int = 600) -> URL? {
        guard let info else { return nil }
        if let localFile = info.urls?.first(where: { $0.hasPrefix("file://") }),
           let fileURL = URL(string: localFile) {
            return fileURL
        }

        let clamped = max(96, min(sidePixels, 1080))

        if let uri = info.uri, !uri.isEmpty {
            // Prefer hardware-accelerated `.jpeg` / `.jpg` full URLs (e.g. signed comment images on `-sign.douyinpic.com`) over `.image` WebP/HEIC
            if let preferredJPEG = info.urls?.first(where: {
                $0.contains(uri) && $0.hasPrefix("http") && ($0.contains(".jpeg") || $0.contains(".jpg"))
            }) {
                return URL(string: rewriteFastHost(preferredJPEG))
            }
            if let firstFull = info.urls?.first(where: { $0.contains(uri) && $0.hasPrefix("http") }) {
                return URL(string: rewriteFastHost(firstFull))
            }

            let basePrefix: String
            if let firstBase = info.urls?.first(where: { $0.hasPrefix("http") }) {
                basePrefix = rewriteFastHost(firstBase)
            } else {
                basePrefix = QishuiConstants.preferredCoverCDNPrefix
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

        if let preferredDirectJPEG = info.urls?.first(where: {
            $0.hasPrefix("http") && ($0.contains(".jpeg") || $0.contains(".jpg"))
        }) {
            return URL(string: rewriteFastHost(preferredDirectJPEG))
        }
        if let direct = info.urls?.first(where: { $0.hasPrefix("http") }) {
            return URL(string: rewriteFastHost(direct))
        }
        return nil
    }

    /// Resolves transparent PNG icon descriptors (`img-template-type="resize"` in Qishui `FeedModeItem`).
    public static func resizeIconURL(from info: QishuiURLInfo?, sidePixels: Int = 96) -> URL? {
        guard let info else { return nil }
        let clamped = max(48, min(sidePixels, 512))

        if let uri = info.uri, !uri.isEmpty {
            if let firstFull = info.urls?.first(where: { $0.contains(uri) && $0.hasPrefix("http") }) {
                return URL(string: rewriteFastHost(firstFull))
            }

            let basePrefix: String
            if let firstBase = info.urls?.first(where: { $0.hasPrefix("http") }) {
                basePrefix = rewriteFastHost(firstBase)
            } else {
                basePrefix = QishuiConstants.preferredCoverCDNPrefix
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

        if let direct = info.urls?.first(where: { $0.hasPrefix("http") }) {
            return URL(string: rewriteFastHost(direct))
        }
        return nil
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
            components.host = QishuiConstants.preferredAvatarCDNHost
        }
        return components.string ?? rawURL
    }
}

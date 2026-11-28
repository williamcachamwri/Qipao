import Foundation

/// Common Qishui GoAPI status envelope (`status_info`).
public struct QishuiStatusInfo: Codable, Equatable, Sendable {
    public var logID: String?
    public var now: Int64?
    public var nowTsMs: Int64?
    public var statusMsg: String?

    enum CodingKeys: String, CodingKey {
        case logID = "log_id"
        case now
        case nowTsMs = "now_ts_ms"
        case statusMsg = "status_msg"
    }
}

/// Qishui multi-CDN image descriptor (`url_cover`, `url_avatar`, `medium_avatar_url`, `larger_avatar_url`).
public struct QishuiURLInfo: Codable, Equatable, Hashable, Sendable {
    public var uri: String?
    public var urls: [String]?
    public var template: String?
    public var templatePrefix: String?
    public var needCompleteURL: Bool?

    public init(
        uri: String? = nil,
        urls: [String]? = nil,
        template: String? = nil,
        templatePrefix: String? = nil,
        needCompleteURL: Bool? = nil
    ) {
        self.uri = uri
        self.urls = urls
        self.template = template
        self.templatePrefix = templatePrefix
        self.needCompleteURL = needCompleteURL
    }

    enum CodingKeys: String, CodingKey {
        case uri
        case urls
        case template
        case templatePrefix = "template_prefix"
        case needCompleteURL = "need_complete_url"
    }

    public func resolvedURL(sidePixels: Int = 600) -> URL? {
        if let first = urls?.first, first.hasPrefix("file://"), let fileURL = URL(string: first) {
            return fileURL
        }
        return QishuiImageURLBuilder.coverURL(from: self, sidePixels: sidePixels)
    }

    public func resolvedIconURL(sidePixels: Int = 96) -> URL? {
        QishuiImageURLBuilder.resizeIconURL(from: self, sidePixels: sidePixels)
    }
}

/// Hex RGB color swatch returned on Qishui tracks, albums, and playlists.
public struct QishuiRGBColor: Codable, Equatable, Hashable, Sendable {
    public var rgb: String?
    public var alpha: String?
}

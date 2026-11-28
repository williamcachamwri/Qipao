import Foundation

extension Notification.Name {
    static let qipaoTriggerUpdateCheck = Notification.Name("QipaoTriggerUpdateCheck")
}

/// Published release metadata resolved from Sparkle `appcast.xml` or GitHub Releases.
struct AppUpdateResult: Equatable, Sendable {
    let currentVersion: String
    let latestVersion: String
    let releaseName: String
    let releaseURL: URL
    let downloadURL: URL?
    let releaseNotes: String?
    let publishedAt: Date?

    var hasUpdate: Bool {
        AppVersion.compare(latestVersion, to: currentVersion) == .orderedDescending
    }
}

enum AppUpdateError: Error, Equatable {
    case noRelease
    case invalidRelease

    var message: String {
        switch self {
        case .noRelease: return tr("暂无已发布的更新版本。")
        case .invalidRelease: return tr("版本发布信息不完整。")
        }
    }
}

/// Keyless Sparkle 2.0 `appcast.xml` + GitHub Releases update checker for ad-hoc / unsigned macOS builds.
///
/// Queries `appcast.xml` (`SUFeedURL`) first without requiring an Apple Developer ID certificate or EdDSA
/// signature, and falls back to the GitHub Releases REST endpoint if the raw feed is unavailable.
enum AppUpdateService {
    static let repositoryURL = URL(string: "https://github.com/williamcachamwri/Qipao")!
    static let appcastURL = URL(string: "https://raw.githubusercontent.com/williamcachamwri/Qipao/main/appcast.xml")!

    private static let releasesURL = URL(
        string: "https://api.github.com/repos/williamcachamwri/Qipao/releases?per_page=30"
    )!

    static func check(currentVersion: String = AppVersion.current) async throws -> AppUpdateResult {
        if let appcastResult = try? await checkSparkleAppcast(currentVersion: currentVersion) {
            return appcastResult
        }
        return try await checkGitHubReleases(currentVersion: currentVersion)
    }

    // MARK: - Keyless Sparkle 2.0 `appcast.xml` Feed

    private static func checkSparkleAppcast(currentVersion: String) async throws -> AppUpdateResult {
        let feedURL = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
            .flatMap(URL.init(string:)) ?? appcastURL

        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/rss+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        request.setValue("Qipao/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let parsed = parseSparkleAppcast(data: data, currentVersion: currentVersion) else {
            throw AppUpdateError.invalidRelease
        }
        return parsed
    }

    static func parseSparkleAppcast(data: Data, currentVersion: String) -> AppUpdateResult? {
        let delegate = SparkleAppcastXMLDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse(), !delegate.items.isEmpty else { return nil }

        let sorted = delegate.items.sorted { lhs, rhs in
            AppVersion.compare(lhs.shortVersion, to: rhs.shortVersion) == .orderedDescending
        }
        guard let best = sorted.first, !best.shortVersion.isEmpty else { return nil }

        let fallbackReleasePage = URL(
            string: "https://github.com/williamcachamwri/Qipao/releases/tag/v\(AppVersion.displayName(best.shortVersion))"
        ) ?? repositoryURL
        let pageURL = best.releaseNotesURL ?? best.linkURL ?? fallbackReleasePage

        return AppUpdateResult(
            currentVersion: currentVersion,
            latestVersion: best.shortVersion,
            releaseName: best.title.isEmpty ? "气泡音 v\(AppVersion.displayName(best.shortVersion))" : best.title,
            releaseURL: pageURL,
            downloadURL: best.enclosureURL,
            releaseNotes: Self.plainTextSummary(from: best.descriptionHTML),
            publishedAt: best.pubDate
        )
    }

    // MARK: - GitHub Releases REST Fallback

    private static func checkGitHubReleases(currentVersion: String) async throws -> AppUpdateResult {
        var request = URLRequest(url: releasesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Qipao/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { throw AppUpdateError.noRelease }
        guard (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let releases = try decoder.decode([GitHubRelease].self, from: data)
        guard let release = releases.first(where: { !$0.draft && !$0.prerelease }) else {
            throw AppUpdateError.noRelease
        }
        let latest = release.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !latest.isEmpty, let page = URL(string: release.htmlURL) else {
            throw AppUpdateError.invalidRelease
        }
        let assetURL = release.assets?
            .first(where: { $0.name.hasSuffix(".dmg") || $0.name.hasSuffix(".zip") })
            .flatMap { URL(string: $0.browserDownloadURL) }

        return AppUpdateResult(
            currentVersion: currentVersion,
            latestVersion: latest,
            releaseName: release.name.flatMap { $0.isEmpty ? nil : $0 } ?? latest,
            releaseURL: page,
            downloadURL: assetURL,
            releaseNotes: Self.plainTextSummary(from: release.body ?? ""),
            publishedAt: release.publishedAt
        )
    }

    private static func plainTextSummary(from raw: String) -> String? {
        let stripped = raw
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return nil }
        if stripped.count <= 260 { return stripped }
        return String(stripped.prefix(260)) + "…"
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: String
        let publishedAt: Date?
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case publishedAt = "published_at"
            case draft
            case prerelease
            case assets
        }
    }
}

private final class SparkleAppcastXMLDelegate: NSObject, XMLParserDelegate {
    struct Item {
        var title = ""
        var shortVersion = ""
        var buildVersion = ""
        var descriptionHTML = ""
        var linkURL: URL?
        var releaseNotesURL: URL?
        var enclosureURL: URL?
        var pubDate: Date?
    }

    var items: [Item] = []
    private var currentItem: Item?
    private var currentElement = ""
    private var textBuffer = ""

    private static let rfc2822Formatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return fmt
    }()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        textBuffer = ""

        if elementName == "item" {
            currentItem = Item()
        } else if elementName == "enclosure", currentItem != nil {
            if let urlStr = attributeDict["url"], let url = URL(string: urlStr) {
                currentItem?.enclosureURL = url
            }
            if let shortVer = attributeDict["sparkle:shortVersionString"], !shortVer.isEmpty {
                currentItem?.shortVersion = shortVer
            }
            if let ver = attributeDict["sparkle:version"], !ver.isEmpty {
                currentItem?.buildVersion = ver
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) {
            textBuffer += str
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName == "item" {
            if var finished = currentItem {
                if finished.shortVersion.isEmpty, !finished.buildVersion.isEmpty {
                    finished.shortVersion = AppVersion.releaseVersion(fromBuildNumber: finished.buildVersion)
                        ?? finished.buildVersion
                }
                items.append(finished)
            }
            currentItem = nil
        } else if currentItem != nil {
            switch elementName {
            case "title":
                currentItem?.title = trimmed
            case "sparkle:shortVersionString":
                if !trimmed.isEmpty { currentItem?.shortVersion = trimmed }
            case "sparkle:version":
                if !trimmed.isEmpty { currentItem?.buildVersion = trimmed }
            case "description":
                currentItem?.descriptionHTML = trimmed
            case "link":
                currentItem?.linkURL = URL(string: trimmed)
            case "sparkle:releaseNotesLink":
                currentItem?.releaseNotesURL = URL(string: trimmed)
            case "pubDate":
                currentItem?.pubDate = Self.rfc2822Formatter.date(from: trimmed)
            default:
                break
            }
        }
        textBuffer = ""
    }
}

enum AppUpdateSettings {
    private static let key = "updates.checkOnLaunch"

    static var checksOnLaunch: Bool {
        get {
            guard UserDefaults.standard.object(forKey: key) != nil else { return true }
            return UserDefaults.standard.bool(forKey: key)
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

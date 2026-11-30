import Foundation

// 随应用包内置的版本更新日志模型
struct AppReleaseNotes: Equatable, Sendable {
    let version: String
    let entries: [String]

    static let empty = AppReleaseNotes(version: "", entries: [])

    // 按当前系统首选语言加载内置更新说明条目
    static func load() -> AppReleaseNotes {
        guard let url = Bundle.main.url(forResource: "ReleaseNotes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data),
              file.schemaVersion == schemaVersion else { return .empty }
        let language = Locale.preferredLanguages.first ?? "vi"
        let key = language.hasPrefix("vi") ? "vi" : "en"
        let entries = file.localizedEntries[key] ?? file.localizedEntries["en"] ?? []
        return AppReleaseNotes(version: file.version, entries: entries)
    }

    private static let schemaVersion = 1

    private struct File: Decodable, Sendable {
        let schemaVersion: Int
        let version: String
        let localizedEntries: [String: [String]]
    }
}

// 记录已展示过的更新日志版本号以避免重复弹窗
enum AppReleaseNotesStore {
    private static let key = "releaseNotes.lastPresentedVersion"

    static func shouldPresent(_ notes: AppReleaseNotes) -> Bool {
        guard !notes.entries.isEmpty, !notes.version.isEmpty else { return false }
        guard let seen = UserDefaults.standard.string(forKey: key) else { return true }
        return AppVersion.compare(notes.version, to: seen) == .orderedDescending
    }

    static func markPresented(_ notes: AppReleaseNotes) {
        UserDefaults.standard.set(notes.version, forKey: key)
    }
}

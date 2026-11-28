import Foundation

/// The app's own version numbers, and the arithmetic that says which one is newer.
/// `CFBundleVersion` carries the marketing version in its digits — `90 | major(2) | minor(2) | patch(2)`,
/// so `9000100` is `0.1.0` — letting a build number compare against a Sparkle appcast or GitHub tag cleanly.
enum AppVersion {
    private static let prefix = 90

    static var marketing: String { Bundle.main.appVersion }
    static var build: String { Bundle.main.appBuildNumber }

    /// The version to show and compare: the digits where they are ours, the marketing version when not.
    static var current: String { releaseVersion(fromBuildNumber: build) ?? marketing }

    /// `9000100` → `0.1.0`. A number without the `90` prefix falls back to `CFBundleShortVersionString`.
    static func releaseVersion(fromBuildNumber buildNumber: String) -> String? {
        guard let digits = Int(buildNumber), digits / 100_000 == prefix else { return nil }
        let body = digits % 100_000
        return "\(body / 10_000).\((body % 10_000) / 100).\(body % 100)"
    }

    /// Encode `major.minor.patch` into `90XXYYZZ` (`0.1.0` → `9000100`).
    static func encodedBuildNumber(for version: String) -> String {
        let p = parts(version)
        let major = min(max(p.count > 0 ? p[0] : 0, 0), 99)
        let minor = min(max(p.count > 1 ? p[1] : 0, 0), 99)
        let patch = min(max(p.count > 2 ? p[2] : 0, 0), 99)
        return String(format: "%02d%02d%02d%02d", prefix, major, minor, patch)
    }

    /// Which of two versions is newer, ignoring a leading `v`, spacing, and parts the shorter one lacks
    /// (`0.1` and `0.1.0` are the same release).
    static func compare(_ lhs: String, to rhs: String) -> ComparisonResult {
        let left = parts(lhs), right = parts(rhs)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    /// A version without its tag decoration, for a screen that has to say `0.1.0` and not `v0.1.0`.
    static func displayName(_ version: String) -> String {
        version.hasPrefix("v") || version.hasPrefix("V") ? String(version.dropFirst()) : version
    }

    private static func parts(_ version: String) -> [Int] {
        version.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            .split { !$0.isNumber }
            .compactMap { Int($0) }
    }
}

extension Bundle {
    var appVersion: String {
        object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

    var appBuildNumber: String {
        object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "9000100"
    }
}

import Foundation

// 应用构建号与语义化版本号双向编解码及比较工具
enum AppVersion {
    private static let prefix = 90

    static var marketing: String { Bundle.main.appVersion }
    static var build: String { Bundle.main.appBuildNumber }

    // 返回当前用于展示和比对的标准版本号字符串
    static var current: String { releaseVersion(fromBuildNumber: build) ?? marketing }

    // 将编码构建号还原为三段式主次补丁版本号
    static func releaseVersion(fromBuildNumber buildNumber: String) -> String? {
        guard let digits = Int(buildNumber), digits / 100_000 == prefix else { return nil }
        let body = digits % 100_000
        return "\(body / 10_000).\((body % 10_000) / 100).\(body % 100)"
    }

    // 将三段式语义版本号编码为七位构建号
    static func encodedBuildNumber(for version: String) -> String {
        let p = parts(version)
        let major = min(max(p.count > 0 ? p[0] : 0, 0), 9)
        let minor = min(max(p.count > 1 ? p[1] : 0, 0), 99)
        let patch = min(max(p.count > 2 ? p[2] : 0, 0), 99)
        return String(format: "%02d%d%02d%02d", prefix, major, minor, patch)
    }

    // 忽略前缀字符与缺省段位比较两个版本号的新旧顺序
    static func compare(_ lhs: String, to rhs: String) -> ComparisonResult {
        let left = parts(lhs), right = parts(rhs)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    // 去除版本号前导标签字母以生成纯数字展示名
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

import Foundation

/// 按千字节二进制单位向下取整一位小数格式化文件体积的工具
public enum DataSize {
    public static func string(
        _ bytes: Int64,
        decimalSeparator: String = Locale.current.decimalSeparator ?? "."
    ) -> String {
        let kilobyte: Int64 = 1024
        let megabyte = kilobyte * 1024
        let gigabyte = megabyte * 1024

        if bytes >= gigabyte {
            return formatted(bytes, unit: gigabyte, suffix: "GB", decimalSeparator: decimalSeparator)
        } else if bytes >= megabyte {
            return formatted(bytes, unit: megabyte, suffix: "MB", decimalSeparator: decimalSeparator)
        } else if bytes >= kilobyte {
            return formatted(bytes, unit: kilobyte, suffix: "KB", decimalSeparator: decimalSeparator)
        }
        return "\(bytes) B"
    }

    private static func formatted(
        _ bytes: Int64,
        unit: Int64,
        suffix: String,
        decimalSeparator: String
    ) -> String {
        let whole = bytes / unit
        let tenth = bytes % unit * 10 / unit
        guard tenth != 0 else { return "\(whole) \(suffix)" }
        return "\(whole)\(decimalSeparator)\(tenth) \(suffix)"
    }

    private static func separator() -> String {
        Locale.current.decimalSeparator ?? "."
    }
}

/// 将秒数格式化为分秒或时分秒时间戳文本的工具
public enum MediaClock {
    public static func duration(_ seconds: Int?) -> String? {
        guard let seconds, seconds >= 0 else { return nil }
        let hours = seconds / 3600
        let minutes = seconds / 60 % 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

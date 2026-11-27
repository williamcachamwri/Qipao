import Foundation

/// Pure Simplified Chinese string formatter (zero i18n lookup).
func localized(_ format: String, _ arguments: CVarArg...) -> String {
    guard !arguments.isEmpty else { return format }
    return String(format: format, arguments: arguments)
}

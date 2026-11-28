import Foundation
import Support

/// Reactive 3-language (`简体中文`, `繁體中文`, `English`) string lookup and `CVarArg` formatter.
@inline(__always)
func tr(_ zhHans: String) -> String {
    QipaoL10n.s(zhHans)
}

@inline(__always)
func tr(_ zhHans: String, _ zhHant: String, _ en: String) -> String {
    QipaoL10n.tr(zhHans, zhHant, en)
}

func localized(_ format: String, _ arguments: CVarArg...) -> String {
    QipaoL10n.format(format, arguments)
}

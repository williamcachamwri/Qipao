import Foundation
import Support

// 简体中文、繁体中文与英文三语响应式本地化查询与格式化入口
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

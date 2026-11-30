import Foundation
import Testing
@testable import Support

@Suite("SearchTextFold")
struct SearchTextFoldTests {
    static func assertNormalized(_ input: String, _ expected: String) {
        #expect(SearchTextFold.normalized(input) == expected, "failed for \(input)")
    }

    @Test("acceptance case from the spec")
    func specCase() {
        Self.assertNormalized("Em ghi điều anh dặn dò", "em ghi dieu anh dan do")
        // 验证无音调越南语查询词与带完整声调修饰的原始标题折叠至同一检索键
        #expect(SearchTextFold.normalized("em ghi dieu anh dan do")
            == SearchTextFold.normalized("Em ghi điều anh dặn dò"))
    }

    @Test("precomposed Vietnamese vowels fold to ASCII")
    func vowels() {
        Self.assertNormalized("Đêm không ngủ được", "dem khong ngu duoc")
        Self.assertNormalized("Tương Tư À", "tuong tu a")
        Self.assertNormalized("ngã tư sở", "nga tu so")
        Self.assertNormalized("ĐẶNG LỆ THU", "dang le thu")
        Self.assertNormalized("Tình yêu là_bản phối lại", "tinh yeu la_ban phoi lai")
    }

    @Test("whitespace collapses, case folds")
    func spacing() {
        Self.assertNormalized("  Em   với \n anh  ", "em voi anh")
        Self.assertNormalized("LỶ LỄ", "ly le")
    }

    @Test("ASCII input is unchanged")
    func plainAscii() {
        Self.assertNormalized("Hello World 123", "hello world 123")
        Self.assertNormalized("", "")
    }

    /// 验证越南语横杠字母必须经显式映射才能完成无音调折叠的回归守卫测试
    @Test("diacritic folding alone is not enough for Vietnamese")
    func foldingAloneIsInsufficient() {
        let folded = ("điều" as NSString).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        #expect(folded != "dieu", "Foundation folding now handles đ; revisit SearchTextFold")
        #expect(folded == "đieu")
    }
}

import CoreFoundation
import Foundation
import Observation

/// Supported interface languages in Qipao (`简体中文`, `繁體中文`, `English`).
public enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"

    public var id: String { rawValue }

    public var nativeTitle: String {
        switch self {
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }

    public var subtitle: String {
        switch self {
        case .zhHans: return "Simplified Chinese"
        case .zhHant: return "Traditional Chinese"
        case .en: return "English"
        }
    }

    public var locale: Locale {
        Locale(identifier: rawValue)
    }
}

public extension Notification.Name {
    static let qipaoLanguageDidChange = Notification.Name("local.qipao.languageDidChange")
}

/// Live-reactive `@Observable` localization controller.
/// Switching `AppLocalization.shared.language` updates 100% of views, menus, popovers, and panels immediately without restarting.
@MainActor
@Observable
public final class AppLocalization {
    public static let shared = AppLocalization()

    private static let storageKey = "qipao.app.language"

    public var language: AppLanguage {
        didSet {
            guard oldValue != language else { return }
            UserDefaults.standard.set(language.rawValue, forKey: Self.storageKey)
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
            QipaoL10n.setSnapshotLanguage(language)
            NotificationCenter.default.post(name: .qipaoLanguageDidChange, object: language)
        }
    }

    private init() {
        let initial: AppLanguage
        if let saved = UserDefaults.standard.string(forKey: Self.storageKey),
           let parsed = AppLanguage(rawValue: saved) {
            initial = parsed
        } else {
            initial = .zhHans
        }
        self.language = initial
        UserDefaults.standard.set([initial.rawValue], forKey: "AppleLanguages")
        QipaoL10n.setSnapshotLanguage(initial)
    }
}

/// Thread-safe, zero-idle-overhead 3-language (`zh-Hans`, `zh-Hant`, `en`) translator.
public enum QipaoL10n {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var snapshotLanguage: AppLanguage = {
        if let saved = UserDefaults.standard.string(forKey: "qipao.app.language"),
           let parsed = AppLanguage(rawValue: saved) {
            return parsed
        }
        return .zhHans
    }()

    public static func setSnapshotLanguage(_ lang: AppLanguage) {
        lock.lock()
        snapshotLanguage = lang
        lock.unlock()
    }

    /// Reads the active `AppLanguage`. On the main thread, accesses `@Observable AppLocalization.shared.language`
    /// so SwiftUI automatically tracks language changes on every view that renders localized text.
    public static func currentLanguage() -> AppLanguage {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                AppLocalization.shared.language
            }
        }
        lock.lock()
        let current = snapshotLanguage
        lock.unlock()
        return current
    }

    /// Explicit 3-way inline translation helper.
    public static func tr(_ zhHans: String, _ zhHant: String, _ en: String, language: AppLanguage? = nil) -> String {
        switch language ?? currentLanguage() {
        case .zhHans: return zhHans
        case .zhHant: return zhHant
        case .en: return en
        }
    }

    /// Translates a Simplified Chinese UI string or dynamic phrase into the active language (`zh-Hans`, `zh-Hant`, `en`).
    public static func s(_ zhHans: String, language: AppLanguage? = nil) -> String {
        let lang = language ?? currentLanguage()
        guard !zhHans.isEmpty, lang != .zhHans else { return zhHans }

        if let exact = exactTable[zhHans] {
            return lang == .zhHant ? exact.zhHant : exact.en
        }

        if let dynamic = translateDynamic(zhHans, to: lang) {
            return dynamic
        }

        if lang == .zhHant {
            return toTraditionalChinese(zhHans)
        }
        return zhHans
    }

    /// Translates a `String(format:)` template and interpolates `CVarArg` arguments.
    public static func format(_ formatKey: String, _ arguments: [CVarArg], language: AppLanguage? = nil) -> String {
        let translatedFormat = s(formatKey, language: language)
        guard !arguments.isEmpty else { return translatedFormat }
        return String(format: translatedFormat, arguments: arguments)
    }

    /// Converts Simplified Chinese text (such as dynamic Qipao server categories, radio titles, or IP regions)
    /// into idiomatic Traditional Chinese (`zh-Hant`) using CoreFoundation ICU `"Hans-Hant"` + regional vocabulary overrides.
    public static func toTraditionalChinese(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let mutable = NSMutableString(string: text)
        CFStringTransform(mutable, nil, "Hans-Hant" as CFString, false)
        var out = mutable as String
        for (src, dst) in hantTermOverrides where out.contains(src) {
            out = out.replacingOccurrences(of: src, with: dst)
        }
        return out
    }

    private static let hantTermOverrides: [(String, String)] = [
        ("軟件", "軟體"),
        ("默認", "預設"),
        ("菜單欄", "選單列"),
        ("狀態欄", "狀態列"),
        ("剪貼板", "剪貼簿"),
        ("搜索", "搜尋"),
        ("設置", "設定"),
        ("視頻", "影片"),
        ("網絡", "網路"),
        ("刷新", "重新整理"),
        ("加載", "載入"),
        ("鏈接", "連結"),
        ("賬號", "帳號"),
        ("退出登錄", "登出"),
        ("登錄", "登入"),
        ("在線", "線上"),
        ("字體", "字型"),
        ("字號", "字級")
    ]

    // MARK: - Dynamic / Interpolated Phrase Translator

    private static func translateDynamic(_ raw: String, to lang: AppLanguage) -> String? {
        // 1. Track / Song / Reply / Mode counts (specific prefixes BEFORE generic `hasSuffix(" 首")`)
        if raw.hasPrefix("隐私 · "), raw.hasSuffix(" 首") {
            let num = String(raw.dropFirst("隐私 · ".count).dropLast(" 首".count))
            return lang == .zhHant ? "隱私 · \(num) 首" : "Private · \(num) songs"
        }
        if raw.hasPrefix("歌单 · "), raw.hasSuffix(" 首") {
            let num = String(raw.dropFirst("歌单 · ".count).dropLast(" 首".count))
            return lang == .zhHant ? "歌單 · \(num) 首" : "Playlist · \(num) songs"
        }
        if raw.hasPrefix("共 "), raw.hasSuffix(" 首") {
            let num = String(raw.dropFirst("共 ".count).dropLast(" 首".count))
            return lang == .zhHant ? "共 \(num) 首" : "\(num) songs total"
        }
        if raw.hasSuffix(" 个视频"), let num = sliceBefore(raw, suffix: " 个视频"), !num.contains("·") {
            return lang == .zhHant ? "\(num) 部影片" : "\(num) videos"
        }
        if raw.hasSuffix(" 条内容"), let num = sliceBefore(raw, suffix: " 条内容"), !num.contains("·") {
            return lang == .zhHant ? "\(num) 則內容" : "\(num) items"
        }
        if raw.hasSuffix(" 次浏览"), let num = sliceBefore(raw, suffix: " 次浏览") {
            return lang == .zhHant ? "\(num) 次瀏覽" : "\(num) views"
        }
        if raw.hasSuffix(" 人参与"), let num = sliceBefore(raw, suffix: " 人参与") {
            return lang == .zhHant ? "\(num) 人參與" : "\(num) posts"
        }
        if raw.hasPrefix("第 "), raw.hasSuffix(" 集") {
            let num = String(raw.dropFirst("第 ".count).dropLast(" 集".count))
            return lang == .zhHant ? "第 \(num) 集" : "Ep. \(num)"
        }
        if raw.hasPrefix("共 "), raw.hasSuffix(" 集") {
            let num = String(raw.dropFirst("共 ".count).dropLast(" 集".count))
            return lang == .zhHant ? "共 \(num) 集" : "\(num) Eps"
        }
        if raw.hasSuffix("集"), let num = sliceBefore(raw, suffix: "集"), !num.isEmpty, num.allSatisfy(\.isNumber) {
            return lang == .zhHant ? "\(num)集" : "\(num) Eps"
        }
        if raw.hasPrefix("第 "), raw.hasSuffix(" 段") {
            let num = String(raw.dropFirst("第 ".count).dropLast(" 段".count))
            return lang == .zhHant ? "第 \(num) 段" : "Part \(num)"
        }
        if raw.hasPrefix("精彩段落 ") {
            let num = String(raw.dropFirst("精彩段落 ".count))
            return lang == .zhHant ? "精彩段落 \(num)" : "Highlight \(num)"
        }
        if raw.hasPrefix("已选 "), raw.hasSuffix(" 行歌词") {
            let num = String(raw.dropFirst("已选 ".count).dropLast(" 行歌词".count))
            return lang == .zhHant ? "已選 \(num) 行歌詞" : "\(num) \(num == "1" ? "line" : "lines") selected"
        }
        if raw.hasPrefix("已选 "), raw.hasSuffix(" 首") {
            let num = String(raw.dropFirst("已选 ".count).dropLast(" 首".count))
            return lang == .zhHant ? "已選 \(num) 首" : "\(num) selected"
        }
        if raw.hasSuffix(" 首"), let num = sliceBefore(raw, suffix: " 首"), !num.contains("·") {
            return lang == .zhHant ? "\(num) 首" : "\(num) songs"
        }
        if raw.hasSuffix(" 首单曲"), !raw.contains("·") {
            let num = String(raw.dropLast(" 首单曲".count))
            return lang == .zhHant ? "\(num) 首單曲" : "\(num) singles"
        }
        if raw.hasSuffix(" 首歌曲"), !raw.contains("·") {
            let num = String(raw.dropLast(" 首歌曲".count))
            return lang == .zhHant ? "\(num) 首歌曲" : "\(num) tracks"
        }
        if raw.hasPrefix("音乐人 · "), raw.hasSuffix(" 首单曲") {
            let num = String(raw.dropFirst("音乐人 · ".count).dropLast(" 首单曲".count))
            return lang == .zhHant ? "音樂人 · \(num) 首單曲" : "Artist · \(num) tracks"
        }
        if raw.hasPrefix("歌手 · "), raw.hasSuffix(" 首歌曲") {
            let num = String(raw.dropFirst("歌手 · ".count).dropLast(" 首歌曲".count))
            return lang == .zhHant ? "歌手 · \(num) 首歌曲" : "Artist · \(num) tracks"
        }
        if raw.hasPrefix("专辑 · ") {
            let name = String(raw.dropFirst("专辑 · ".count))
            return lang == .zhHant ? "專輯 · \(name)" : "Album · \(name)"
        }
        if raw.hasPrefix("专辑与单曲（"), raw.hasSuffix("）") {
            let num = String(raw.dropFirst("专辑与单曲（".count).dropLast())
            return lang == .zhHant ? "專輯與單曲（\(num)）" : "Albums & Singles (\(num))"
        }
        if raw.hasPrefix("全部 "), raw.hasSuffix(" 种模式") {
            let num = String(raw.dropFirst("全部 ".count).dropLast(" 种模式".count))
            return lang == .zhHant ? "全部 \(num) 種模式" : "All \(num) Modes"
        }
        if raw.hasPrefix("黑名单管理（"), raw.hasSuffix("）") {
            let num = String(raw.dropFirst("黑名单管理（".count).dropLast())
            return lang == .zhHant ? "黑名單管理（\(num)）" : "Blocked Accounts (\(num))"
        }
        if raw.hasPrefix("抖音与汽水全量表情（"), raw.hasSuffix("）") {
            let num = String(raw.dropFirst("抖音与汽水全量表情（".count).dropLast())
            return lang == .zhHant ? "抖音與汽水全量表情（\(num)）" : "Douyin & Qipao Emojis (\(num))"
        }
        if raw.hasPrefix("睡眠定时（"), raw.hasSuffix("）") {
            let badge = String(raw.dropFirst("睡眠定时（".count).dropLast())
            return lang == .zhHant ? "睡眠定時（\(badge)）" : "Sleep Timer (\(badge))"
        }
        if raw.hasPrefix("本地·") {
            let spd = String(raw.dropFirst("本地·".count))
            return lang == .zhHant ? "本機·\(spd)" : "Local·\(spd)"
        }
        if raw.hasSuffix(" 首常听") {
            let num = String(raw.dropLast(" 首常听".count))
            return lang == .zhHant ? "\(num) 首常聽" : "\(num) top songs"
        }
        if raw.hasPrefix("共 "), raw.hasSuffix(" 位好友") {
            let num = String(raw.dropFirst("共 ".count).dropLast(" 位好友".count))
            return lang == .zhHant ? "共 \(num) 位好友" : "\(num) friends"
        }
        if raw.hasPrefix("热门 MV 与视频（"), raw.hasSuffix("）") {
            let num = String(raw.dropFirst("热门 MV 与视频（".count).dropLast())
            return lang == .zhHant ? "熱門 MV 與影片（\(num)）" : "Music Videos & MVs (\(num))"
        }
        if raw.hasPrefix("当前高潮段落 ") {
            let win = String(raw.dropFirst("当前高潮段落 ".count))
            return lang == .zhHant ? "目前高潮段落 \(win)" : "Chorus window \(win)"
        }
        if raw.hasPrefix("摘录歌词（"), raw.hasSuffix("）") {
            let frac = String(raw.dropFirst("摘录歌词（".count).dropLast())
            return lang == .zhHant ? "摘錄歌詞（\(frac)）" : "Selected Lyrics (\(frac))"
        }
        if raw.hasSuffix(" 分钟"), !raw.contains("小时"), !raw.contains("前"), !raw.contains("后"),
           let m = Int(raw.dropLast(" 分钟".count).trimmingCharacters(in: .whitespaces)) {
            return lang == .zhHant ? "\(m) 分鐘" : "\(m) min"
        }
        if raw.hasSuffix(" 分钟"), let hrRange = raw.range(of: " 小时 "),
           let h = Int(raw[..<hrRange.lowerBound].trimmingCharacters(in: .whitespaces)) {
            let m = String(raw[hrRange.upperBound..<raw.index(raw.endIndex, offsetBy: -" 分钟".count)])
            return lang == .zhHant ? "\(h) 小時 \(m) 分鐘" : "\(h) hr \(m) min"
        }
        if raw.hasSuffix(" 天"), !raw.contains("村龄"), !raw.contains("前"),
           let d = Int(raw.dropLast(" 天".count).trimmingCharacters(in: .whitespaces)) {
            return lang == .zhHant ? "\(d) 天" : "\(d) days"
        }
        if raw.hasPrefix("已开启一起听房间 #") {
            let code = String(raw.dropFirst("已开启一起听房间 #".count))
            return lang == .zhHant ? "已開啟一起聽房間 #\(code)" : "Started Listen Together room #\(code)"
        }
        if raw.hasPrefix("已开启好友一起听房间 #") {
            let code = String(raw.dropFirst("已开启好友一起听房间 #".count))
            return lang == .zhHant ? "已開啟好友一起聽房間 #\(code)" : "Started Listen Together room #\(code)"
        }
        if raw.hasPrefix("已将 "), raw.hasSuffix(" 首热门单曲加入下一首播放") {
            let n = String(raw.dropFirst("已将 ".count).dropLast(" 首热门单曲加入下一首播放".count))
            return lang == .zhHant ? "已將 \(n) 首熱門單曲加入下一首播放" : "Queued \(n) top songs to play next"
        }
        if raw.hasPrefix("已将 "), raw.hasSuffix(" 首歌曲加入下一首播放") {
            let n = String(raw.dropFirst("已将 ".count).dropLast(" 首歌曲加入下一首播放".count))
            return lang == .zhHant ? "已將 \(n) 首歌曲加入下一首播放" : "Queued \(n) songs to play next"
        }
        if raw.hasPrefix("提交生成失败：") {
            let detail = String(raw.dropFirst("提交生成失败：".count))
            return lang == .zhHant ? "提交產生失敗：\(detail)" : "Generation failed: \(detail)"
        }
        if raw.hasPrefix("已结束一起听房间 #") {
            let code = String(raw.dropFirst("已结束一起听房间 #".count))
            return lang == .zhHant ? "已結束一起聽房間 #\(code)" : "Ended Listen Together room #\(code)"
        }
        if raw.hasPrefix("已加入「"), let mid = raw.range(of: "」的一起听房间 #") {
            let who = String(raw[raw.index(raw.startIndex, offsetBy: "已加入「".count)..<mid.lowerBound])
            let code = String(raw[mid.upperBound...])
            return lang == .zhHant
                ? "已加入「\(who)」的一起聽房間 #\(code)"
                : "Joined \(who)'s Listen Together room #\(code)"
        }
        if raw.hasPrefix("房主：") {
            let who = String(raw.dropFirst("房主：".count))
            return lang == .zhHant ? "房主：\(who)" : "Host: \(who)"
        }
        if raw.hasPrefix("已连接房主：") {
            let who = String(raw.dropFirst("已连接房主：".count))
            return lang == .zhHant ? "已連線房主：\(who)" : "Synced with \(who)"
        }
        if raw.hasPrefix("邀请你加入汽水音乐「一起听」房间 #"), let mid = raw.range(of: "，正在同步收听 ") {
            let code = String(raw[raw.index(raw.startIndex, offsetBy: "邀请你加入汽水音乐「一起听」房间 #".count)..<mid.lowerBound])
            let song = String(raw[mid.upperBound...])
            return lang == .zhHant
                ? "邀請你加入汽水音樂「一起聽」房間 #\(code)，正在同步收聽 \(song)"
                : "Join my Qipao Listen Together room #\(code) — listening to \(song)"
        }
        if raw.hasPrefix("共 "), raw.hasSuffix(" 首精选单曲 · 点击任意歌曲立即连播") {
            let num = String(raw.dropFirst("共 ".count).dropLast(" 首精选单曲 · 点击任意歌曲立即连播".count))
            return lang == .zhHant
                ? "共 \(num) 首精選單曲 · 點擊任意歌曲立即連播"
                : "\(num) curated songs · Click any track to play"
        }
        if raw.hasPrefix("已为你编排「"), raw.hasSuffix("」主题歌单") {
            let theme = String(raw.dropFirst("已为你编排「".count).dropLast("」主题歌单".count))
            return lang == .zhHant
                ? "已為你編排「\(theme)」主題歌單"
                : "Curated mix for “\(theme)”"
        }
        if raw.hasPrefix("已保存为云端歌单「"), raw.hasSuffix("」") {
            let name = String(raw.dropFirst("已保存为云端歌单「".count).dropLast())
            return lang == .zhHant
                ? "已儲存為雲端歌單「\(name)」"
                : "Saved as cloud playlist “\(name)”"
        }
        if raw.hasPrefix("正在匹配汽水音乐曲库（"), raw.hasSuffix("）…") {
            let frac = String(raw.dropFirst("正在匹配汽水音乐曲库（".count).dropLast("）…".count))
            return lang == .zhHant
                ? "正在比對汽水音樂曲庫（\(frac)）…"
                : "Matching Qipao catalog (\(frac))…"
        }
        if raw.hasPrefix("成功匹配 "), raw.hasSuffix(" 首") {
            let frac = String(raw.dropFirst("成功匹配 ".count).dropLast(" 首".count))
            return lang == .zhHant
                ? "成功比對 \(frac) 首"
                : "Matched \(frac) tracks"
        }
        if raw.hasPrefix("导入 "), raw.hasSuffix(" 首至云端歌单") {
            let num = String(raw.dropFirst("导入 ".count).dropLast(" 首至云端歌单".count))
            return lang == .zhHant
                ? "匯入 \(num) 首至雲端歌單"
                : "Import \(num) Songs to Cloud Playlist"
        }
        if raw.hasSuffix(" pt（标准）") {
            let num = String(raw.dropLast(" pt（标准）".count))
            return lang == .zhHant ? "\(num) pt（標準）" : "\(num) pt (Default)"
        }
        if raw.hasPrefix("已成功导入 "), let mid = raw.range(of: " 首歌曲至「"), raw.hasSuffix("」") {
            let num = String(raw[raw.index(raw.startIndex, offsetBy: "已成功导入 ".count)..<mid.lowerBound])
            let name = String(raw[mid.upperBound..<raw.index(raw.endIndex, offsetBy: -1)])
            return lang == .zhHant
                ? "已成功匯入 \(num) 首歌曲至「\(name)」"
                : "Imported \(num) songs into “\(name)”"
        }

        // 2. Profile metadata (`累计听歌 X 小时 Y 分钟`, `本周听歌 X 小时 Y 分钟`, `18岁`, `男 · 18岁`, `抖音号 X`, `村龄 X 天`)
        if raw.hasPrefix("累计听歌 "), raw.hasSuffix(" 分钟"), let hrRange = raw.range(of: " 小时 ") {
            let h = String(raw[raw.index(raw.startIndex, offsetBy: "累计听歌 ".count)..<hrRange.lowerBound])
            let m = String(raw[hrRange.upperBound..<raw.index(raw.endIndex, offsetBy: -" 分钟".count)])
            return lang == .zhHant
                ? "累計聽歌 \(h) 小時 \(m) 分鐘"
                : "Listened \(h) hr \(m) min"
        }
        if raw.hasPrefix("本周听歌 "), raw.hasSuffix(" 分钟"), let hrRange = raw.range(of: " 小时 ") {
            let h = String(raw[raw.index(raw.startIndex, offsetBy: "本周听歌 ".count)..<hrRange.lowerBound])
            let m = String(raw[hrRange.upperBound..<raw.index(raw.endIndex, offsetBy: -" 分钟".count)])
            return lang == .zhHant
                ? "本週聽歌 \(h) 小時 \(m) 分鐘"
                : "This week: \(h) hr \(m) min"
        }
        if raw.contains("超过汽水星球"), let pctEnd = raw.range(of: "%") {
            let digits = raw[..<pctEnd.lowerBound].reversed().prefix { $0.isNumber || $0 == "." }.reversed()
            let pct = String(digits)
            if !pct.isEmpty {
                return lang == .zhHant
                    ? "聽歌總時長 · 超過汽水星球 \(pct)% 的用戶"
                    : "Total listening time · Ahead of \(pct)% of Qipao users"
            }
        }
        if raw.hasPrefix("已同步累计听歌时长："), raw.hasSuffix(" 分钟"), let hrRange = raw.range(of: " 小时 ") {
            let h = String(raw[raw.index(raw.startIndex, offsetBy: "已同步累计听歌时长：".count)..<hrRange.lowerBound])
            let m = String(raw[hrRange.upperBound..<raw.index(raw.endIndex, offsetBy: -" 分钟".count)])
            return lang == .zhHant
                ? "已同步累計聽歌時長：\(h) 小時 \(m) 分鐘"
                : "Synced total listening time: \(h) hr \(m) min"
        }
        if raw.hasPrefix("村龄 "), raw.hasSuffix(" 天") {
            let d = String(raw.dropFirst("村龄 ".count).dropLast(" 天".count))
            return lang == .zhHant ? "樂齡 \(d) 天" : "\(d) days on Qipao"
        }
        if raw.hasPrefix("抖音号：") {
            let id = String(raw.dropFirst("抖音号：".count))
            return lang == .zhHant ? "抖音號：\(id)" : "Douyin ID: \(id)"
        }
        if raw.hasPrefix("抖音号 ") {
            let id = String(raw.dropFirst("抖音号 ".count))
            return lang == .zhHant ? "抖音號 \(id)" : "Douyin ID \(id)"
        }
        if raw.hasPrefix("男 · "), raw.hasSuffix("岁") {
            let age = String(raw.dropFirst("男 · ".count).dropLast())
            return lang == .zhHant ? "男 · \(age)歲" : "Male · \(age)"
        }
        if raw.hasPrefix("女 · "), raw.hasSuffix("岁") {
            let age = String(raw.dropFirst("女 · ".count).dropLast())
            return lang == .zhHant ? "女 · \(age)歲" : "Female · \(age)"
        }
        if raw.hasSuffix("岁"), Int(raw.dropLast()) != nil {
            let age = String(raw.dropLast())
            return lang == .zhHant ? "\(age)歲" : "Age \(age)"
        }
        if raw.hasPrefix("你分享的音乐及评论共获得了 "), raw.hasSuffix(" 次赞。") {
            let n = String(raw.dropFirst("你分享的音乐及评论共获得了 ".count).dropLast(" 次赞。".count))
            return lang == .zhHant
                ? "你分享的音樂及評論共獲得了 \(n) 次讚。"
                : "Your shared music and comments received \(n) likes."
        }

        // 3. Comments & Replies (`展开 X 条回复`, `X 条回复`, `回复 @X`, `X 分钟前`, `来自 @X 的评论配图`)
        if raw.hasPrefix("展开 "), raw.hasSuffix(" 条回复") {
            let n = String(raw.dropFirst("展开 ".count).dropLast(" 条回复".count))
            return lang == .zhHant ? "展開 \(n) 則回覆" : "View \(n) replies"
        }
        if raw.hasSuffix(" 条回复") {
            let n = String(raw.dropLast(" 条回复".count))
            return lang == .zhHant ? "\(n) 則回覆" : "\(n) replies"
        }
        if raw.hasPrefix("回复 @"), raw.hasSuffix("：") {
            let who = String(raw.dropFirst("回复 @".count).dropLast())
            return lang == .zhHant ? "回覆 @\(who)：" : "Reply to @\(who): "
        }
        if raw.hasPrefix("回复 @") {
            let who = String(raw.dropFirst("回复 @".count))
            return lang == .zhHant ? "回覆 @\(who)" : "Reply to @\(who)"
        }
        if raw.hasPrefix("查看「"), raw.hasSuffix("」主页") {
            let who = String(raw.dropFirst("查看「".count).dropLast("」主页".count))
            return lang == .zhHant ? "查看「\(who)」主頁" : "View \(who)'s Profile"
        }
        if raw.hasPrefix("拉黑「@"), raw.hasSuffix("」") {
            let who = String(raw.dropFirst("拉黑「@".count).dropLast())
            return lang == .zhHant ? "封鎖「@\(who)」" : "Block @\(who)"
        }
        if raw.hasPrefix("来自 @"), raw.hasSuffix(" 的评论配图") {
            let who = String(raw.dropFirst("来自 @".count).dropLast(" 的评论配图".count))
            return lang == .zhHant ? "來自 @\(who) 的評論配圖" : "Photo by @\(who)"
        }
        if raw.hasPrefix("《"), raw.hasSuffix("》高清封面") {
            let title = String(raw.dropFirst().dropLast("》高清封面".count))
            return lang == .zhHant ? "《\(title)》高畫質封面" : "\"\(title)\" HD Cover"
        }
        if raw.hasPrefix("举报 @"), let mid = raw.range(of: " 的评论：「"), raw.hasSuffix("」") {
            let who = String(raw[raw.index(raw.startIndex, offsetBy: "举报 @".count)..<mid.lowerBound])
            let excerpt = String(raw[mid.upperBound..<raw.index(before: raw.endIndex)])
            return lang == .zhHant
                ? "檢舉 @\(who) 的評論：「\(excerpt)」"
                : "Report @\(who)'s comment: \"\(excerpt)\""
        }
        if raw.hasSuffix(" 分钟前"), let n = Int(raw.dropLast(" 分钟前".count)) {
            return lang == .zhHant ? "\(n) 分鐘前" : "\(n)m ago"
        }
        if raw.hasSuffix(" 小时前"), let n = Int(raw.dropLast(" 小时前".count)) {
            return lang == .zhHant ? "\(n) 小時前" : "\(n)h ago"
        }
        if raw.hasSuffix(" 天前"), let n = Int(raw.dropLast(" 天前".count)) {
            return lang == .zhHant ? "\(n) 天前" : "\(n)d ago"
        }

        // 4. Context menus & Navigation actions
        if raw.hasPrefix("查看歌手「"), raw.hasSuffix("」") {
            let name = String(raw.dropFirst("查看歌手「".count).dropLast())
            return lang == .zhHant ? "查看歌手「\(name)」" : "Go to Artist \"\(name)\""
        }
        if raw.hasPrefix("查看专辑《"), raw.hasSuffix("》") {
            let name = String(raw.dropFirst("查看专辑《".count).dropLast())
            return lang == .zhHant ? "查看專輯《\(name)》" : "Go to Album \"\(name)\""
        }
        if raw.hasPrefix("正在播放：") {
            let name = String(raw.dropFirst("正在播放：".count))
            return lang == .zhHant ? "正在播放：\(s(name, language: lang))" : "Playing: \(s(name, language: lang))"
        }
        if raw.hasPrefix("正在播放《"), raw.hasSuffix("》") {
            let name = String(raw.dropFirst("正在播放《".count).dropLast())
            return lang == .zhHant ? "正在播放《\(name)》" : "Now playing \"\(name)\""
        }
        if raw.hasPrefix("汽水单曲 #") {
            let suffix = String(raw.dropFirst("汽水单曲 #".count))
            return lang == .zhHant ? "汽水單曲 #\(suffix)" : "Qipao Track #\(suffix)"
        }

        // 5. Toasts & Confirmations
        if raw.hasPrefix("已添加到「"), raw.hasSuffix("」") {
            let target = String(raw.dropFirst("已添加到「".count).dropLast())
            let localTarget = s(target, language: lang)
            return lang == .zhHant ? "已加入到「\(localTarget)」" : "Added to \"\(localTarget)\""
        }
        if raw.hasPrefix("已从「"), raw.hasSuffix("」移除") {
            let target = String(raw.dropFirst("已从「".count).dropLast("」移除".count))
            let localTarget = s(target, language: lang)
            return lang == .zhHant ? "已從「\(localTarget)」移除" : "Removed from \"\(localTarget)\""
        }
        if raw.hasPrefix("已将 "), let mid = raw.range(of: " 首歌曲添加到「"), raw.hasSuffix("」") {
            let n = String(raw[raw.index(raw.startIndex, offsetBy: "已将 ".count)..<mid.lowerBound])
            let target = s(String(raw[mid.upperBound..<raw.index(before: raw.endIndex)]), language: lang)
            return lang == .zhHant ? "已將 \(n) 首歌曲加入到「\(target)」" : "Added \(n) songs to \"\(target)\""
        }
        if raw.hasPrefix("已将「"), raw.hasSuffix("」加入黑名单") {
            let who = String(raw.dropFirst("已将「".count).dropLast("」加入黑名单".count))
            return lang == .zhHant ? "已將「\(who)」加入黑名單" : "Blocked \"\(who)\""
        }
        if raw.hasPrefix("已将「"), raw.hasSuffix("」移出黑名单") {
            let who = String(raw.dropFirst("已将「".count).dropLast("」移出黑名单".count))
            return lang == .zhHant ? "已將「\(who)」移出黑名單" : "Unblocked \"\(who)\""
        }
        if raw.hasPrefix("已关注歌手「"), raw.hasSuffix("」") {
            let who = String(raw.dropFirst("已关注歌手「".count).dropLast())
            return lang == .zhHant ? "已關注歌手「\(who)」" : "Following artist \"\(who)\""
        }
        if raw.hasPrefix("已关注「"), raw.hasSuffix("」") {
            let who = String(raw.dropFirst("已关注「".count).dropLast())
            return lang == .zhHant ? "已關注「\(who)」" : "Following \"\(who)\""
        }
        if raw.hasPrefix("已取消关注「"), raw.hasSuffix("」") {
            let who = String(raw.dropFirst("已取消关注「".count).dropLast())
            return lang == .zhHant ? "已取消關注「\(who)」" : "Unfollowed \"\(who)\""
        }
        if raw.hasPrefix("已创建云端歌单「"), raw.hasSuffix("」") {
            let name = String(raw.dropFirst("已创建云端歌单「".count).dropLast())
            return lang == .zhHant ? "已建立雲端歌單「\(name)」" : "Created cloud playlist \"\(name)\""
        }
        if raw.hasPrefix("已创建歌单「"), raw.hasSuffix("」") {
            let name = String(raw.dropFirst("已创建歌单「".count).dropLast())
            return lang == .zhHant ? "已建立歌單「\(name)」" : "Created playlist \"\(name)\""
        }
        if raw.hasPrefix("确定要删除歌单「"), raw.hasSuffix("」吗？") {
            let name = String(raw.dropFirst("确定要删除歌单「".count).dropLast("」吗？".count))
            return lang == .zhHant ? "確定要刪除歌單「\(name)」嗎？" : "Delete playlist \"\(name)\"?"
        }
        if raw.hasPrefix("已开始后台下载 "), raw.hasSuffix(" 首歌曲") {
            let n = String(raw.dropFirst("已开始后台下载 ".count).dropLast(" 首歌曲".count))
            return lang == .zhHant ? "已開始背景下載 \(n) 首歌曲" : "Downloading \(n) songs in background"
        }
        if raw.hasPrefix("已完成 "), raw.hasSuffix(" 首歌曲下载") {
            let n = String(raw.dropFirst("已完成 ".count).dropLast(" 首歌曲下载".count))
            return lang == .zhHant ? "已完成 \(n) 首歌曲下載" : "Downloaded \(n) songs"
        }
        if raw.hasPrefix("已导入 "), raw.hasSuffix(" 首本地音乐") {
            let n = String(raw.dropFirst("已导入 ".count).dropLast(" 首本地音乐".count))
            return lang == .zhHant ? "已匯入 \(n) 首本機音樂" : "Imported \(n) local tracks"
        }
        if raw.hasPrefix("已删除 "), raw.hasSuffix(" 首本地离线歌曲。") {
            let n = String(raw.dropFirst("已删除 ".count).dropLast(" 首本地离线歌曲。".count))
            return lang == .zhHant ? "已刪除 \(n) 首本機離線歌曲。" : "Deleted \(n) offline downloads."
        }
        if raw.hasPrefix("已释放 "), raw.hasSuffix(" 在线试听缓存。") {
            let sz = String(raw.dropFirst("已释放 ".count).dropLast(" 在线试听缓存。".count))
            return lang == .zhHant ? "已釋放 \(sz) 線上試聽快取。" : "Freed \(sz) of streaming audio cache."
        }
        if raw.hasPrefix("已释放 "), raw.hasSuffix(" 封面与头像缓存。") {
            let sz = String(raw.dropFirst("已释放 ".count).dropLast(" 封面与头像缓存。".count))
            return lang == .zhHant ? "已釋放 \(sz) 封面與頭像快取。" : "Freed \(sz) of artwork & avatar cache."
        }
        if raw.hasPrefix("正在开启《"), raw.hasSuffix("》相似歌曲漫游…") {
            let name = String(raw.dropFirst("正在开启《".count).dropLast("》相似歌曲漫游…".count))
            return lang == .zhHant ? "正在開啟《\(name)》相似歌曲漫遊…" : "Starting radio based on \"\(name)\"…"
        }
        if raw.hasPrefix("已开启《"), raw.hasSuffix("》相似歌曲漫游") {
            let name = String(raw.dropFirst("已开启《".count).dropLast("》相似歌曲漫游".count))
            return lang == .zhHant ? "已開啟《\(name)》相似歌曲漫遊" : "Started radio for \"\(name)\""
        }
        if raw.hasPrefix("正在开启「"), raw.hasSuffix("」歌手电台…") {
            let name = String(raw.dropFirst("正在开启「".count).dropLast("」歌手电台…".count))
            return lang == .zhHant ? "正在開啟「\(name)」歌手電台…" : "Starting \"\(name)\" artist radio…"
        }
        if raw.hasPrefix("已开启「"), raw.hasSuffix("」歌手电台") {
            let name = String(raw.dropFirst("已开启「".count).dropLast("」歌手电台".count))
            return lang == .zhHant ? "已開啟「\(name)」歌手電台" : "Playing \"\(name)\" artist radio"
        }
        if raw.hasPrefix("已为你开启「"), raw.hasSuffix("」电台") {
            let name = s(String(raw.dropFirst("已为你开启「".count).dropLast("」电台".count)), language: lang)
            return lang == .zhHant ? "已為你開啟「\(name)」電台" : "Switched to \"\(name)\" radio"
        }
        if raw.hasPrefix("已为你开启") {
            let mode = s(String(raw.dropFirst("已为你开启".count)), language: lang)
            return lang == .zhHant ? "已為你開啟\(mode)" : "Switched to \(mode)"
        }
        if raw.hasPrefix("已打开分享歌单「"), raw.hasSuffix("」") {
            let name = String(raw.dropFirst("已打开分享歌单「".count).dropLast())
            return lang == .zhHant ? "已打開分享歌單「\(name)」" : "Opened shared playlist \"\(name)\""
        }
        if raw.hasPrefix("已打开分享专辑《"), raw.hasSuffix("》") {
            let name = String(raw.dropFirst("已打开分享专辑《".count).dropLast())
            return lang == .zhHant ? "已打開分享專輯《\(name)》" : "Opened shared album \"\(name)\""
        }
        if raw.hasPrefix("已打开歌手「"), raw.hasSuffix("」") {
            let name = String(raw.dropFirst("已打开歌手「".count).dropLast())
            return lang == .zhHant ? "已打開歌手「\(name)」" : "Opened artist \"\(name)\""
        }
        if raw.hasPrefix("已打开用户「"), raw.hasSuffix("」主页") {
            let name = String(raw.dropFirst("已打开用户「".count).dropLast("」主页".count))
            return lang == .zhHant ? "已打開用戶「\(name)」主頁" : "Opened \"\(name)\"'s profile"
        }

        // 6. Error templates
        if raw.hasPrefix("无效的请求地址：") {
            let p = String(raw.dropFirst("无效的请求地址：".count))
            return lang == .zhHant ? "無效的請求位址：\(p)" : "Invalid request URL: \(p)"
        }
        if raw.hasPrefix("服务器请求失败（HTTP "), raw.hasSuffix("）") {
            let code = String(raw.dropFirst("服务器请求失败（HTTP ".count).dropLast())
            return lang == .zhHant ? "伺服器請求失敗（HTTP \(code)）" : "Server request failed (HTTP \(code))"
        }
        if raw.hasPrefix("网络开小差了，请稍后重试（"), raw.hasSuffix("）") {
            let code = String(raw.dropFirst("网络开小差了，请稍后重试（".count).dropLast())
            return lang == .zhHant ? "網路暫時異常，請稍後重試（\(code)）" : "Network error, please try again (\(code))"
        }
        if raw.hasPrefix("二维码获取失败（错误码 "), raw.hasSuffix("）") {
            let code = String(raw.dropFirst("二维码获取失败（错误码 ".count).dropLast())
            return lang == .zhHant ? "QR Code 取得失敗（錯誤碼 \(code)）" : "Failed to load QR code (Error \(code))"
        }
        if raw.hasPrefix("扫码登录失败（错误码 "), raw.hasSuffix("）") {
            let code = String(raw.dropFirst("扫码登录失败（错误码 ".count).dropLast())
            return lang == .zhHant ? "掃碼登入失敗（錯誤碼 \(code)）" : "QR sign-in failed (Error \(code))"
        }
        if raw.hasPrefix("音频流加载失败：") {
            let r = String(raw.dropFirst("音频流加载失败：".count))
            return lang == .zhHant ? "音訊串流載入失敗：\(r)" : "Stream download failed: \(r)"
        }
        if raw.hasPrefix("音频解密失败：") {
            let r = String(raw.dropFirst("音频解密失败：".count))
            return lang == .zhHant ? "音訊解密失敗：\(r)" : "Audio decryption failed: \(r)"
        }
        if raw.hasPrefix("无法打开本地音乐资料库：") {
            let r = String(raw.dropFirst("无法打开本地音乐资料库：".count))
            return lang == .zhHant ? "無法打開本機音樂資料庫：\(r)" : "Failed to open local music library: \(r)"
        }
        if raw.hasPrefix("无法初始化本地资料库结构：") {
            let r = String(raw.dropFirst("无法初始化本地资料库结构：".count))
            return lang == .zhHant ? "無法初始化本機資料庫結構：\(r)" : "Failed to initialize local library schema: \(r)"
        }
        if raw.hasPrefix("资料库查询预处理失败：") {
            let r = String(raw.dropFirst("资料库查询预处理失败：".count))
            return lang == .zhHant ? "資料庫查詢預處理失敗：\(r)" : "Database query preparation failed: \(r)"
        }

        return nil
    }

    private static func sliceBefore(_ text: String, suffix: String) -> String? {
        guard text.hasSuffix(suffix) else { return nil }
        return String(text.dropLast(suffix.count))
    }

    // MARK: - Complete 3-Language Dictionary (`zh-Hans` -> `(zhHant, en)`)

    public static var allSimplifiedKeys: [String] {
        Array(exactTable.keys)
    }

    private static let exactTable: [String: (zhHant: String, en: String)] = [
        // Brand, Menu Bar & System Menus
        "气泡音": ("氣泡音", "Qipao"),
        "关于气泡音": ("關於氣泡音", "About Qipao"),
        "气泡音迷你播放器": ("氣泡音迷你播放器", "Qipao Mini Player"),
        "气泡音 AI 找歌助手": ("氣泡音 AI 找歌助手", "Qipao AI Music Assistant"),
        "服务": ("服務", "Services"),
        "隐藏气泡音": ("隱藏氣泡音", "Hide Qipao"),
        "隐藏其他": ("隱藏其他", "Hide Others"),
        "全部显示": ("全部顯示", "Show All"),
        "退出气泡音": ("結束氣泡音", "Quit Qipao"),
        "撤销": ("復原", "Undo"),
        "重做": ("重做", "Redo"),
        "剪切": ("剪下", "Cut"),
        "拷贝": ("拷貝", "Copy"),
        "粘贴": ("貼上", "Paste"),
        "表情与符号": ("表情與符號", "Emoji & Symbols"),
        "显示": ("顯示", "View"),
        "进入全屏幕": ("進入全螢幕", "Enter Full Screen"),
        "退出全屏幕": ("離開全螢幕", "Exit Full Screen"),
        "窗口": ("視窗", "Window"),
        "最小化": ("最小化", "Minimize"),
        "全部最小化": ("全部最小化", "Minimize All"),
        "缩放": ("縮放", "Zoom"),
        "全部缩放": ("全部縮放", "Zoom All"),
        "填充窗口": ("填滿視窗", "Fill"),
        "居中窗口": ("置中視窗", "Center"),
        "前置全部窗口": ("將所有視窗移至最前", "Bring All to Front"),
        "排列在前面": ("排列於最前", "Arrange in Front"),
        "关闭窗口": ("關閉視窗", "Close"),
        "关闭全部窗口": ("關閉全部視窗", "Close All"),
        "帮助": ("輔助說明", "Help"),
        "键盘快捷键…": ("鍵盤快速鍵…", "Keyboard Shortcuts…"),
        "分享歌词海报": ("分享歌詞海報", "Share Lyrics"),
        "点击点选最多 5 行歌词生成海报": ("點擊選取最多 5 行歌詞產生海報", "Select up to 5 lines to share as a lyric card"),
        "画幅比例": ("畫幅比例", "Aspect Ratio"),
        "附带翻译歌词": ("附帶翻譯歌詞", "Include Translation"),
        "定位副歌": ("定位副歌", "Chorus"),
        "平坦原声": ("平坦原聲", "Flat"),
        "哈曼曲线": ("哈曼曲線", "Harman Target"),
        "清亮原声": ("清亮原聲", "Acoustic"),
        "人声贴耳": ("人聲貼耳", "Vocal Presence"),
        "澎湃低频": ("澎湃低頻", "Bass Punch"),
        "电音律动": ("電音律動", "Electronic V"),
        "深夜柔和": ("深夜柔和", "Late Night"),
        "预设音效": ("預設音效", "Presets"),
        "10段均衡": ("10段等化器", "10-Band EQ"),
        "K歌伴奏": ("K歌伴奏", "Sing Mode"),
        "K歌伴奏模式": ("K歌伴奏模式", "Toggle Sing Mode"),
        "伴奏": ("伴奏", "Sing"),
        "均衡器": ("等化器", "EQ"),
        "自定义 10 段参量均衡器": ("自訂 10 段參量等化器", "Custom 10-Band Equalizer"),
        "重置均衡器": ("重置等化器", "Reset Equalizer"),
        "预设曲线": ("預設曲線", "Curves"),
        "按输出设备自动记忆": ("依輸出裝置自動記憶", "Remember per Device"),
        "前置增益": ("前置增益", "Preamp"),
        "超低频增强": ("超低頻增強", "Bass Boost"),
        "立体声声场": ("立體聲聲場", "Spatial Width"),
        "K歌 · 伴奏消原唱": ("K歌 · 伴奏消原唱", "Sing · Vocal Attenuation"),
        "智能保留鼓点与低频，实时消除居中主唱人声，配合逐字歌词畅享跟唱。": ("智慧保留鼓點與低頻，即時消除居中主唱人聲，搭配逐字歌詞暢享跟唱。", "Preserves bass & drums while attenuating lead vocals in real time for karaoke sing-along."),
        "保留人声比例": ("保留人聲比例", "Vocal Level"),
        "纯伴奏": ("純伴奏", "Instrumental"),
        "导唱": ("導唱", "Guide Vocal"),
        "听歌识曲": ("聽歌識曲", "Recognize"),
        "听歌识曲…": ("聽歌識曲…", "Recognize Music…"),
        "系统内录": ("系統內錄", "System Audio"),
        "麦克风": ("麥克風", "Microphone"),
        "播放识别到的音乐（支持抖音、网页、视频背景音乐）即可在数秒内匹配无损音源": ("播放辨識到的音樂（支援抖音、網頁、影片背景音樂）即可在數秒內比對無損音源", "Identifies music playing in browsers, videos, or nearby and matches lossless tracks"),
        "正在聆听系统播放的音乐…": ("正在聆聽系統播放的音樂…", "Listening to system audio…"),
        "正在通过麦克风聆听周围音乐…": ("正在透過麥克風聆聽周圍音樂…", "Listening via microphone…"),
        "开始识曲": ("開始識曲", "Start Listening"),
        "停止聆听": ("停止聆聽", "Stop"),
        "已在曲库找到无损音源": ("已在曲庫找到無損音源", "Matched in Lossless Catalog"),
        "重新识曲": ("重新識曲", "Listen Again"),
        "暂未匹配到结果，请靠近音源或确认正在播放音乐后重试": ("暫未比對到結果，請靠近音源或確認正在播放音樂後重試", "No match found yet. Make sure music is playing clearly and try again."),
        "未获得麦克风权限，请在系统设置中允许访问麦克风，或切换至「系统内录」模式。": ("未取得麥克風權限，請在系統設定中允許存取麥克風，或切換至「系統內錄」模式。", "Microphone access is off. Allow Microphone in System Settings or switch to System Audio."),
        "无法捕获系统音频，请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中开启权限。": ("無法擷取系統音訊，請在「系統設定 → 隱私權與安全性 → 螢幕錄影與系統錄音」中開啟權限。", "Enable Screen & System Audio Recording in System Settings → Privacy & Security, or switch to Microphone."),
        "识曲历史": ("識曲紀錄", "Recognized History"),
        "听歌报告": ("聽歌報告", "Sonic Report"),
        "我的音乐基因与听歌报告": ("我的音樂基因與聽歌報告", "My Sonic Aura & Listening Report"),
        "复制报告卡片": ("複製報告卡片", "Copy Report Card"),
        "保存报告 PNG…": ("儲存報告 PNG…", "Save PNG…"),
        "音乐人格": ("音樂人格", "SONIC PERSONA"),
        "黄金听歌时段": ("黃金聽歌時段", "Peak Hours"),
        "24 小时听歌节律": ("24 小時聽歌節律", "24-Hour Listening Rhythm"),
        "挚爱歌手 Top 5": ("摯愛歌手 Top 5", "Top 5 Artists"),
        "常听单曲 Top 5": ("常聽單曲 Top 5", "Top 5 Signature Tracks"),
        "深夜漫游家": ("深夜漫遊家", "Midnight Drifter"),
        "越夜越清醒，旋律是你深夜最忠实的陪伴": ("越夜越清醒，旋律是你深夜最忠實的陪伴", "Music comes alive after midnight — melodies are your sharpest late-night companion."),
        "高解析音质控": ("高解析音質控", "Audiophile Explorer"),
        "偏爱纯粹细腻的声学层次与丰富曲库探索": ("偏愛純粹細膩的聲學層次與豐富曲庫探索", "Devoted to studio-grade fidelity and deep catalog exploration."),
        "旋律收藏家": ("旋律收藏家", "Melody Collector"),
        "在万千旋律中精准捕捉打动人心的好歌": ("在萬千旋律中精準捕捉打動人心的好歌", "Curating an unmistakable personal vault of unforgettable tracks."),
        "全天候乐迷": ("全天候樂迷", "All-Day Listener"),
        "无论清晨通勤还是午后小憩，音乐始终在线": ("無論清晨通勤還是午後小憩，音樂始終在線", "From morning focus to evening wind-down, your soundtrack never stops."),
        "已复制 @3x 高清听歌报告卡片到剪贴板": ("已複製 @3x 高畫質聽歌報告卡片到剪貼簿", "Copied @3x Listening Report card to clipboard"),
        "已保存高清听歌报告图片": ("已儲存高畫質聽歌報告圖片", "Saved Listening Report PNG"),
        "汽水音乐": ("汽水音樂", "Qipao"),
        "汽水音乐 Mac": ("汽水音樂 Mac", "Qipao"),
        "汽水音乐迷你播放器": ("汽水音樂迷你播放器", "Qipao Mini Player"),
        "汽水音乐用户": ("汽水音樂用戶", "Qipao User"),
        "汽水用户": ("汽水用戶", "Qipao User"),
        "汽水音乐人": ("汽水音樂人", "Qipao Artist"),
        "汽水听众": ("汽水聽眾", "Qipao Listener"),
        "我": ("我", "Me"),
        "未登录": ("未登入", "Signed Out"),
        "未知歌手": ("未知歌手", "Unknown Artist"),
        "发现": ("發現", "Discover"),
        "发现音乐": ("發現音樂", "Discover Music"),
        "歌单广场": ("歌單廣場", "Playlist Square"),
        "漫游": ("漫遊", "Stream"),
        "推荐": ("推薦", "For You"),
        "浏览": ("瀏覽", "Browse"),
        "我的音乐": ("我的音樂", "My Music"),
        "我喜欢的音乐": ("我喜歡的音樂", "Liked Songs"),
        "抖音收藏的音乐": ("抖音收藏的音樂", "Douyin Favorites"),
        "我的歌单": ("我的歌單", "My Playlists"),
        "歌单": ("歌單", "Playlists"),
        "创建的歌单": ("建立的歌單", "Created Playlists"),
        "收藏的歌单": ("收藏的歌單", "Saved Playlists"),
        "汽水云端歌单": ("汽水雲端歌單", "Cloud Playlists"),
        "本机歌单": ("本機歌單", "Local Playlists"),
        "历史播放": ("歷史播放", "Recently Played"),
        "最近播放": ("最近播放", "Recently Played"),
        "下载与本地": ("下載與本機", "Downloads & Local"),
        "离线下载": ("離線下載", "Offline Downloads"),
        "本地音乐": ("本機音樂", "Local Music"),
        "个人主页": ("個人主頁", "Profile"),
        "查看个人主页": ("查看個人主頁", "View Profile"),
        "打开个人主页": ("打開個人主頁", "Open Profile"),
        "查看主页": ("查看主頁", "View Profile"),
        "搜索": ("搜尋", "Search"),
        "设置": ("設定", "Settings"),
        "设置（⌘,）": ("設定（⌘,）", "Settings (⌘,)"),
        "界面语言": ("介面語言", "Language"),
        "语言与外观": ("語言與顯示", "Language & Display"),
        "切换简体中文、繁体中文或英文界面（实时生效，无需重启）": ("切換簡體中文、繁體中文或英文介面（即時生效，無需重啟）", "Switch between Simplified Chinese, Traditional Chinese, and English instantly"),

        // Home Heroes & Discover Shelves
        "为你精选": ("為你精選", "Picked for You"),
        "专属推荐": ("專屬推薦", "Personalized"),
        "个性电台": ("個性電台", "Personal Radio"),
        "根据你的听歌口味实时推荐好音乐": ("根據你的聽歌口味即時推薦好音樂", "Real-time recommendations tailored to your taste"),
        "继续收听": ("繼續收聽", "Jump Back In"),
        "接着播放最近听过的歌曲": ("接著播放最近聽過的歌曲", "Continue listening to your recent tracks"),
        "红心珍藏": ("紅心珍藏", "Favorites"),
        "同步你在汽水音乐收藏的全部红心单曲": ("同步你在汽水音樂收藏的全部紅心單曲", "All your hearted tracks synced from Qipao"),
        "热歌榜单": ("熱歌榜單", "Top Charts"),
        "全站热歌榜、新歌榜与精选歌单": ("全站熱歌榜、新歌榜與精選歌單", "Trending hits, new releases, and curated playlists"),
        "私人收藏": ("私人收藏", "Collections"),
        "自建歌单与收藏歌单": ("自建歌單與收藏歌單", "Playlists you created and saved"),
        "离线畅听": ("離線暢聽", "Offline Ready"),
        "无网络也能畅听无损与高品质音乐": ("無網路也能暢聽無損與高品質音樂", "Listen to lossless and high-quality downloads offline"),
        "今日为你推荐": ("今日為你推薦", "Today's Picks"),
        "播放个性电台": ("播放個性電台", "Play Personal Radio"),
        "换一批推荐": ("換一批推薦", "Refresh"),
        "听歌模式": ("聽歌模式", "Listening Modes"),
        "探索更多新模式": ("探索更多新模式", "Explore Mood Radios"),
        "场景与心情电台": ("場景與心情電台", "Mood & Scene Radios"),
        "加载更多电台": ("載入更多電台", "Load More Radios"),
        "官方排行榜": ("官方排行榜", "Official Charts"),
        "推荐歌单": ("推薦歌單", "Featured Playlists"),
        "大家都在听": ("大家都在聽", "Trending Now"),
        "去发现音乐": ("去發現音樂", "Explore Music"),
        "查看全部": ("查看全部", "See All"),

        // Built-in & Server Scene Modes / Categories / Charts
        "个性推荐": ("個性推薦", "For You"),
        "熟悉模式": ("熟悉模式", "Familiar Mode"),
        "新鲜模式": ("新鮮模式", "Fresh Discovery"),
        "热门模式": ("熱門模式", "Trending Mode"),
        "深夜 EMO": ("深夜 EMO", "Late Night EMO"),
        "深夜emo": ("深夜emo", "Late Night EMO"),
        "DJ模式": ("DJ模式", "DJ Mix"),
        "DJ嗨曲": ("DJ嗨曲", "DJ Club"),
        "动感健身": ("動感健身", "Workout"),
        "运动健身": ("運動健身", "Workout"),
        "Chill 放松": ("Chill 放鬆", "Chill & Relax"),
        "小酒馆": ("小酒館", "Acoustic Lounge"),
        "助眠模式": ("助眠模式", "Sleep"),
        "助眠": ("助眠", "Sleep"),
        "车载": ("車載", "Driving"),
        "驾驶": ("駕駛", "Driving"),
        "伤感": ("傷感", "Melancholy"),
        "治愈": ("治癒", "Healing"),
        "学习": ("學習", "Study"),
        "工作": ("工作", "Focus"),
        "派对": ("派對", "Party"),
        "怀旧": ("懷舊", "Throwback"),
        "经典老歌": ("經典老歌", "Classics"),
        "华语": ("華語", "Mandopop"),
        "欧美": ("歐美", "Western"),
        "粤语": ("粵語", "Cantopop"),
        "日语": ("日語", "J-Pop"),
        "韩语": ("韓語", "K-Pop"),
        "流行": ("流行", "Pop"),
        "摇滚": ("搖滾", "Rock"),
        "民谣": ("民謠", "Folk"),
        "电子": ("電子", "Electronic"),
        "电音": ("電音", "Electronic"),
        "说唱": ("說唱", "Hip-Hop"),
        "轻音乐": ("輕音樂", "Instrumental"),
        "纯音乐": ("純音樂", "Instrumental"),
        "古风": ("古風", "Chinese Style"),
        "国风": ("國風", "Chinese Style"),
        "R&B": ("R&B", "R&B"),
        "爵士": ("爵士", "Jazz"),
        "古典": ("古典", "Classical"),
        "ACG": ("ACG", "ACG"),
        "影视原声": ("影視原聲", "Soundtracks"),
        "热歌榜": ("熱歌榜", "Hot Songs"),
        "新歌榜": ("新歌榜", "New Songs"),
        "飙升榜": ("飆升榜", "Viral Surge"),
        "原创榜": ("原創榜", "Originals"),
        "欧美榜": ("歐美榜", "Western Chart"),
        "抖音热歌榜": ("抖音熱歌榜", "Douyin Hits"),

        // Search
        "综合": ("綜合", "Top"),
        "单曲": ("單曲", "Songs"),
        "专辑": ("專輯", "Albums"),
        "歌手": ("歌手", "Artists"),
        "搜索歌曲、歌手、专辑、歌单": ("搜尋歌曲、歌手、專輯、歌單", "Search songs, artists, albums, playlists"),
        "搜索历史": ("搜尋紀錄", "Recent Searches"),
        "清空": ("清空", "Clear"),
        "清空搜索词": ("清空搜尋詞", "Clear Search"),
        "搜索建议": ("搜尋建議", "Suggestions"),
        "正在搜索…": ("正在搜尋…", "Searching…"),
        "热门单曲": ("熱門單曲", "Top Songs"),
        "热门音乐人": ("熱門音樂人", "Top Artists"),
        "热门专辑": ("熱門專輯", "Top Albums"),
        "热门歌单": ("熱門歌單", "Top Playlists"),
        "暂无推荐单曲": ("暫無推薦單曲", "No recommended songs"),
        "暂无推荐音乐人": ("暫無推薦音樂人", "No recommended artists"),
        "暂无推荐专辑": ("暫無推薦專輯", "No recommended albums"),
        "暂无推荐歌单": ("暫無推薦歌單", "No recommended playlists"),

        // Profile, Stats, Social, Music Wall & Privacy
        "关注": ("關注", "Following"),
        "粉丝": ("粉絲", "Followers"),
        "获赞": ("獲讚", "Likes"),
        "获赞详情": ("獲讚詳情", "Likes Received"),
        "知道啦": ("知道啦", "Got It"),
        "知道了": ("知道了", "OK"),
        "累计听歌": ("累計聽歌", "Total Listening"),
        "同步App时长": ("同步App時長", "Sync App Time"),
        "点击校准或同步汽水音乐手机 App 累计/年度听歌时长": ("點擊校準或同步汽水音樂手機 App 累計/年度聽歌時長", "Calibrate or sync your total/annual listening hours from the Qipao mobile app"),
        "同步汽水音乐累计听歌时长": ("同步汽水音樂累計聽歌時長", "Sync Total Listening Time"),
        "由于汽水音乐 PC 接口在海外网络未下发手机端的年度/历史总听歌时长，你可填入手机 App「我的」页面显示的时长，此后 Mac 端每一分钟播放都会在此基础上实时累加。": (
            "由於汽水音樂 PC 介面未下發手機端的年度/歷史總聽歌時長，你可填入手機 App「我的」頁面顯示的時長，此後 Mac 端每一分鐘播放都會在此基礎上即時累加。",
            "Qipao's PC API only returns recent history duration. Enter the total hours shown on your mobile app's Me tab — every minute played on Mac will automatically add to it."
        ),
        "小时": ("小時", "hr"),
        "分钟": ("分鐘", "min"),
        "保存同步": ("儲存同步", "Save & Sync"),
        "恢复自动估算": ("恢復自動估算", "Reset to Auto"),
        "已恢复自动统计时长": ("已恢復自動統計時長", "Reverted to automatic duration calculation"),
        "男": ("男", "Male"),
        "女": ("女", "Female"),
        "刷新资料": ("重新整理資料", "Refresh Profile"),
        "退出登录": ("登出", "Sign Out"),
        "确定要退出汽水音乐登录吗？": ("確定要登出汽水音樂嗎？", "Sign out of Qipao?"),
        "当前账号的登录凭证、试听缓存与封面缓存将被清理。": ("目前帳號的登入憑證、試聽快取與封面快取將被清理。", "Your session credentials, stream cache, and cached covers will be cleared."),
        "当前账号的登录凭证、音频缓存与封面缓存将被清理。": ("目前帳號的登入憑證、音訊快取與封面快取將被清理。", "Your session credentials, audio cache, and cached covers will be cleared."),
        "听歌排行": ("聽歌排行", "Top Played"),
        "播放常听排行": ("播放常聽排行", "Play Top Tracks"),
        "暂无听歌排行": ("暫無聽歌排行", "No Top Tracks Yet"),
        "多听几首喜欢的歌，你的常听歌曲排行榜会自动生成。": ("多聽幾首喜歡的歌，你的常聽歌曲排行榜會自動產生。", "Keep listening to your favorite tracks to build your personal chart."),
        "收藏": ("收藏", "Saved"),
        "关注的歌手": ("關注的歌手", "Followed Artists"),
        "暂无收藏的歌单与专辑": ("暫無收藏的歌單與專輯", "No Saved Playlists or Albums"),
        "你在汽水音乐收藏的歌单与专辑将自动同步到这里。": ("你在汽水音樂收藏的歌單與專輯將自動同步到這裡。", "Playlists and albums you save on Qipao will appear here."),
        "暂无公开收藏": ("暫無公開收藏", "No Public Collections"),
        "暂无公开歌单": ("暫無公開歌單", "No Public Playlists"),
        "暂无公开关注": ("暫無公開關注", "No Public Following"),
        "暂无歌单": ("暫無歌單", "No Playlists"),
        "创建新歌单，或从歌单广场收藏你喜爱的歌单。": ("建立新歌單，或從歌單廣場收藏你喜愛的歌單。", "Create a new playlist or save ones you love from Playlist Square."),
        "新建歌单": ("新增歌單", "New Playlist"),
        "新建云端歌单": ("新增雲端歌單", "New Cloud Playlist"),
        "新建云端歌单并收藏…": ("新增雲端歌單並收藏…", "New Cloud Playlist with Song…"),
        "创建": ("建立", "Create"),
        "请输入歌单名称": ("請輸入歌單名稱", "Playlist title"),
        "输入歌单名称": ("輸入歌單名稱", "Enter playlist title"),
        "歌单名称": ("歌單名稱", "Playlist Title"),
        "歌单简介": ("歌單簡介", "Description"),
        "选填：添加歌单简介": ("選填：新增歌單簡介", "Optional description"),
        "编辑": ("編輯", "Edit"),
        "编辑歌单资料": ("編輯歌單資料", "Edit Playlist"),
        "更换歌单封面…": ("更換歌單封面…", "Change Cover…"),
        "选择歌单封面图片": ("選擇歌單封面圖片", "Choose Playlist Cover"),
        "支持 JPG / PNG / HEIC，保存后自动上传同步至汽水音乐云端。": ("支援 JPG / PNG / HEIC，儲存後自動上傳同步至汽水音樂雲端。", "Supports JPG, PNG, and HEIC. Syncs automatically to Qipao Cloud."),
        "设为隐私歌单": ("設為隱私歌單", "Private Playlist"),
        "开启后仅自己可见，不会显示在公开个人主页": ("開啟後僅自己可見，不會顯示在公開個人主頁", "Only visible to you and hidden from your public profile"),
        "隐私歌单": ("隱私歌單", "Private"),
        "删除歌单": ("刪除歌單", "Delete Playlist"),
        "已关注": ("已關注", "Following"),
        "互相关注": ("互相關注", "Mutual"),
        "回关": ("回關", "Follow Back"),
        "汽": ("汽", "Q"),
        "抖音同步": ("抖音同步", "Douyin"),
        "暂无汽水关注": ("暫無汽水關注", "Not following anyone on Qipao yet"),
        "暂无抖音关注同步": ("暫無抖音關注同步", "No synced Douyin following"),
        "暂无关注": ("暫無關注", "No Following"),
        "暂无汽水粉丝": ("暫無汽水粉絲", "No Qipao followers yet"),
        "暂无抖音粉丝同步": ("暫無抖音粉絲同步", "No synced Douyin followers"),
        "暂无粉丝": ("暫無粉絲", "No Followers"),
        "已拉黑用户": ("已封鎖用戶", "Blocked User"),
        "已拉黑账号": ("已封鎖帳號", "Blocked Account"),
        "已拉黑音乐人": ("已封鎖音樂人", "Blocked Artist"),
        "拉黑该用户": ("封鎖此用戶", "Block User"),
        "解除拉黑": ("解除封鎖", "Unblock"),
        "解除拉黑该用户": ("解除封鎖此用戶", "Unblock User"),
        "复制用户主页分享链接": ("複製用戶主頁分享連結", "Copy Profile Link"),

        // Player, Transport, Audio Quality, DSP Effects, Queue & Chorus
        "播放": ("播放", "Play"),
        "暂停": ("暫停", "Pause"),
        "播放 / 暂停": ("播放 / 暫停", "Play / Pause"),
        "播放（空格键）": ("播放（空白鍵）", "Play (Space)"),
        "暂停（空格键）": ("暫停（空白鍵）", "Pause (Space)"),
        "上一首": ("上一首", "Previous"),
        "下一首": ("下一首", "Next"),
        "下一首播放": ("下一首播放", "Play Next"),
        "播放全部": ("播放全部", "Play All"),
        "随机播放": ("隨機播放", "Shuffle"),
        "开启随机播放": ("開啟隨機播放", "Enable Shuffle"),
        "关闭随机播放": ("關閉隨機播放", "Disable Shuffle"),
        "循环播放": ("循環播放", "Repeat"),
        "循环模式": ("循環模式", "Repeat Mode"),
        "顺序播放": ("順序播放", "Repeat Off"),
        "列表循环": ("列表循環", "Repeat All"),
        "单曲循环": ("單曲循環", "Repeat One"),
        "播完当前歌曲后暂停": ("播完目前歌曲後暫停", "Stop After Current Song"),
        "本首后停": ("本首後停", "Stop After Current"),
        "控制": ("控制", "Controls"),
        "音量": ("音量", "Volume"),
        "调节音量": ("調節音量", "Adjust Volume"),
        "静音": ("靜音", "Mute"),
        "取消静音": ("取消靜音", "Unmute"),
        "喜欢": ("喜歡", "Like"),
        "取消喜欢": ("取消喜歡", "Unlike"),
        "喜欢 / 取消喜欢当前歌曲": ("喜歡 / 取消喜歡目前歌曲", "Like / Unlike Current Song"),
        "不喜欢": ("不喜歡", "Dislike"),
        "不喜欢此歌曲": ("不喜歡此歌曲", "Not Interested in This Song"),
        "不喜欢此内容": ("不喜歡此內容", "Not Interested"),
        "标准音质": ("標準音質", "Standard"),
        "较高音质": ("較高音質", "High"),
        "极高音质": ("極高音質", "Extreme (HQ)"),
        "无损音质": ("無損音質", "Lossless FLAC"),
        "录音室音质": ("錄音室音質", "Hi-Res Master"),
        "全景声": ("全景聲", "Spatial Audio"),
        "标准": ("標準", "Std"),
        "较高": ("較高", "High"),
        "极高": ("極高", "HQ"),
        "无损": ("無損", "Lossless"),
        "录音室": ("錄音室", "Hi-Res"),
        "本地原盘": ("本機原盤", "Local"),
        "本地原盘音频": ("本機原盤音訊", "Local Audio File"),
        "音质选择": ("音質選擇", "Audio Quality"),
        "音质详情、倍速与音频输出设备": ("音質詳情、倍速與音訊輸出裝置", "Audio quality, playback speed & output device"),
        "查看音质详情、倍速与输出设备": ("查看音質詳情、倍速與輸出裝置", "Audio Quality, Speed & Output"),
        "原声关闭": ("原聲關閉", "Original (Off)"),
        "智能音效": ("智慧音效", "Smart EQ"),
        "空间环绕": ("空間環繞", "Spatial Hall"),
        "超重低音": ("超重低音", "Super Bass"),
        "清澈人声": ("清澈人聲", "Pure Vocal"),
        "黑胶复古": ("黑膠復古", "Warm Vinyl"),
        "音效": ("音效", "FX"),
        "智能": ("智慧", "Smart"),
        "环绕": ("環繞", "Spatial"),
        "重低音": ("重低音", "Bass"),
        "人声": ("人聲", "Vocal"),
        "黑胶": ("黑膠", "Vinyl"),
        "直通原盘无染回放": ("直通原盤無染回放", "Bit-transparent original sound"),
        "曲风自适应均衡与声场微调": ("曲風自適應均衡與聲場微調", "Genre-adaptive EQ & soundstage"),
        "沉浸式立体声厅堂混响": ("沉浸式立體聲廳堂殘響", "Immersive stereo concert hall"),
        "饱满下潜与鼓点弹性增强": ("飽滿下潛與鼓點彈性增強", "Deep low-end punch & sub-bass boost"),
        "突出主唱结像与呼吸细节": ("突出主唱結像與呼吸細節", "Crisp lead vocal presence & clarity"),
        "温暖模拟磁带与高频柔化": ("溫暖類比磁帶與高頻柔化", "Warm analog tape & smooth highs"),
        "汽水音效": ("汽水音效", "Sound Effects"),
        "汽水音效与副歌巡航": ("汽水音效與副歌巡航", "Audio Effects & Chorus Mode"),
        "副歌": ("副歌", "Chorus"),
        "跳至副歌": ("跳至副歌", "Chorus"),
        "跳至副歌高潮": ("跳至副歌高潮", "Jump to Chorus"),
        "跳至副歌高潮段落": ("跳至副歌高潮段落", "Jump to Song Chorus"),
        "副歌巡航": ("副歌巡航", "Chorus Cruise"),
        "副歌巡航模式": ("副歌巡航模式", "Chorus Highlight Mode"),
        "副歌巡航模式（抢先听高潮）": ("副歌巡航模式（搶先聽高潮）", "Chorus Mode (Play Highlights)"),
        "自动从每首歌的副歌起点播放，副歌结束后平滑切至下一首": ("自動從每首歌的副歌起點播放，副歌結束後平滑切至下一首", "Start each song at its chorus and advance smoothly when the chorus ends"),
        "倍速播放": ("倍速播放", "Playback Speed"),
        "倍速播放（保持原调）": ("倍速播放（保持原調）", "Playback Speed (Pitch Preserved)"),
        "重置 1.0x": ("重置 1.0x", "Reset 1.0x"),
        "0.75x（慢速细品）": ("0.75x（慢速細品）", "0.75x (Slow)"),
        "1.0x（原速）": ("1.0x（原速）", "1.0x (Normal)"),
        "1.25x（轻快）": ("1.25x（輕快）", "1.25x (Brisk)"),
        "1.5x（加速）": ("1.5x（加速）", "1.5x (Fast)"),
        "2.0x（倍速）": ("2.0x（倍速）", "2.0x (Double)"),
        "音频输出设备": ("音訊輸出裝置", "Audio Output Device"),
        "系统默认输出": ("系統預設輸出", "System Default Output"),
        "定时": ("定時", "Timer"),
        "睡眠定时": ("睡眠定時", "Sleep Timer"),
        "关闭定时": ("關閉定時", "Off"),
        "15 分钟后": ("15 分鐘後", "In 15 Minutes"),
        "30 分钟后": ("30 分鐘後", "In 30 Minutes"),
        "45 分钟后": ("45 分鐘後", "In 45 Minutes"),
        "60 分钟后": ("60 分鐘後", "In 60 Minutes"),
        "90 分钟后": ("90 分鐘後", "In 90 Minutes"),
        "播放队列": ("播放佇列", "Up Next Queue"),
        "接下来播放": ("接下來播放", "Playing Next"),
        "待播队列为空": ("待播佇列為空", "Queue Is Empty"),
        "从队列移除": ("從佇列移除", "Remove from Queue"),
        "暂未播放": ("暫未播放", "Not Playing"),
        "暂未播放歌曲": ("暫未播放歌曲", "Not Playing"),
        "点击下方电台开启汽水音乐": ("點擊下方電台開啟汽水音樂", "Pick a mode below to start listening"),
        "显示主窗口": ("顯示主視窗", "Show Main Window"),
        "收起": ("收起", "Collapse"),
        "收起播放页": ("收起播放頁", "Minimize Player"),
        "切换漫游模式": ("切換漫遊模式", "Switch Mode"),
        "切换漫游听歌模式": ("切換漫遊聽歌模式", "Switch Listening Mode"),
        "刷新漫游推荐歌曲": ("重新整理漫遊推薦歌曲", "Refresh Stream Recommendations"),
        "正在解析音频流…": ("正在解析音訊串流…", "Loading audio stream…"),
        "无法打开解密后的媒体流": ("無法打開解密後的媒體串流", "Unable to open decrypted audio stream"),

        // Track Rows, Multi-Select, Playlists, Share & Badges
        "全部": ("全部", "All"),
        "常用": ("常用", "Popular"),
        "单曲与视频": ("單曲與影片", "Songs & Videos"),
        "视频": ("影片", "Videos"),
        "视频音乐": ("影片音樂", "Music Video"),
        "AI 创作": ("AI 創作", "AI Music"),
        "AI 创作歌曲": ("AI 創作歌曲", "AI-Generated Song"),
        "原唱": ("原唱", "Original"),
        "VIP 专享": ("VIP 專享", "VIP Exclusive"),
        "会员 VIP": ("會員 VIP", "VIP Member"),
        "超级会员 SVIP": ("超級會員 SVIP", "SVIP Member"),
        "筛选歌曲或歌手": ("篩選歌曲或歌手", "Filter songs or artists"),
        "批量操作": ("批次操作", "Select"),
        "退出批量": ("結束選取", "Done"),
        "全选": ("全選", "Select All"),
        "取消全选": ("取消全選", "Deselect All"),
        "播放选中": ("播放所選", "Play Selected"),
        "添加到歌单": ("加入到歌單", "Add to Playlist"),
        "添加到「%@」": ("加入到「%@」", "Add to \"%@\""),
        "《%@》将同步加入该汽水云端歌单。": ("《%@》將同步加入該汽水雲端歌單。", "\"%@\" will be synced to this Qipao cloud playlist."),
        "收藏到汽水云端歌单": ("收藏到汽水雲端歌單", "Add to Cloud Playlist"),
        "批量下载": ("批次下載", "Download"),
        "下载到本地": ("下載到本機", "Download Offline"),
        "已下载": ("已下載", "Downloaded"),
        "已下载到本地": ("已下載到本機", "Downloaded Offline"),
        "所选歌曲均已下载": ("所選歌曲均已下載", "Selected songs are already downloaded"),
        "从歌单移除": ("從歌單移除", "Remove from Playlist"),
        "从历史播放移除": ("從歷史播放移除", "Remove from History"),
        "清空历史": ("清空紀錄", "Clear History"),
        "确定要清空全部历史播放记录吗？（将同步清理汽水音乐云端历史）": ("確定要清空全部歷史播放紀錄嗎？（將同步清理汽水音樂雲端紀錄）", "Clear all listening history on Mac and Qipao Cloud?"),
        "确定要执行此操作吗？": ("確定要執行此操作嗎？", "Are you sure?"),
        "移除此条记录": ("移除此筆紀錄", "Remove Item"),
        "导入": ("匯入", "Import"),
        "导入本地音乐": ("匯入本機音樂", "Import Local Music"),
        "导入本地音乐…": ("匯入本機音樂…", "Import Local Audio…"),
        "可将本地 FLAC / MP3 / M4A 音频文件直接拖入此处，或点击右上角导入。": ("可將本機 FLAC / MP3 / M4A 音訊檔案直接拖入此處，或點擊右上角匯入。", "Drag FLAC, MP3, or M4A audio files here, or click Import in the toolbar."),
        "包含汽水无损离线缓存与本机导入的音频文件（支持直接拖入音频文件）": ("包含汽水無損離線快取與本機匯入的音訊檔案（支援直接拖入音訊檔案）", "Offline Qipao downloads and imported local audio files (drag & drop supported)"),
        "选择要导入汽水音乐的本地音频文件（支持 FLAC / MP3 / M4A / WAV / AAC）": ("選擇要匯入汽水音樂的本機音訊檔案（支援 FLAC / MP3 / M4A / WAV / AAC）", "Choose local audio files to import (FLAC / MP3 / M4A / WAV / AAC)"),
        "暂无喜欢的音乐": ("暫無喜歡的音樂", "No Liked Songs Yet"),
        "暂无已下载或本地导入歌曲": ("暫無已下載或本機匯入歌曲", "No Offline or Local Songs Yet"),
        "暂无最近播放记录": ("暫無最近播放紀錄", "No Recent History"),
        "暂无播放记录": ("暫無播放紀錄", "No History"),
        "暂无歌曲": ("暫無歌曲", "No Songs"),
        "当前列表暂无歌曲。": ("目前列表暫無歌曲。", "This list has no songs yet."),
        "正在加载…": ("正在載入…", "Loading…"),
        "正在加载单曲…": ("正在載入單曲…", "Loading tracks…"),
        "正在加载专辑…": ("正在載入專輯…", "Loading albums…"),
        "正在加载个人资料…": ("正在載入個人資料…", "Loading profile…"),
        "加载中…": ("載入中…", "Loading…"),
        "加载更多": ("載入更多", "Load More"),
        "加载更多单曲": ("載入更多單曲", "Load More Songs"),
        "加载更多专辑": ("載入更多專輯", "Load More Albums"),
        "歌手电台": ("歌手電台", "Artist Radio"),
        "歌手页": ("歌手頁", "Artist"),
        "查看歌手详情": ("查看歌手詳情", "Go to Artist"),
        "开启相似歌曲漫游": ("開啟相似歌曲漫遊", "Start Song Radio"),
        "收藏歌单": ("收藏歌單", "Save Playlist"),
        "已收藏": ("已收藏", "Saved"),
        "收藏专辑": ("收藏專輯", "Save Album"),
        "分享": ("分享", "Share"),
        "复制分享口令": ("複製分享口令", "Copy Share Link"),
        "打开汽水分享口令 / 链接…": ("打開汽水分享口令 / 連結…", "Open Qipao Share Link…"),
        "打开汽水分享口令或链接": ("打開汽水分享口令或連結", "Open Qipao Share Link"),
        "粘贴来自汽水音乐或抖音的歌曲、歌单、专辑、歌手分享口令或短链（如 qishui.douyin.com/s/…），即可立即跳转或播放。": (
            "貼上來自汽水音樂或抖音的歌曲、歌單、專輯、歌手分享口令或短網址（如 qishui.douyin.com/s/…），即可立即跳轉或播放。",
            "Paste any song, playlist, album, or artist link from Qipao or Douyin (e.g. qishui.douyin.com/s/…) to open or play instantly."
        ),
        "粘贴分享口令或 https:// 链接…": ("貼上分享口令或 https:// 連結…", "Paste share text or https:// link…"),
        "正在解析…": ("正在解析…", "Opening…"),
        "立即打开": ("立即打開", "Open"),
        "立即播放": ("立即播放", "Play Now"),
        "忽略": ("忽略", "Ignore"),
        "检测到剪贴板中的汽水音乐分享链接": ("偵測到剪貼簿中的汽水音樂分享連結", "Qipao Share Link Detected"),
        "剪贴板中包含汽水音乐歌曲 ID（%@），是否立即播放？": ("剪貼簿中包含汽水音樂歌曲 ID（%@），是否立即播放？", "Found Qipao track ID (%@) on your clipboard. Play it now?"),
        "播放《%@》": ("播放《%@》", "Play \"%@\""),
        "查看高清封面": ("查看高畫質封面", "View HD Cover"),
        "歌曲封面": ("歌曲封面", "Track Cover"),
        "封面": ("封面", "Cover"),
        "复制封面图片": ("複製封面圖片", "Copy Cover Image"),
        "保存封面图片…": ("儲存封面圖片…", "Save Cover Image…"),

        // Lyrics, Desktop Lyrics & Menu Bar Lyrics
        "歌词": ("歌詞", "Lyrics"),
        "纯音乐，请欣赏": ("純音樂，請欣賞", "Instrumental — Enjoy the Music"),
        "此曲目为纯音乐，暂无歌词显示": ("此曲目為純音樂，暫無歌詞顯示", "Instrumental track — no lyrics to display"),
        "暂无歌词": ("暫無歌詞", "No Lyrics Available"),
        "当前歌曲暂无歌词": ("目前歌曲暫無歌詞", "No lyrics available for this song"),
        "当前歌曲暂未提供歌词": ("目前歌曲暫未提供歌詞", "No lyrics have been provided for this song yet"),
        "当前仅提供无时间轴纯文本歌词": ("目前僅提供無時間軸純文字歌詞", "Plain unsynced lyrics only"),
        "在线歌词加载已关闭": ("線上歌詞載入已關閉", "Online lyrics are disabled"),
        "正在加载歌词…": ("正在載入歌詞…", "Loading lyrics…"),
        "歌词解析失败": ("歌詞解析失敗", "Failed to parse lyrics"),
        "无法连接歌词服务，请稍后重试": ("無法連線歌詞服務，請稍後重試", "Unable to reach lyrics service"),
        "来自：%@": ("來自：%@", "Source: %@"),
        "译": ("譯", "TL"),
        "显示 / 隐藏双语歌词": ("顯示 / 隱藏雙語歌詞", "Show / Hide Translation"),
        "桌面歌词": ("桌面歌詞", "Desktop Lyrics"),
        "桌面词": ("桌面詞", "Desktop"),
        "状态栏词": ("狀態列詞", "Menu Bar"),
        "开启桌面歌词": ("開啟桌面歌詞", "Enable Desktop Lyrics"),
        "关闭桌面歌词": ("關閉桌面歌詞", "Close Desktop Lyrics"),
        "关闭桌面歌词（⌘⇧D）": ("關閉桌面歌詞（⌘⇧D）", "Close Desktop Lyrics (⌘⇧D)"),
        "开启 / 关闭桌面歌词": ("開啟 / 關閉桌面歌詞", "Toggle Desktop Lyrics"),
        "开启 / 关闭桌面歌词（⌘⇧D）": ("開啟 / 關閉桌面歌詞（⌘⇧D）", "Toggle Desktop Lyrics (⌘⇧D)"),
        "打开 / 关闭桌面歌词": ("打開 / 關閉桌面歌詞", "Toggle Desktop Lyrics"),
        "打开或关闭悬浮桌面歌词": ("打開或關閉懸浮桌面歌詞", "Show or hide floating desktop lyrics"),
        "锁定桌面歌词": ("鎖定桌面歌詞", "Lock Desktop Lyrics"),
        "解锁桌面歌词": ("解鎖桌面歌詞", "Unlock Desktop Lyrics"),
        "锁定 / 解锁桌面歌词": ("鎖定 / 解鎖桌面歌詞", "Lock / Unlock Desktop Lyrics"),
        "锁定桌面歌词（可通过 ⌘⌥L 或程序坞菜单解锁）": ("鎖定桌面歌詞（可透過 ⌘⌥L 或 Dock 選單解鎖）", "Lock Desktop Lyrics (Unlock via ⌘⌥L or Dock menu)"),
        "经典绯红": ("經典緋紅", "Crimson Glow"),
        "汽水薄荷": ("汽水薄荷", "Soda Mint"),
        "珍珠纯白": ("珍珠純白", "Pearl White"),
        "暖金琥珀": ("暖金琥珀", "Warm Amber"),
        "冰川天青": ("冰川天青", "Glacier Cyan"),
        "打开 / 关闭菜单栏歌词": ("打開 / 關閉選單列歌詞", "Toggle Menu Bar Lyrics"),
        "在顶部状态栏实时显示当前歌词（⌃⌥M）": ("在頂部狀態列即時顯示目前歌詞（⌃⌥M）", "Show live lyrics in the macOS Menu Bar (⌃⌥M)"),

        // Comments, Replies, Emoji Picker, Image Lightbox & Report
        "评论": ("評論", "Comments"),
        "歌曲评论": ("歌曲評論", "Song Comments"),
        "查看评论": ("查看評論", "View Comments"),
        "查看歌曲评论": ("查看歌曲評論", "View Song Comments"),
        "最热": ("最熱", "Top"),
        "最新": ("最新", "Newest"),
        "说点什么…": ("說點什麼…", "Add a comment…"),
        "正在加载评论…": ("正在載入評論…", "Loading comments…"),
        "正在加载回复…": ("正在載入回覆…", "Loading replies…"),
        "暂无评论，快来抢沙发吧": ("暫無評論，快來搶頭香吧", "No comments yet — be the first!"),
        "暂无更多回复": ("暫無更多回覆", "No more replies"),
        "加载更多回复": ("載入更多回覆", "Load More Replies"),
        "刚刚": ("剛剛", "Just now"),
        "展开": ("展開", "More"),
        "回复": ("回覆", "Reply"),
        "取消回复": ("取消回覆", "Cancel Reply"),
        "删除": ("刪除", "Delete"),
        "删除评论": ("刪除評論", "Delete Comment"),
        "点赞": ("按讚", "Like"),
        "取消点赞": ("取消按讚", "Unlike"),
        "复制评论": ("複製評論", "Copy Comment"),
        "查看评论配图": ("查看評論配圖", "View Attached Photo"),
        "查看被提及用户主页": ("查看被提及用戶主頁", "View Mentioned User"),
        "发送评论": ("發送評論", "Send Comment"),
        "选择表情": ("選擇表情", "Choose Emoji"),
        "搜索表情（如：尴尬流汗、无语流汗、星星眼）": ("搜尋表情（如：尷尬流汗、無語流汗、星星眼）", "Search emojis…"),
        "添加评论图片（右键可从剪贴板粘贴图片）": ("新增評論圖片（右鍵可從剪貼簿貼上圖片或直接拖入）", "Attach image (right-click to paste or drag & drop)"),
        "从文件选择图片…": ("從檔案選擇圖片…", "Choose Image File…"),
        "粘贴剪贴板图片": ("貼上剪貼簿圖片", "Paste Image from Clipboard"),
        "剪贴板中未检测到图片": ("剪貼簿中未偵測到圖片", "No image found on clipboard"),
        "选择评论配图": ("選擇評論配圖", "Select Comment Image"),
        "添加": ("加入", "Add"),
        "点击查看大图": ("點擊查看大圖", "Click to enlarge"),
        "查看大图": ("查看大圖", "View Full Image"),
        "复制图片": ("複製圖片", "Copy Image"),
        "复制图片到剪贴板": ("複製圖片到剪貼簿", "Copy Image to Clipboard"),
        "复制": ("複製", "Copy"),
        "已复制": ("已複製", "Copied"),
        "保存": ("儲存", "Save"),
        "保存图片": ("儲存圖片", "Save Image"),
        "保存图片…": ("儲存圖片…", "Save Image…"),
        "汽水音乐图片": ("汽水音樂圖片", "Qipao-Image"),
        "保存原图到本地": ("儲存原圖到本機", "Save Original Image"),
        "正在加载原图…": ("正在載入原圖…", "Loading full image…"),
        "关闭预览": ("關閉預覽", "Close Preview"),
        "关闭预览（Esc）": ("關閉預覽（Esc）", "Close Preview (Esc)"),
        "放大": ("放大", "Zoom In"),
        "缩小": ("縮小", "Zoom Out"),
        "重置缩放与旋转": ("重置縮放與旋轉", "Reset Zoom & Rotation"),
        "顺时针旋转 90°": ("順時針旋轉 90°", "Rotate 90° Clockwise"),
        "举报评论": ("檢舉評論", "Report Comment"),
        "举报评论…": ("檢舉評論…", "Report Comment…"),
        "垃圾广告或刷屏营销": ("垃圾廣告或洗版行銷", "Spam or advertising"),
        "人身攻击或不友善言论": ("人身攻擊或不友善言論", "Harassment or unfriendly speech"),
        "低俗色情或违法违规内容": ("低俗色情或違法違規內容", "Inappropriate or unlawful content"),
        "与本首歌曲无关的灌水内容": ("與本首歌曲無關的灌水內容", "Off-topic spam"),
        "选填：补充举报说明…": ("選填：補充檢舉說明…", "Optional note…"),
        "提交举报": ("提交檢舉", "Submit Report"),
        "图片上传失败，请检查网络后重试": ("圖片上傳失敗，請檢查網路後重試", "Image upload failed. Please check your connection."),

        // Settings, Shortcuts, Privacy, Storage, Lyrics Settings & About
        "完成": ("完成", "Done"),
        "取消": ("取消", "Cancel"),
        "重试": ("重試", "Retry"),
        "选择": ("選擇", "Choose"),
        "恢复默认": ("恢復預設", "Restore Defaults"),
        "恢复默认设置…": ("恢復預設設定…", "Restore Defaults…"),
        "恢复默认设置？": ("恢復預設設定？", "Restore Default Settings?"),
        "在线播放音质、歌词时间偏移与桌面歌词外观将恢复为初始设置。": ("線上播放音質、歌詞時間偏移與桌面歌詞外觀將恢復為初始設定。", "Streaming quality, lyric timing offset, and desktop lyrics appearance will be reset."),
        "播放音质与桌面歌词": ("播放音質與桌面歌詞", "Audio Quality & Desktop Lyrics"),
        "在线播放音质": ("線上播放音質", "Streaming Audio Quality"),
        "原生 CENC 实时解密 AAC / 无损 FLAC / 录音室音质": ("原生 CENC 即時解密 AAC / 無損 FLAC / 錄音室音質", "Native CENC decryption for AAC, Lossless FLAC & Hi-Res Master"),
        "无限漫游续播": ("無限漫遊續播", "Infinite Autoplay"),
        "歌单或队列播放完毕后，自动根据你的听歌口味续播相似好歌": ("歌單或佇列播放完畢後，自動根據你的聽歌口味續播相似好歌", "Automatically continue with similar tracks when your queue ends"),
        "置顶显示逐字卡拉 OK 歌词，支持全屏空间（⌘⇧D）": ("置頂顯示逐字卡拉 OK 歌詞，支援全螢幕空間（⌘⇧D）", "Always-on-top karaoke lyrics across all Spaces & full-screen apps (⌘⇧D)"),
        "开启鼠标点击穿透，避免遮挡桌面操作（⌘⌥L）": ("開啟滑鼠點擊穿透，避免遮擋桌面操作（⌘⌥L）", "Enable click-through so floating lyrics never block your cursor (⌘⌥L)"),
        "菜单栏歌词与全局快捷键": ("選單列歌詞與全域快捷鍵", "Menu Bar Lyrics & Global Shortcuts"),
        "显示菜单栏迷你播放器": ("顯示選單列迷你播放器", "Show Menu Bar Mini Player"),
        "在 macOS 顶部状态栏常驻汽水音乐快捷控制弹窗": ("在 macOS 頂部狀態列常駐汽水音樂快捷控制視窗", "Keep a quick mini-player popover in the macOS Menu Bar"),
        "状态栏实时显示当前歌词": ("狀態列即時顯示目前歌詞", "Live Lyrics in Menu Bar"),
        "播放时在顶部状态栏实时跟随当前演唱句，零后台空转开销（⌃⌥M）": ("播放時在頂部狀態列即時跟隨目前演唱句，零背景空轉開銷（⌃⌥M）", "Display the active sung line directly in the Menu Bar with zero idle CPU (⌃⌥M)"),
        "无歌词或暂停时显示歌名与歌手": ("無歌詞或暫停時顯示歌名與歌手", "Show Song & Artist When Paused"),
        "在状态栏图标旁同步显示正在播放的歌曲与歌手名称": ("在狀態列圖示旁同步顯示正在播放的歌曲與歌手名稱", "Display track title and artist beside the Menu Bar icon when lyrics aren't active"),
        "启用全局媒体快捷键": ("啟用全域媒體快捷鍵", "Enable Global Media Shortcuts"),
        "后台工作时也可一键切歌、红心喜欢、切换桌面歌词与状态栏歌词": ("背景工作時也可一鍵切歌、紅心喜歡、切換桌面歌詞與狀態列歌詞", "Control playback, like songs, and toggle lyrics from any app"),
        "自定义全局快捷键": ("自訂全域快捷鍵", "Customize Global Shortcuts"),
        "录制并修改播放、切歌、喜欢、副歌、桌面词与状态栏词组合键": ("錄製並修改播放、切歌、喜歡、副歌、桌面詞與狀態列詞組合鍵", "Record custom key combinations for transport, like, chorus & lyrics"),
        "全局快捷键": ("全域快捷鍵", "Global Shortcuts"),
        "系统级全局快捷键": ("系統級全域快捷鍵", "System-Wide Global Shortcuts"),
        "全局快捷键在后台工作或全屏使用其他应用时均可触发，无需切回主窗口。": ("全域快捷鍵在背景工作或全螢幕使用其他應用時均可觸發，無需切回主視窗。", "Global shortcuts work across all apps and full-screen spaces without switching windows."),
        "正在录制…": ("正在錄製…", "Recording…"),
        "请按下包含 ⌘ / ⌥ / ⌃ 的新组合键（Esc 取消）": ("請按下包含 ⌘ / ⌥ / ⌃ 的新組合鍵（Esc 取消）", "Press a new shortcut with ⌘, ⌥, or ⌃ (Esc to cancel)"),
        "恢复默认快捷键": ("恢復預設快捷鍵", "Reset Default Shortcuts"),
        "隐私与黑名单": ("隱私與黑名單", "Privacy & Blocked"),
        "账号隐私设置与黑名单管理": ("帳號隱私設定與黑名單管理", "Privacy Controls & Blocked Accounts"),
        "管理关注列表、我喜欢的音乐、听歌排行可见性，抖音同步及已拉黑账号": ("管理關注列表、我喜歡的音樂、聽歌排行可見性，抖音同步及已封鎖帳號", "Manage profile visibility, Douyin sync, and blocked accounts"),
        "个人主页与听歌隐私": ("個人主頁與聽歌隱私", "Profile & Listening Privacy"),
        "公开「我喜欢的音乐」": ("公開「我喜歡的音樂」", "Public \"Liked Songs\""),
        "允许其他用户在你的个人主页浏览你红心收藏的歌曲": ("允許其他用戶在你的個人主頁瀏覽你紅心收藏的歌曲", "Allow visitors to view your liked tracks on your profile"),
        "公开我的听歌排行": ("公開我的聽歌排行", "Public Top Played Ranking"),
        "在个人主页展示常听歌曲排行与音乐品味标签": ("在個人主頁展示常聽歌曲排行與音樂品味標籤", "Show your most-played chart and taste tags on your profile"),
        "公开我的关注与粉丝列表": ("公開我的關注與粉絲列表", "Public Following & Followers"),
        "关闭后，其他用户访问你的主页将无法查看你的关注与粉丝": ("關閉後，其他用戶造訪你的主頁將無法查看你的關注與粉絲", "When off, others cannot browse your following or followers lists"),
        "抖音音乐与视频同步": ("抖音音樂與影片同步", "Douyin Music & Video Sync"),
        "同步你在抖音收藏与点赞的音乐视频到汽水音乐": ("同步你在抖音收藏與按讚的音樂影片到汽水音樂", "Sync favorited and liked music videos from Douyin to Qipao"),
        "当前黑名单为空。可在歌曲评论右键菜单或用户主页拉黑打扰账号。": ("目前黑名單為空。可在歌曲評論右鍵選單或用戶主頁封鎖打擾帳號。", "No blocked accounts. Right-click a comment or profile to block unwanted users."),
        "存储与离线管理": ("儲存與離線管理", "Storage & Offline"),
        "存储空间": ("儲存空間", "Storage"),
        "离线状态下可直接无损播放": ("離線狀態下可直接無損播放", "Play lossless files directly without internet"),
        "缓存与存储空间": ("快取與儲存空間", "Cache & Disk Usage"),
        "管理试听缓存、封面缓存与离线下载文件": ("管理試聽快取、封面快取與離線下載檔案", "Manage streaming cache, artwork cache & offline downloads"),
        "总占用空间": ("總佔用空間", "Total Used by Qipao"),
        "在线试听缓存": ("線上試聽快取", "Streaming Audio Cache"),
        "已解密的临时 AAC / FLAC 音频流缓存": ("已解密的臨時 AAC / FLAC 音訊串流快取", "Temporary decrypted AAC / FLAC playback cache"),
        "清除试听缓存": ("清除試聽快取", "Clear Stream Cache"),
        "清除在线试听缓存？": ("清除線上試聽快取？", "Clear Streaming Cache?"),
        "临时解密的在线播放音频缓存将被清理，已下载的离线歌曲不受影响。": ("臨時解密的線上播放音訊快取將被清理，已下載的離線歌曲不受影響。", "Temporary cached streams will be removed. Offline downloads are kept."),
        "专辑封面与头像缓存": ("專輯封面與頭像快取", "Artwork & Avatar Cache"),
        "清理后将在下次浏览时自动从 CDN 重新获取": ("清理後將在下次瀏覽時自動從 CDN 重新取得", "Covers and avatars will reload automatically from CDN as needed"),
        "清除图片缓存": ("清除圖片快取", "Clear Image Cache"),
        "清除封面与头像缓存？": ("清除封面與頭像快取？", "Clear Artwork & Avatar Cache?"),
        "专辑、歌单与歌手封面将在下次浏览时自动从汽水音乐服务器重新加载。": ("專輯、歌單與歌手封面將在下次瀏覽時自動從汽水音樂伺服器重新載入。", "Album, playlist, and artist artwork will be re-downloaded when viewed."),
        "已下载歌曲": ("已下載歌曲", "Downloaded Songs"),
        "已下载离线歌曲": ("已下載離線歌曲", "Offline Songs"),
        "持久保存在磁盘中，支持无网络离线播放": ("持久儲存在磁碟中，支援無網路離線播放", "Stored permanently on disk for offline playback"),
        "删除下载歌曲": ("刪除下載歌曲", "Delete Downloads"),
        "删除已下载歌曲？": ("刪除已下載歌曲？", "Delete All Offline Downloads?"),
        "已保存在本机的离线歌曲文件将被删除，但仍保留在「我喜欢的音乐」和「歌单」中。": ("已儲存在本機的離線歌曲檔案將被刪除，但仍保留在「我喜歡的音樂」和「歌單」中。", "Local audio files will be deleted from disk, while your cloud playlists and Liked Songs remain intact."),
        "本地资料库索引": ("本機資料庫索引", "Local Library Database"),
        "红心歌曲、播放历史与本地歌单数据库": ("紅心歌曲、播放紀錄與本機歌單資料庫", "SQLite index for favorites, history & local playlists"),
        "歌词设置": ("歌詞設定", "Lyrics Settings"),
        "歌词源与时间轴微调": ("歌詞源與時間軸微調", "Lyric Sources & Timing Offset"),
        "汽水逐字 KRC · AMLL · 网易云音乐 · QQ 音乐 · LRCLIB": ("汽水逐字 KRC · AMLL · 網易雲音樂 · QQ 音樂 · LRCLIB", "Qipao Word-Synced KRC · AMLL · NetEase · QQ Music · LRCLIB"),
        "汽水逐字 KRC · LRCLIB · AMLL · 网易云 · QQ 音乐": ("汽水逐字 KRC · LRCLIB · AMLL · 網易雲 · QQ 音樂", "Qipao KRC · LRCLIB · AMLL · NetEase · QQ Music"),
        "歌词数据源": ("歌詞資料來源", "Lyric Source"),
        "允许在线获取歌词": ("允許線上取得歌詞", "Fetch Online Lyrics"),
        "自动（优先汽水音乐逐字 KRC）": ("自動（優先汽水音樂逐字 KRC）", "Automatic (Prefer Qipao KRC)"),
        "网易云音乐（YRC）": ("網易雲音樂（YRC）", "NetEase Cloud Music (YRC)"),
        "QQ 音乐（QRC）": ("QQ 音樂（QRC）", "QQ Music (QRC)"),
        "「自动」模式优先使用汽水音乐官方逐字 KRC 歌词与双语翻译（`track_v2`），缺失时自动匹配 AMLL TTML、网易云 YRC、QQ 音乐 QRC 与 LRCLIB。": (
            "「自動」模式優先使用汽水音樂官方逐字 KRC 歌詞與雙語翻譯（`track_v2`），缺失時自動比對 AMLL TTML、網易雲 YRC、QQ 音樂 QRC 與 LRCLIB。",
            "Automatic mode prioritizes official Qipao word-by-word KRC lyrics and bilingual translations, falling back to AMLL TTML, NetEase YRC, QQ Music QRC, and LRCLIB."
        ),
        "显示与时间偏移": ("顯示與時間偏移", "Display & Timing Offset"),
        "无时间轴时显示纯文本歌词": ("無時間軸時顯示純文字歌詞", "Show Plain Unsynced Lyrics"),
        "歌词时间轴偏移": ("歌詞時間軸偏移", "Lyric Timing Offset"),
        "%+.1f 秒": ("%+.1f 秒", "%+.1f s"),
        "关于": ("關於", "About"),
        "关于汽水音乐": ("關於汽水音樂", "About Qipao"),
        "关于汽水音乐 macOS 版": ("關於汽水音樂 macOS 版", "About Qipao for macOS"),
        "版本信息、原生架构说明与开源许可协议": ("版本資訊、原生架構說明與開源授權條款", "Version details, native architecture & open-source licenses"),
        "软件版本": ("軟體版本", "Version"),
        "构建编号": ("建置編號", "Build"),
        "开发者": ("開發者", "Developer"),
        "原生技术架构": ("原生技術架構", "Native Architecture"),
        "实时 CENC 原生无损音频管线": ("即時 CENC 原生無損音訊管線", "Real-Time Native CENC Lossless Pipeline"),
        "实时生效中": ("即時生效中", "Active"),
        "已开启": ("已開啟", "Enabled"),
        "已关闭": ("已關閉", "Off"),
        "macOS 原生 Swift 6 客户端 · Liquid Glass 设计系统": ("macOS 原生 Swift 6 用戶端 · Liquid Glass 設計系統", "Native macOS Swift 6 Client · Liquid Glass Design"),
        "气泡音 macOS 原生客户端（Liquid Glass 设计系统）": ("氣泡音 macOS 原生用戶端（Liquid Glass 設計系統）", "Qipao Native macOS Client (Liquid Glass)"),
        "汽水音乐 macOS 原生客户端（Liquid Glass 设计系统）": ("汽水音樂 macOS 原生用戶端（Liquid Glass 設計系統）", "Qipao Native macOS Client (Liquid Glass)"),
        "QipaoCore Swift 6 + CENC 音频引擎": ("QipaoCore Swift 6 + CENC 音訊引擎", "QipaoCore Swift 6 + CENC Audio Engine"),
        "SQLite3 本地资料库": ("SQLite3 本機資料庫", "SQLite3 Local Library"),
        "开源组件与许可": ("開源組件與授權", "Open-Source Acknowledgements"),
        "基于 Swift 6 与 AppKit / SwiftUI 原生打造，融合 Liquid Glass 流体视觉体系、C++ `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全签名桥接、`Spade` 密钥解码以及基于 `CommonCrypto` 的内存级 ISO-BMFF `cenc` AES-128-CTR 实时解密引擎，无需外部进程即可流畅播放 256 kbps AAC、无损 FLAC 与录音室母带音源。": (
            "基於 Swift 6 與 AppKit / SwiftUI 原生打造，融合 Liquid Glass 流體視覺體系、C++ `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全簽章橋接、`Spade` 金鑰解碼以及基於 `CommonCrypto` 的記憶體級 ISO-BMFF `cenc` AES-128-CTR 即時解密引擎，無需外部程序即可流暢播放 256 kbps AAC、無損 FLAC 與錄音室母帶音源。",
            "Built natively with Swift 6, AppKit & SwiftUI featuring Liquid Glass aesthetics, C++ libMetaSecML.dylib (X-Helios / X-Medusa) request signing, Spade key unwrapping, and zero-copy CommonCrypto ISO-BMFF cenc AES-128-CTR decryption for 256 kbps AAC, Lossless FLAC, and Hi-Res Master streams."
        ),
        "发现新版本": ("發現新版本", "Update Available"),
        "已是最新版本": ("已是最新版本", "Up to Date"),
        "检查更新失败": ("檢查更新失敗", "Update Check Failed"),
        "当前版本 %@ 已是最新。": ("目前版本 %@ 已是最新。", "Version %@ is currently the newest version available."),
        "当前版本 %@，最新版本 %@。可前往发布页查看更新详情。": ("目前版本 %@，最新版本 %@。可前往發佈頁查看更新詳情。", "You have %@, and %@ is available on the releases page."),
        "暂无已发布的更新版本。": ("暫無已發佈的更新版本。", "No published releases yet."),
        "版本发布信息不完整。": ("版本發佈資訊不完整。", "Release metadata is incomplete."),
        "前往发布页": ("前往發佈頁", "View Release"),
        "稍后再说": ("稍後再說", "Later"),

        // QR Login & Session Errors
        "正在获取登录二维码…": ("正在取得登入 QR Code…", "Generating login QR code…"),
        "使用汽水音乐或抖音扫码登录": ("使用汽水音樂或抖音掃碼登入", "Scan with Qipao or Douyin to sign in"),
        "已扫码，请在手机上确认登录": ("已掃碼，請在手機上確認登入", "Scanned — confirm sign-in on your phone"),
        "请在手机上点击确认登录": ("請在手機上點擊確認登入", "Tap Confirm on your phone"),
        "扫码成功": ("掃碼成功", "QR Code Scanned"),
        "请在浏览器中完成账号安全验证": ("請在瀏覽器中完成帳號安全驗證", "Complete security verification in your browser"),
        "需要完成安全验证": ("需要完成安全驗證", "Security Verification Required"),
        "打开浏览器验证": ("打開瀏覽器驗證", "Verify in Browser"),
        "正在登录…": ("正在登入…", "Signing in…"),
        "正在同步个人音乐资料库…": ("正在同步個人音樂資料庫…", "Syncing your music library…"),
        "正在同步汽水音乐资料库…": ("正在同步汽水音樂資料庫…", "Syncing Qipao library…"),
        "二维码已过期，点击重新获取": ("QR Code 已過期，點擊重新取得", "QR code expired — click to refresh"),
        "二维码加载失败，请重试": ("QR Code 載入失敗，請重試", "Failed to load QR code — please retry"),
        "刷新二维码": ("重新整理 QR Code", "Refresh QR Code"),
        "刷新二维码（⌘R）": ("重新整理 QR Code（⌘R）", "Refresh QR Code (⌘R)"),
        "刷新中…": ("重新整理中…", "Refreshing…"),
        "手机端已确认，但未获取到登录凭证，请刷新二维码重试": ("手機端已確認，但未取得登入憑證，請重新整理 QR Code 重試", "Confirmed on phone, but session cookies were missing. Please refresh the QR code."),
        "汽水二维码会话已过期，请重新生成二维码": ("汽水 QR Code 工作階段已過期，請重新產生 QR Code", "QR login session expired. Please generate a new QR code."),
        "汽水音乐登录已过期，请重新扫码登录": ("汽水音樂登入已過期，請重新掃碼登入", "Session expired — please scan to sign in again"),
        "登录状态已过期，请重新扫码登录": ("登入狀態已過期，請重新掃碼登入", "Session expired — please sign in again"),
        "登录状态无效或已过期，请重新扫码登录": ("登入狀態無效或已過期，請重新掃碼登入", "Session invalid or expired — please sign in again"),
        "需要完成安全验证，请稍后重试": ("需要完成安全驗證，請稍後重試", "Security verification required, please try again"),
        "服务器返回数据为空": ("伺服器回傳資料為空", "Empty response from server"),
        "请求签名组件不可用，请重新安装应用后重试": ("請求簽章元件不可用，請重新安裝應用程式後重試", "Request signing component unavailable. Please reinstall the app and try again."),
        "当前歌曲暂无可播放音源": ("目前歌曲暫無可播放音源", "No playable audio stream available for this track"),
        "无法加载汽水音乐数据，请检查网络连接": ("無法載入汽水音樂資料，請檢查網路連線", "Unable to load Qipao data. Check your internet connection."),
        "验证请求无法解析": ("驗證請求無法解析", "Malformed verification request"),
        "验证请求目标不受支持": ("驗證請求目標不受支援", "Unsupported verification target"),
        "验证请求超时": ("驗證請求逾時", "Verification request timed out"),

        // Static Toasts
        "已加入我喜欢的音乐": ("已加入我喜歡的音樂", "Added to Liked Songs"),
        "已取消喜欢": ("已取消喜歡", "Removed from Liked Songs"),
        "已开启菜单栏歌词": ("已開啟選單列歌詞", "Menu Bar lyrics enabled"),
        "已关闭菜单栏歌词": ("已關閉選單列歌詞", "Menu Bar lyrics disabled"),
        "已复制评论内容": ("已複製評論內容", "Comment copied"),
        "已提交举报，感谢你维护社区环境": ("已提交檢舉，感謝你維護社群環境", "Report submitted — thank you"),
        "评论发布失败，请稍后重试": ("評論發佈失敗，請稍後重試", "Failed to post comment, please try again"),
        "评论已发布": ("評論已發佈", "Comment posted"),
        "评论已删除": ("評論已刪除", "Comment deleted"),
        "删除失败，请稍后重试": ("刪除失敗，請稍後重試", "Delete failed, please try again"),
        "已为你换一批漫游推荐": ("已為你換一批漫遊推薦", "Refreshed stream recommendations"),
        "暂无可用电台曲目": ("暫無可用電台曲目", "No radio tracks available"),
        "已切换回个性推荐漫游": ("已切換回個性推薦漫遊", "Switched back to For You stream"),
        "已为你开启熟悉模式": ("已為你開啟熟悉模式", "Switched to Familiar Mode"),
        "已为你开启新鲜模式": ("已為你開啟新鮮模式", "Switched to Fresh Discovery"),
        "已从历史播放移除": ("已從歷史播放移除", "Removed from history"),
        "已清空历史播放记录": ("已清空歷史播放紀錄", "Listening history cleared"),
        "本地音频文件不支持生成云端分享链接": ("本機音訊檔案不支援產生雲端分享連結", "Local files cannot generate cloud share links"),
        "已复制汽水音乐分享口令到剪贴板": ("已複製汽水音樂分享口令到剪貼簿", "Share link copied to clipboard"),
        "未能识别有效的汽水音乐分享链接": ("未能識別有效的汽水音樂分享連結", "Unrecognized Qipao share link"),
        "正在解析分享歌曲…": ("正在解析分享歌曲…", "Resolving shared song…"),
        "无法解析该分享口令或链接": ("無法解析該分享口令或連結", "Could not resolve share link"),
        "已收藏歌单": ("已收藏歌單", "Playlist saved"),
        "已取消收藏歌单": ("已取消收藏歌單", "Playlist removed from saved"),
        "已收藏专辑": ("已收藏專輯", "Album saved"),
        "已取消收藏专辑": ("已取消收藏專輯", "Album removed from saved"),
        "歌单资料已更新": ("歌單資料已更新", "Playlist updated"),
        "批量添加失败，请稍后重试": ("批次加入失敗，請稍後重試", "Batch add failed, please try again"),
        "操作失败，请稍后重试": ("操作失敗，請稍後重試", "Action failed, please try again"),
        "添加失败，请稍后重试": ("加入失敗，請稍後重試", "Failed to add song, please try again"),
        "移除失败，请稍后重试": ("移除失敗，請稍後重試", "Failed to remove song, please try again"),
        "已删除歌单": ("已刪除歌單", "Playlist deleted"),
        "已标记为不喜欢，将减少此类推荐": ("已標記為不喜歡，將減少此類推薦", "Marked as Not Interested"),
        "已恢复默认全局快捷键": ("已恢復預設全域快捷鍵", "Default global shortcuts restored"),
        "隐私设置已同步至云端": ("隱私設定已同步至雲端", "Privacy settings synced to cloud"),
        "保存隐私设置失败，请稍后重试": ("儲存隱私設定失敗，請稍後重試", "Failed to save privacy settings"),

        // Window Menus (`DesktopCommands.swift`) & Mini Player
        "设置…": ("設定…", "Settings…"),
        "通用": ("一般", "General"),
        "播放与歌词": ("播放與歌詞", "Playback & Lyrics"),
        "快捷键": ("快捷鍵", "Shortcuts"),
        "隐私": ("隱私", "Privacy"),
        "存储": ("儲存", "Storage"),
        "菜单栏控制": ("選單列控制", "Menu Bar"),
        "音频与播放": ("音訊與播放", "Audio & Playback"),
        "桌面悬浮歌词": ("桌面懸浮歌詞", "Desktop Lyrics"),
        "歌词数据源与同步": ("歌詞資料來源與同步", "Lyric Source & Sync"),
        "缓存与离线空间": ("快取與離線空間", "Cache & Offline Storage"),
        "全局控制": ("全域控制", "Global Control"),
        "迷你播放器": ("迷你播放器", "Mini Player"),
        "播放进度": ("播放進度", "Playback Progress"),

        // QipaoLyrics Engine Keys (`Packages/QipaoLyrics/Sources/QipaoLyrics/Seam/L10n.swift`)
        "自定义": ("自訂", "Custom"),
        "关闭": ("關閉", "Off"),
        "替换": ("替換", "Replace"),
        "、": ("、", ", "),
        "罗马音：%@": ("羅馬音：%@", "Romanization: %@"),
        "翻译：%@": ("翻譯：%@", "Translation: %@"),
        "正在查看此行": ("正在查看此行", "Viewing this line"),
        "正在播放，正在查看此行": ("正在播放，正在查看此行", "Now playing, viewing this line"),
        "歌词交互已在设置中关闭": ("歌詞互動已在設定中關閉", "Lyric interaction is turned off"),
        "长按分享此句歌词": ("長按分享此句歌詞", "Long-press to share this lyric line"),
        "%ld / %ld 字": ("%ld / %ld 字", "%ld / %ld chars"),
        "所选歌词超过 %ld 字上限，无法分享。": ("所選歌詞超過 %ld 字上限，無法分享。", "Selected lyrics exceed the %ld-character limit."),
        "歌词摘录：%@": ("歌詞摘錄：%@", "Lyrics excerpt: %@"),
        "歌词摘录 · %@": ("歌詞摘錄 · %@", "Lyrics · %@"),
        "未选择歌词": ("未選擇歌詞", "No lyrics selected"),
        "要替换之前选择的歌词吗？": ("要替換之前選擇的歌詞嗎？", "Replace previously selected lyrics?"),
        "点击任意一行歌词进行分享": ("點擊任意一行歌詞進行分享", "Click any lyric line to share"),
        "已选择 %ld 行歌词": ("已選擇 %ld 行歌詞", "%ld lyric lines selected"),
        "分享歌词": ("分享歌詞", "Share Lyrics"),
        "点击跳转到此句": ("點擊跳轉到此句", "Click to jump to this line"),
        "点击跳转到此句；长按分享歌词": ("點擊跳轉到此句；長按分享歌詞", "Click to seek; long-press to share"),
        "正在播放": ("正在播放", "Now Playing"),
        "粗体": ("粗體", "Bold"),
        "特粗": ("特粗", "Heavy"),
        "细体": ("細體", "Light"),
        "中等": ("中等", "Medium"),
        "常规": ("常規", "Regular"),
        "半粗": ("半粗", "Semibold"),
        "显示全部翻译": ("顯示全部翻譯", "Show All Translations"),
        "仅当前句显示翻译": ("僅目前句顯示翻譯", "Active Line Only"),
        "自动（含 LRC 间奏估算）": ("自動（含 LRC 間奏估算）", "Automatic (with LRC Interlude)"),
        "优先使用逐字精准时间戳，并对普通 LRC 歌词智能估算间奏。": ("優先使用逐字精準時間戳記，並對一般 LRC 歌詞智慧估算間奏。", "Uses word-synced timestamps and estimates instrumental interludes for line-synced LRC."),
        "隐藏前奏与间奏圆点动画。": ("隱藏前奏與間奏圓點動畫。", "Hide intro and instrumental interlude dots."),
        "仅精准时间轴": ("僅精準時間軸", "Exact Timestamps Only"),
        "仅根据逐字音节结束时间显示器乐间奏。": ("僅根據逐字音節結束時間顯示器樂間奏。", "Only show interludes from exact syllable end timestamps."),
        "逐字上浮": ("逐字上浮", "Per-Character Lift"),
        "逐词上浮": ("逐詞上浮", "Per-Word Lift"),
        "按字检测长音": ("按字偵測長音", "Per-Character Sustain"),
        "按词检测长音": ("按詞偵測長音", "Per-Word Sustain"),
        "采用原生流体排版、透明度与逐行弹簧跟随曲线。": ("採用原生流體排版、透明度與逐行彈簧跟隨曲線。", "Fluid typography, opacity hierarchy, and spring line-following curves."),
        "使用自定义排版、焦点与弹簧参数。": ("使用自訂排版、焦點與彈簧參數。", "Use custom typography, focus, and spring parameters."),

        // Chorus Mode, 30s Hook Audition, MV Feed, Weekly Leaderboard, Artist Milestones, Listen Together & Lyric Poster Studio
        "汽水好友": ("汽水好友", "Qipao Friend"),
        "副歌巡航中": ("副歌巡航中", "Chorus On"),
        "立即跳至副歌": ("立即跳至副歌", "Jump to Chorus"),
        "跳至当前歌曲副歌": ("跳至目前歌曲副歌", "Jump to Current Chorus"),
        "开启或关闭副歌巡航模式（右键仅跳至当前副歌）": ("開啟或關閉副歌巡航模式（右鍵僅跳至目前副歌）", "Toggle Chorus Mode (Right-click to jump once)"),
        "已开启副歌巡航模式 — 自动连播每首歌高潮段落": ("已開啟副歌巡航模式 — 自動連播每首歌高潮段落", "Chorus Mode enabled — playing highlights across tracks"),
        "已关闭副歌巡航，恢复完整歌曲播放": ("已關閉副歌巡航，恢復完整歌曲播放", "Chorus Mode off — playing full songs"),
        "试听 30 秒副歌高潮": ("試聽 30 秒副歌高潮", "Preview 30s Chorus"),
        "停止副歌试听": ("停止副歌試聽", "Stop 30s Preview"),
        "音乐视频与 MV": ("音樂影片與 MV", "Music Videos & MVs"),
        "切换为封面模式": ("切換為封面模式", "Switch to Cover Art"),
        "切换为视频画面": ("切換為影片畫面", "Switch to Video"),
        "换一批视频": ("換一批影片", "Refresh Videos"),
        "已为你换一批音乐视频推荐": ("已為你換一批音樂影片推薦", "Refreshed music video picks"),
        "本周听歌": ("本週聽歌", "This Week"),
        "好友周榜排名": ("好友週榜排名", "Weekly Rank"),
        "周榜获赞": ("週榜獲讚", "Weekly Likes"),
        "常听上榜歌曲": ("常聽上榜歌曲", "Ranked Tracks"),
        "最常听歌手": ("最常聽歌手", "Most Played Artists"),
        "好友听歌周榜": ("好友聽歌週榜", "Friend Weekly Leaderboard"),
        "为本周听歌时长点赞": ("為本週聽歌時長按讚", "Like weekly listening time"),
        "关注乐迷": ("關注樂迷", "Followers"),
        "我的常听榜": ("我的常聽榜", "My Top Chart"),
        "我红心收藏": ("我紅心收藏", "Liked by Me"),
        "累计聆听": ("累計聆聽", "Time Listened"),
        "听过作品": ("聽過作品", "Songs Heard"),
        "连续收听": ("連續收聽", "Streak"),
        "收起简介": ("收起簡介", "Show Less"),
        "展开全部简介": ("展開全部簡介", "Read Full Bio"),
        "中国": ("中國", "China"),
        "音乐人": ("音樂人", "Musician"),
        "独立音乐人": ("獨立音樂人", "Indie Artist"),
        "词曲创作人": ("詞曲創作人", "Songwriter"),
        "制作人": ("製作人", "Producer"),
        "说唱歌手": ("饒舌歌手", "Rapper"),
        "乐队": ("樂團", "Band"),
        "一起听": ("一起聽", "Listen Together"),
        "发起一起听…": ("發起一起聽…", "Start Listen Together…"),
        "发起一起听房间": ("發起一起聽房間", "Start Listen Together Room"),
        "正在创建房间…": ("正在建立房間…", "Creating room…"),
        "同步在线": ("同步在線", "Live Sync"),
        "当前队列": ("目前佇列", "Current Queue"),
        "播放任意歌曲即可同步进度": ("播放任意歌曲即可同步進度", "Play any track to sync progress"),
        "扫码或粘贴口令即可毫秒级对齐播放进度": ("掃碼或貼上口令即可毫秒級對齊播放進度", "Scan or paste invite link to lock playback timestamp"),
        "复制邀请口令": ("複製邀請口令", "Copy Invite Link"),
        "已复制「一起听」同步邀请口令": ("已複製「一起聽」同步邀請口令", "Listen Together invite copied"),
        "结束": ("結束", "End"),
        "与好友实时同步收听同一首歌，切歌、暂停与播放进度自动时间戳对齐。": ("與好友即時同步收聽同一首歌，切歌、暫停與播放進度自動時間戳記對齊。", "Listen to the same track in real time with friends, with automatic timestamp-aligned playback."),
        "加入好友房间": ("加入好友房間", "Join a Friend's Room"),
        "粘贴一起听邀请口令…": ("貼上一起聽邀請口令…", "Paste room invite link…"),
        "加入": ("加入", "Join"),
        "歌词海报": ("歌詞海報", "Lyric Poster"),
        "歌词海报工坊": ("歌詞海報工坊", "Lyric Poster Studio"),
        "打开歌词海报工坊": ("打開歌詞海報工坊", "Open Lyric Poster Studio"),
        "生成歌词海报…": ("產生歌詞海報…", "Create Lyric Poster…"),
        "版式形制": ("版式形制", "Edition"),
        "瑞士现代志": ("瑞士現代誌", "Swiss Print"),
        "黑胶封套": ("黑膠封套", "45 RPM Vinyl"),
        "光学流光": ("光學流光", "Optical Glass"),
        "银盐暗房": ("銀鹽暗房", "Darkroom 35mm"),
        "暖白棉纸 · 极细网格 · 典藏排版": ("暖白棉紙 · 極細網格 · 典藏排版", "Warm cotton paper · Swiss hairline grid"),
        "45 RPM 微纹唱片 · 实体封套": ("45 RPM 微紋唱片 · 實體封套", "Grooved 7-inch disc · Physical sleeve"),
        "封面原色萃取 · 磨砂光学玻璃": ("封面原色萃取 · 磨砂光學玻璃", "Sampled cover pigments · Frosted glass"),
        "35mm 黑白胶片 · 高反差接触印相": ("35mm 黑白底片 · 高反差接觸印相", "Monochrome contact print · Film rebate"),
        "画幅与细节印记": ("畫幅與細節印記", "Aspect & Details"),
        "1:1 方形": ("1:1 方形", "1:1 Square"),
        "4:5 画报": ("4:5 畫報", "4:5 Portrait"),
        "9:16 竖版": ("9:16 直式", "9:16 Story"),
        "双语译文": ("雙語譯文", "Translation"),
        "时间轴印记": ("時間軸印記", "Timecode"),
        "分享二维码": ("分享 QR Code", "QR Stamp"),
        "定位高潮句": ("定位高潮句", "Pick Chorus"),
        "该曲目暂无逐行歌词，可输入自定义寄语或摘句：": ("該曲目暫無逐行歌詞，可輸入自訂寄語或摘句：", "No synced lyrics for this track. Enter custom lines for your poster:"),
        "输入你想印在海报上的文字（换行分隔）…": ("輸入你想印在海報上的文字（換行分隔）…", "Type lines to print on your poster…"),
        "复制高清海报": ("複製高畫質海報", "Copy @3x Poster"),
        "保存 PNG 海报…": ("儲存 PNG 海報…", "Save PNG Poster…"),
        "每张海报最多精选 5 句歌词以保持最佳留白排版": ("每張海報最多精選 5 句歌詞以保持最佳留白排版", "Select up to 5 lyric lines for optimal editorial spacing"),
        "已复制 @3x 高清歌词海报到剪贴板": ("已複製 @3x 高畫質歌詞海報到剪貼簿", "Copied @3x high-res poster to clipboard"),
        "已保存高清歌词海报": ("已儲存高畫質歌詞海報", "Saved high-res PNG poster"),

        // Vinyl Turntable, Atmosphere Danmaku, Crossfade & Loudness, AI Assistant, External Playlist Importer & Profile Editor
        "无法打开视频媒体流": ("無法開啟影片媒體串流", "Unable to open video stream"),
        "切换为经典方形封面": ("切換為經典方形封面", "Switch to Square Cover"),
        "开启黑胶唱机模式": ("開啟黑膠唱機模式", "Enable Vinyl Turntable"),
        "黑胶唱机模式": ("黑膠唱機模式", "Vinyl Turntable Mode"),
        "关闭气氛弹幕": ("關閉氣氛彈幕", "Turn Off Comment Danmaku"),
        "开启气氛弹幕": ("開啟氣氛彈幕", "Turn On Comment Danmaku"),
        "气氛弹幕": ("氣氛彈幕", "Comment Danmaku"),
        "无缝淡入淡出切歌": ("無縫淡入淡出切歌", "Crossfade Songs"),
        "歌曲尾声双引擎等功率平滑交叉过渡，消除曲间突兀停顿": ("歌曲尾聲雙引擎等功率平滑交叉過渡，消除曲間突兀停頓", "Equal-power dual-engine crossfade between tracks with zero gap"),
        "智能音量均衡": ("智慧音量均衡", "Sound Check (Loudness Normalization)"),
        "实时分析音频采样响度并温和补偿增益，避免不同歌曲忽大忽小": ("即時分析音訊取樣響度並溫和補償增益，避免不同歌曲忽大忽小", "Balances playback loudness across songs automatically"),
        "黑胶唱机封面模式": ("黑膠唱機封面模式", "Vinyl Turntable Artwork"),
        "播放页采用 33⅓ RPM 物理微纹黑胶转盘与循迹金属唱臂": ("播放頁採用 33⅓ RPM 物理微紋黑膠轉盤與循跡金屬唱臂", "33⅓ RPM micro-groove platter with articulated metallic tonearm"),
        "播放页气氛弹幕": ("播放頁氣氛彈幕", "Floating Comment Danmaku"),
        "在播放页顶部轻盈漂浮歌曲精选热评，悬停可暂停并一键点赞": ("在播放頁頂部輕盈漂浮歌曲精選熱評，懸停可暫停並一鍵按讚", "Subtle floating top comments on Now Playing; hover to pause or like"),
        "无缝淡入淡出": ("無縫淡入淡出", "Crossfade"),
        "关": ("關", "Off"),
        "AI 找歌": ("AI 找歌", "AI Mix"),
        "AI 找歌助手": ("AI 找歌助手", "AI Music Assistant"),
        "汽水 AI 找歌助手": ("汽水 AI 找歌助手", "Qipao AI Music Assistant"),
        "描述此刻的心情、场景、流派或年代，即时为你编排专属歌单": ("描述此刻的心情、場景、流派或年代，即時為你編排專屬歌單", "Describe a mood, scene, genre, or era to curate an instant playable mix"),
        "例如：适合雨夜读书的柔和钢琴与独立民谣 / Chill late-night R&B…": ("例如：適合雨夜讀書的柔和鋼琴與獨立民謠 / Chill late-night R&B…", "e.g., Rainy night indie folk & soft piano / Chill late-night R&B…"),
        "生成中…": ("產生中…", "Curating…"),
        "生成歌单": ("產生歌單", "Curate Mix"),
        "深夜独自写代码的安静 Lo-Fi 与独立电子": ("深夜獨自寫程式的安靜 Lo-Fi 與獨立電子", "Late-night coding Lo-Fi & ambient electronica"),
        "雨夜微醺粤语经典慢歌": ("雨夜微醺粵語經典慢歌", "Rainy night classic Cantopop ballads"),
        "高燃夜跑 160 BPM 节奏电音与说唱": ("高燃夜跑 160 BPM 節奏電音與饒舌", "High-energy 160 BPM night run EDM & hip-hop"),
        "周末清晨阳光咖啡馆慵懒爵士与 R&B": ("週末清晨陽光咖啡館慵懶爵士與 R&B", "Sunny weekend cafe jazz & Neo-Soul R&B"),
        "千禧年代华语青春怀旧金曲": ("千禧年代華語青春懷舊金曲", "2000s Mandopop nostalgic classics"),
        "适合长途自驾的公路摇滚与欧美独立流行": ("適合長途自駕的公路搖滾與歐美獨立流行", "Highway road-trip rock & indie pop"),
        "正在理解听歌意图并从汽水曲库甄选单曲…": ("正在理解聽歌意圖並從汽水曲庫甄選單曲…", "Understanding your prompt and curating from Qipao catalog…"),
        "输入任意场景或点选上方灵感词，立即生成可播放的专属歌单": ("輸入任意場景或點選上方靈感詞，立即產生可播放的專屬歌單", "Type a mood or pick a prompt above to build a playable mix"),
        "已保存至歌单": ("已儲存至歌單", "Saved to Playlists"),
        "保存中…": ("儲存中…", "Saving…"),
        "存为云端歌单": ("存為雲端歌單", "Save as Playlist"),
        "保存歌单失败，请稍后重试": ("儲存歌單失敗，請稍後重試", "Failed to save playlist, please try again"),
        "导入外部歌单…": ("匯入外部歌單…", "Import Playlist…"),
        "导入外部歌单": ("匯入外部歌單", "Import External Playlist"),
        "支持网易云音乐、QQ 音乐、Apple Music、Spotify 歌单链接，或直接粘贴「歌名 - 歌手」文本列表": ("支援網易雲音樂、QQ 音樂、Apple Music、Spotify 歌單連結，或直接貼上「歌名 - 歌手」文字清單", "Paste a NetEase, QQ Music, Apple Music, or Spotify playlist URL, or a “Song - Artist” list"),
        "粘贴歌单分享链接（如 https://music.163.com/playlist?id=...）\n或每行一首粘贴曲目列表：\n晴天 - 周杰伦\n富士山下 - 陈奕迅\nMidnight City - M83": ("貼上歌單分享連結（如 https://music.163.com/playlist?id=...）\n或每行一首貼上曲目清單：\n晴天 - 周杰倫\n富士山下 - 陳奕迅\nMidnight City - M83", "Paste a playlist URL (e.g. https://music.163.com/playlist?id=...)\nor one “Song - Artist” per line:\nSunny Day - Jay Chou\nNights - Frank Ocean\nMidnight City - M83"),
        "粘贴剪贴板": ("貼上剪貼簿", "Paste Clipboard"),
        "解析并匹配曲库": ("解析並比對曲庫", "Parse & Match"),
        "正在解析外部歌单曲目…": ("正在解析外部歌單曲目…", "Parsing external playlist tracks…"),
        "输入导入后的歌单名称": ("輸入匯入後的歌單名稱", "Imported playlist title"),
        "未找到曲库匹配": ("未找到曲庫匹配", "No catalog match"),
        "重新输入": ("重新輸入", "Back to Input"),
        "正在创建歌单…": ("正在建立歌單…", "Creating Playlist…"),
        "未能识别到有效曲目，请粘贴公开歌单链接或按每行「歌名 - 歌手」格式输入。": ("未能識別到有效曲目，請貼上公開歌單連結或按每行「歌名 - 歌手」格式輸入。", "No tracks found. Paste a public playlist URL or enter one “Song - Artist” per line."),
        "外部导入歌单": ("外部匯入歌單", "Imported Playlist"),
        "创建云端歌单失败，请稍后重试": ("建立雲端歌單失敗，請稍後重試", "Failed to create cloud playlist, please try again"),
        "编辑资料": ("編輯資料", "Edit Profile"),
        "编辑个人资料": ("編輯個人資料", "Edit Profile"),
        "更换头像…": ("更換頭像…", "Change Avatar…"),
        "支持 JPG / PNG 高清头像，自动同步至汽水音乐资料": ("支援 JPG / PNG 高畫質頭像，自動同步至汽水音樂資料", "Supports high-resolution JPG / PNG avatars"),
        "昵称": ("暱稱", "Nickname"),
        "输入你的昵称": ("輸入你的暱稱", "Enter your nickname"),
        "性别": ("性別", "Gender"),
        "保密": ("保密", "Private"),
        "个人简介": ("個人簡介", "Bio"),
        "写一句关于你喜欢的音乐…": ("寫一句關於你喜歡的音樂…", "Write a short bio about the music you love…"),
        "保存资料": ("儲存資料", "Save Profile"),
        "个人资料已更新": ("個人資料已更新", "Profile updated"),
        "保存个人资料失败，请稍后重试": ("儲存個人資料失敗，請稍後重試", "Failed to update profile, please try again"),
        "已开启气氛弹幕": ("已開啟氣氛彈幕", "Comment Danmaku enabled"),
        "已关闭气氛弹幕": ("已關閉氣氛彈幕", "Comment Danmaku off"),
        "歌词字号": ("歌詞字級", "Lyrics Font Size"),
        "缩小歌词字号": ("縮小歌詞字級", "Smaller Lyrics"),
        "放大歌词字号": ("放大歌詞字級", "Larger Lyrics"),
        "点击重置默认字号（26pt）": ("點擊重置預設字級（26pt）", "Reset Lyrics Size (26pt)"),
        "播放页歌词字号": ("播放頁歌詞字級", "Now Playing Lyrics Size"),
        "桌面悬浮歌词字号": ("桌面懸浮歌詞字級", "Desktop Floating Lyrics Size"),
        "分享了图片": ("分享了圖片", "shared a photo"),
        "返回": ("返回", "Back"),
        "返回（⌘[）": ("返回（⌘[）", "Back (⌘[)"),
        "软件更新": ("軟體更新", "Software Update"),
        "检查更新…": ("檢查更新…", "Check for Updates…"),
        "通过原生 Sparkle 2 (EdDSA + 固定代码签名) 自动下载、安装并无损重启": ("透過原生 Sparkle 2 (EdDSA + 固定程式碼簽章) 自動下載、安裝並無損重啟", "Automatically download, verify, and relaunch seamlessly via native Sparkle 2"),
        "启动时自动检查更新": ("啟動時自動檢查更新", "Automatically check for updates on launch"),
        "自动在后台下载并安装更新": ("自動在背景下載並安裝更新", "Automatically download and install updates in the background"),
        "Sparkle 2 原生自动更新框架": ("Sparkle 2 原生自動更新框架", "Sparkle 2 Native Auto-Update Framework"),
        "Sparkle Appcast 订阅源": ("Sparkle Appcast 訂閱源", "Sparkle Appcast Feed"),
        "下载更新包": ("下載更新套件", "Download Update"),
        "同步无损音质、红心歌单与云端听歌记录": ("同步無損音質、紅心歌單與雲端聽歌紀錄", "Syncs lossless audio, liked playlists, and listening history"),
        "二维码已过期": ("QR Code 已過期", "QR Code Expired"),

        // Embedded macOS Dock Liquid Glass Mini-Player (`Mac/DockPlayer/`)
        "打开气泡音主窗口": ("打開氣泡音主視窗", "Open Qipao Main Window"),
        "左侧图标样式": ("左側圖示樣式", "Leading Icon Style"),
        "气泡音图标": ("氣泡音圖示", "Qipao App Icon"),
        "退出程序坞内嵌模式": ("退出 Dock 內嵌模式", "Exit Dock Mini Player"),
        "开启 / 关闭程序坞迷你播放器": ("開啟 / 關閉 Dock 迷你播放器", "Toggle Dock Mini Player"),
        "程序坞内嵌播放器": ("Dock 內嵌播放器", "Dock Mini Player"),
        "在程序坞内嵌迷你播放器": ("在 Dock 內嵌迷你播放器", "Embed Mini Player in Dock"),
        "在 Dock 栏内直接显示封面、歌名、切歌控制与动态音浪（⌘⌥⇧D）": ("在 Dock 列內直接顯示封面、歌名、切歌控制與動態音浪（⌘⌥⇧D）", "Display artwork, track title, playback controls & live waveform inside the macOS Dock (⌘⌥⇧D)"),
        "启用后将在 macOS 程序坞预留专属槽位并嵌入 Liquid Glass 迷你播放器胶囊，实时跟随程序坞缩放与自动隐藏；关闭后自动恢复原始程序坞布局。": (
            "啟用後將在 macOS Dock 預留專屬槽位並嵌入 Liquid Glass 迷你播放器膠囊，即時跟隨 Dock 縮放與自動隱藏；關閉後自動恢復原始 Dock 佈局。",
            "Reserves dedicated space inside the macOS Dock for a concentric Liquid Glass mini-player pill that tracks Dock magnification and auto-hide in real time. Turning this off restores your original Dock layout."
        ),
        "胶囊宽度槽位": ("膠囊寬度槽位", "Pill Width"),
        "调整程序坞内预留的宽度跨度": ("調整 Dock 內預留的寬度跨度", "Adjust the horizontal slot span reserved in the Dock"),
        "紧凑槽位": ("緊湊槽位", "Compact"),
        "标准槽位": ("標準槽位", "Standard"),
        "宽敞槽位": ("寬敞槽位", "Wide"),
        "在胶囊左侧显示当前播放歌曲封面或固定应用图标": ("在膠囊左側顯示目前播放歌曲封面或固定應用圖示", "Choose between current album artwork or the Qipao icon on the left"),
        "辅助功能精准对齐": ("輔助使用精準對齊", "Accessibility Pixel-Lock"),
        "授权辅助功能后可实时像素级跟随程序坞缩放、位移与自动隐藏": ("授權輔助使用後可即時像素級跟隨 Dock 縮放、位移與自動隱藏", "Grant Accessibility access to follow Dock magnification, position, and auto-hide with pixel accuracy"),
        "前往授权…": ("前往授權…", "Grant Access…"),

        // Upgraded External Playlist Importer (`Mac/Playlists/DesktopExternalPlaylistImporter.swift`)
        "已匹配": ("已比對", "Matched"),
        "未匹配": ("未比對", "Unmatched"),
        "剪贴板检测到歌单链接": ("剪貼簿偵測到歌單連結", "Playlist link detected on clipboard"),
        "一键填入并解析": ("一鍵填入並解析", "Paste & Match"),
        "文本列表": ("文字清單", "Tracklist"),
        "匹配中…": ("比對中…", "Matching…"),
        "源曲目": ("來源曲目", "Source"),

        // Bit-Perfect Hardware Sample-Rate Switching (`BitPerfectSampleRateMatcher` + `OutputDeviceMonitor`)
        "原生采样率直通": ("原生取樣率直通", "Bit-Perfect"),
        "原生采样率直通（Bit-Perfect）": ("原生取樣率直通（Bit-Perfect）", "Bit-Perfect Sample Rate"),
        "根据无损音源自动切换有线耳机或外置 DAC 硬件时钟（44.1 – 384 kHz），消除系统重采样损耗": (
            "根據無損音源自動切換有線耳機或外接 DAC 硬體時脈（44.1 – 384 kHz），消除系統重取樣損耗",
            "Automatically matches wired or external DAC clock rate (44.1 – 384 kHz) to lossless audio, avoiding macOS resampling"
        ),
        "蓝牙固定时钟": ("藍牙固定時脈", "Bluetooth Fixed Clock"),
        "输出时钟": ("輸出時脈", "Output Clock"),

        // Native Apple CFStringTokenizer Phonetic Lyric Romanization (`QipaoLyricRomanizer`)
        "音": ("音", "Ā"),
        "已开启歌词注音（拼音 / 罗马音）": ("已開啟歌詞注音（拼音 / 羅馬音）", "Phonetic Romanization Enabled"),
        "已关闭歌词注音": ("已關閉歌詞注音", "Phonetic Romanization Off"),
        "开启歌词注音（拼音 / 罗马音）": ("開啟歌詞注音（拼音 / 羅馬音）", "Show Phonetic Romanization (Pinyin / Romaji)"),
        "关闭歌词注音（右键选择显示范围）": ("關閉歌詞注音（右鍵選擇顯示範圍）", "Hide Phonetic Romanization (Right-click for options)"),
        "显示歌词注音（拼音 / 罗马音）": ("顯示歌詞注音（拼音 / 羅馬音）", "Show Phonetic Romanization"),
        "全部歌词行显示注音": ("全部歌詞行顯示注音", "All Lyric Lines"),
        "仅当前演唱行显示注音": ("僅目前演唱行顯示注音", "Current Sung Line Only"),
        "显示 / 隐藏拼音与罗马音注音": ("顯示 / 隱藏拼音與羅馬音注音", "Toggle Phonetic Romanization"),
        "歌词拼音 / 罗马音注音": ("歌詞拼音 / 羅馬音注音", "Phonetic Lyric Romanization"),
        "基于系统原生分词在中日韩歌词上方逐字显示精准多音字拼音与罗马音": (
            "基於系統原生斷詞在中日韓歌詞上方逐字顯示精準多音字拼音與羅馬音",
            "Display native Pinyin, Japanese Romaji, and Korean pronunciation above lyrics"
        ),
        "注音显示范围": ("注音顯示範圍", "Romanization Scope"),
        "全部歌词行": ("全部歌詞行", "All Lines"),
        "仅当前演唱行": ("僅目前演唱行", "Focused Line Only"),

        // iPhone-Style Mixed Video + Track Feed (`QipaoFeedContentMode.mix`)
        "视频混排": ("影片混排", "Mix Videos"),
        "已开启视频混排推荐 — 漫游将同时推荐音乐视频与单曲": (
            "已開啟影片混排推薦 — 漫遊將同時推薦音樂影片與單曲",
            "Mixed Video + Song feed enabled"
        ),
        "已切换为纯音乐推荐": ("已切換為純音樂推薦", "Switched to Audio-Only feed"),

        // Qishui Mobile 20.4.0 Parity Features (#1–#5) & Full Screen Controls
        "退出全屏": ("退出全螢幕", "Exit Full Screen"),
        "长视频": ("長影片", "Long Video"),
        "长视频歌单 (10p+)": ("長影片歌單 (10p+)", "Long Videos (10m+)"),
        "MV 单曲": ("MV 單曲", "Music Videos"),
        "音乐视频与听视频": ("音樂影片與聽影片", "Music Videos & Long Mixes"),
        "AI 创作音乐…": ("AI 創作音樂…", "AI Music Studio…"),
        "汽水 AI 创作工坊": ("汽水 AI 創作工坊", "Qipao AI Music Studio"),
        "云端人声编曲与写词 · 与汽水音乐 App 实时双向同步": (
            "雲端人聲編曲與寫詞 · 與汽水音樂 App 即時雙向同步",
            "Cloud vocal arrangement & lyrics · Synced 2-way with Qipao Mobile"
        ),
        "灵感创作": ("靈感創作", "Prompt Mode"),
        "自定义写词": ("自訂寫詞", "Custom Lyrics"),
        "我的 AI 作品": ("我的 AI 作品", "My AI Songs"),
        "我的 AI 创作": ("我的 AI 創作", "My AI Songs"),
        "开始创作歌曲": ("開始創作歌曲", "Create Song"),
        "AI 自动写词": ("AI 自動寫詞", "AI Write Lyrics"),
        "AI 润色歌词": ("AI 潤飾歌詞", "AI Polish Lyrics"),
        "音乐话题广场": ("音樂話題廣場", "Music Topics"),
        "音乐话题": ("音樂話題", "Music Topic"),
        "播放话题电台": ("播放話題電台", "Play Topic Radio"),
        "视频收藏": ("影片收藏", "Saved Videos"),
        "连播收藏视频": ("連播收藏影片", "Play All Videos"),
        "收藏的视频": ("收藏的影片", "Saved Videos"),
        "查看创作者主页": ("查看創作者主頁", "View Creator Profile"),
        "云端排序": ("雲端排序", "Sort"),
        "支持直接拖拽歌曲行调整云端顺序": ("支援直接拖曳歌曲行調整雲端順序", "Drag rows to reorder in Qipao Cloud"),
        "置顶至歌单首位": ("置頂至歌單首位", "Move to Top"),
        "好友一起听": ("好友一起聽", "Listen Together"),
        "发起好友一起听房间": ("發起好友一起聽房間", "Start Listen Together Room"),
        "免费领 VIP": ("免費領 VIP", "Free VIP"),
        "领取免费 VIP": ("領取免費 VIP", "Claim Free VIP"),

        // Hashtag Search (`#话题`) & `听抖音` ("Listen Douyin") Sidebar Tab
        "听抖音": ("聽抖音", "Listen Douyin"),
        "闭屏也能听抖音 · 同步抖音喜欢与收藏视频": (
            "閉屏也能聽抖音 · 同步抖音喜歡與收藏影片",
            "Listen to Douyin with video or audio-only · Synced likes & collections"
        ),
        "话题": ("話題", "Hashtags"),
        "搜索歌曲、歌手、专辑、歌单、#话题": (
            "搜尋歌曲、歌手、專輯、歌單、#話題",
            "Search songs, artists, albums, playlists, #hashtags"
        ),
        "热门话题": ("熱門話題", "Trending Hashtags"),
        "相关话题": ("相關話題", "Matching Hashtags"),
        "官方话题": ("官方話題", "Official Topic"),
        "抖音话题": ("抖音話題", "Video Tag"),
        "参与": ("參與", "Posts"),
        "暂无相关话题内容": ("暫無相關話題內容", "No content found for this hashtag"),
        "加载更多动态": ("載入更多動態", "Load More Posts"),
        "精选推荐": ("精選推薦", "Featured"),
        "长视频合集": ("長影片合集", "Long Mixes"),
        "音乐MV": ("音樂 MV", "Music Videos"),
        "有声小说": ("有聲小說", "Audiobooks"),
        "社会": ("社會", "Society"),
        "影视解说": ("影視解說", "Film Commentary"),
        "相声": ("相聲", "Crosstalk"),
        "历史": ("歷史", "History"),
        "情感": ("情感", "Stories"),
        "搞笑": ("搞笑", "Comedy"),
        "音乐": ("音樂", "Music"),
        "知识": ("知識", "Knowledge"),
        "我喜欢的": ("我喜歡的", "Liked Videos"),
        "我收藏的": ("我收藏的", "Douyin Saved"),
        "抖音收藏": ("抖音收藏", "Douyin Saved"),
        "在抖音和汽水音乐喜欢过的长视频": (
            "在抖音和汽水音樂喜歡過的長影片",
            "Videos liked on Douyin & Qipao"
        ),
        "在抖音收藏过的长视频": (
            "在抖音收藏過的長影片",
            "Long videos saved on Douyin"
        ),
        "最近看过的抖音与音乐视频": (
            "最近看過的抖音與音樂影片",
            "Recently played Douyin & music videos"
        ),
        "抖音同步片单": ("抖音同步片單", "My Douyin Library"),
        "视频画面": ("影片畫面", "Video Stage"),
        "闭屏纯听": ("閉屏純聽", "Audio Only"),
        "纯听省电模式 · 已关闭视频解码": (
            "純聽省電模式 · 已關閉影片解碼",
            "Audio-Only Saver · Hardware video decode paused"
        ),
        "全屏沉浸播放": ("全螢幕沉浸播放", "Open Cinema Stage"),
        "换一批": ("換一批", "Refresh"),
        "加载更多视频": ("載入更多影片", "Load More Videos"),
        "已为你换一批抖音视频": ("已為你換一批抖音影片", "Refreshed Listen Douyin feed"),
        "视频章节": ("影片章節", "Chapters"),
        "开篇": ("開篇", "Intro"),
        "开篇 · 第 1 段": ("開篇 · 第 1 段", "Intro · Part 1"),
        "副歌高潮": ("副歌高潮", "Chorus"),
        "倍速": ("倍速", "Speed"),
        "不感兴趣": ("不感興趣", "Not Interested"),
        "上一条视频": ("上一部影片", "Previous Video"),
        "下一条视频": ("下一部影片", "Next Video"),
        "连播全部": ("連播全部", "Play All"),
        "返回推荐视频": ("返回推薦影片", "Back to Feed"),
        "正在同步抖音视频推荐…": ("正在同步抖音影片推薦…", "Loading Douyin video stream…"),
        "暂无该分类视频内容": ("暫無該分類影片內容", "No videos in this category yet"),
        "暂无同步视频记录": ("暫無同步影片紀錄", "No synced videos yet"),
        "在「听抖音」或播放页点亮红心的视频会自动保存在这里": (
            "在「聽抖音」或播放頁點亮紅心的影片會自動儲存在這裡",
            "Videos you like in Listen Douyin or Now Playing appear here automatically"
        ),
        "高清视频": ("高畫質影片", "HD Video"),
        "高清视频原声": ("高畫質影片原聲", "HD Video Audio"),
        "已加载该分类当前全部推荐视频": (
            "已載入該分類目前全部推薦影片",
            "All recommended videos in this category loaded"
        ),
        "显示边栏": ("顯示邊欄", "Show Sidebar"),
        "隐藏边栏": ("隱藏邊欄", "Hide Sidebar"),
        "显示 / 隐藏边栏": ("顯示 / 隱藏邊欄", "Show / Hide Sidebar"),
        "显示边栏（⌃⌘S）": ("顯示邊欄（⌃⌘S）", "Show Sidebar (⌃⌘S)"),
        "隐藏边栏（⌃⌘S）": ("隱藏邊欄（⌃⌘S）", "Hide Sidebar (⌃⌘S)"),

        // Complete Overflow Menu, Video Context Menu, AI Studio, Listen Together & Account l10n
        "拉黑该歌手": ("封鎖此歌手", "Block Artist"),
        "拉黑该视频创作者": ("封鎖此影片創作者", "Block Video Creator"),
        "拉黑该创作者": ("封鎖此創作者", "Block Creator"),
        "移出黑名单": ("移出封鎖名單", "Unblock"),
        "立即播放视频": ("立即播放影片", "Play Video Now"),
        "收藏此视频": ("收藏此影片", "Save Video"),
        "取消收藏视频": ("取消收藏影片", "Remove Saved Video"),
        "倒序排列": ("倒序排列", "Reverse Order"),
        "按时长从长到短": ("按時長從長到短", "Duration (Longest First)"),
        "按歌名 A–Z 排序": ("按歌名 A–Z 排序", "Title (A–Z)"),
        "按歌手 A–Z 排序": ("按歌手 A–Z 排序", "Artist (A–Z)"),
        "人正在参与讨论": ("人正在參與討論", "people discussing"),
        "当前筛选下暂无视频，点击右上角「换一批视频」加载更多。": (
            "目前篩選下暫無影片，點擊右上角「換一批影片」載入更多。",
            "No videos match this filter yet. Click Refresh Videos to load more."
        ),
        "使用汽水音乐手机端扫码或粘贴口令加入": (
            "使用汽水音樂手機端掃碼或貼上口令加入",
            "Scan with the Qipao mobile app or paste room link to join"
        ),
        "创建汽水音乐官方云端房间，支持手机端扫码加入或桌面端粘贴口令毫秒级同步收听。": (
            "建立汽水音樂官方雲端房間，支援手機端掃碼加入或桌面端貼上口令毫秒級同步收聽。",
            "Create an official Qipao Cloud room to listen in real-time sync across mobile and Mac."
        ),
        "正在创建云端房间…": ("正在建立雲端房間…", "Creating cloud room…"),
        "粘贴 mate_room 链接或房间号…": ("貼上 mate_room 連結或房間號…", "Paste mate_room link or room ID…"),
        "剩余下载": ("剩餘下載", "Downloads Left"),
        "可尝试领取汽水每日免费 VIP 畅听权益": (
            "可嘗試領取汽水每日免費 VIP 暢聽權益",
            "Claim your daily free Qipao VIP listening pass"
        ),
        "查看或领取汽水每日免费 VIP 畅听权益": (
            "查看或領取汽水每日免費 VIP 暢聽權益",
            "View or claim daily free Qipao VIP pass"
        ),
        "汽水 VIP 会员已开通": ("汽水 VIP 會員已開通", "Qipao VIP Active"),
        "汽水会员权益": ("汽水會員權益", "VIP Membership"),
        "领取中…": ("領取中…", "Claiming…"),
        "已领取今日免费 VIP 权益": ("已領取今日免費 VIP 權益", "Claimed today's free VIP pass"),
        "当前账号已享有 VIP 权益（今日免费额度无需重复领取）": (
            "目前帳號已享有 VIP 權益（今日免費額度無需重複領取）",
            "VIP is already active on your account"
        ),
        "当前账号暂不符合今日免费领 VIP 活动条件": (
            "目前帳號暫不符合今日免費領 VIP 活動條件",
            "Not eligible for today's free VIP promotion"
        ),
        "暂无公开歌单与视频": ("暫無公開歌單與影片", "No Public Playlists or Videos"),
        "QQ 音乐": ("QQ 音樂", "QQ Music"),
        "网易云音乐": ("網易雲音樂", "NetEase Cloud Music"),
        "AI 创作单曲": ("AI 創作單曲", "AI Created Song"),
        "全部播放": ("全部播放", "Play All"),
        "创作灵感与曲风描述": ("創作靈感與曲風描述", "Prompt & Musical Style"),
        "创作灵感与风格": ("創作靈感與風格", "Inspiration & Style"),
        "删除作品": ("刪除作品", "Delete Creation"),
        "发布到汽水个人主页": ("發佈到汽水個人主頁", "Publish to Profile"),
        "同步云端 AI 作品": ("同步雲端 AI 作品", "Sync Cloud Creations"),
        "在发现页或正在播放视频时点击红心，即可将 MV 与长视频同步收藏至此。": (
            "在發現頁或正在播放影片時點擊紅心，即可將 MV 與長影片同步收藏至此。",
            "Like any MV or long video in Discover or Now Playing to save it here."
        ),
        "在左侧输入一句灵感或歌词，即可生成带完整人声演唱的原创单曲。": (
            "在左側輸入一句靈感或歌詞，即可產生帶完整人聲演唱的原創單曲。",
            "Enter a prompt or lyrics on the left to generate an original vocal song."
        ),
        "审核发布中": ("審核發佈中", "Under Review"),
        "已发布": ("已發佈", "Published"),
        "带入左侧编辑器复用": ("帶入左側編輯器複用", "Reuse in Composer"),
        "搜索收藏…": ("搜尋收藏…", "Filter saved…"),
        "播放此 AI 作品": ("播放此 AI 作品", "Play AI Song"),
        "暂无 AI 创作歌曲": ("暫無 AI 創作歌曲", "No AI Creations Yet"),
        "暂无收藏的音乐视频": ("暫無收藏的音樂影片", "No Saved Videos Yet"),
        "暂无歌词内容": ("暫無歌詞內容", "No lyrics available"),
        "查看歌词与创作配方…": ("查看歌詞與創作配方…", "View Lyrics & Prompt…"),
        "歌曲标题（选填）": ("歌曲標題（選填）", "Song Title (Optional)"),
        "歌词内容": ("歌詞內容", "Lyrics"),
        "正在提交云端编曲…": ("正在提交雲端編曲…", "Submitting arrangement…"),
        "正在提交汽水云端合成…": ("正在提交汽水雲端合成…", "Submitting to Qipao AI Studio…"),
        "正在通过汽水 AI 写词…": ("正在透過汽水 AI 寫詞…", "Writing lyrics with Qipao AI…"),
        "汽水 AI 原创音乐": ("汽水 AI 原創音樂", "Qipao AI Music Studio"),
        "生成失败": ("產生失敗", "Generation Failed"),
        "留空则由汽水 AI 自动拟题": ("留空則由汽水 AI 自動擬題", "Leave blank for AI auto-title"),
        "编曲生成中": ("編曲產生中", "Generating…"),
        "重命名作品…": ("重新命名作品…", "Rename…"),
        "重试生成": ("重試產生", "Retry Generation"),

        // Douyin Compilation Episodes, Playlist Privacy & Comments, and Action Sync Feedback
        "AI 写词暂时繁忙，请稍后重试": ("AI 寫詞暫時繁忙，請稍後重試", "AI lyricist is busy, please try again"),
        "AI 歌词已生成": ("AI 歌詞已產生", "AI lyrics generated"),
        "保存歌单排序失败，请稍后重试": ("儲存歌單排序失敗，請稍後重試", "Failed to save playlist order"),
        "公开歌单": ("公開歌單", "Public Playlist"),
        "关闭画面": ("關閉畫面", "Video Off"),
        "切换歌单可见性失败，请稍后重试": ("切換歌單可見性失敗，請稍後重試", "Failed to update playlist visibility"),
        "发布提交失败，请稍后重试": ("發佈提交失敗，請稍後重試", "Failed to submit for publishing"),
        "取消红心同步失败，请稍后重试": ("取消紅心同步失敗，請稍後重試", "Failed to sync unlike to cloud"),
        "少推荐": ("少推薦", "Show Less"),
        "已为你换一批视频内容": ("已為你換一批影片內容", "Refreshed video recommendations"),
        "已删除该 AI 作品": ("已刪除該 AI 作品", "Deleted AI creation"),
        "已复制「好友一起听」官方房间邀请口令": (
            "已複製「好友一起聽」官方房間邀請口令",
            "Copied Listen Together room invite link"
        ),
        "已开始云端生成 AI 歌曲，预计 30–60 秒完成": (
            "已開始雲端產生 AI 歌曲，預計 30–60 秒完成",
            "Started generating AI song (approx. 30–60s)"
        ),
        "已提交发布至汽水音乐个人主页": ("已提交發佈至汽水音樂個人主頁", "Submitted to your Qipao profile"),
        "已更新 AI 作品名称": ("已更新 AI 作品名稱", "Updated AI creation title"),
        "已设为公开歌单": ("已設為公開歌單", "Playlist is now public"),
        "已设为隐私歌单（仅自己可见）": ("已設為隱私歌單（僅自己可見）", "Playlist is now private (only visible to you)"),
        "开启画面": ("開啟畫面", "Video On"),
        "当前仅自己可见，点击切换为公开歌单": (
            "目前僅自己可見，點擊切換為公開歌單",
            "Private (only visible to you) — click to make public"
        ),
        "当前所有人可见，点击切换为隐私歌单": (
            "目前所有人可見，點擊切換為隱私歌單",
            "Public — click to make private"
        ),
        "拉黑": ("封鎖", "Block"),
        "搜索集数或标题…": ("搜尋集數或標題…", "Search episode or title…"),
        "播放列表": ("播放列表", "Episodes"),
        "暂无剧集": ("暫無劇集", "No Episodes"),
        "更新歌单失败，请稍后重试": ("更新歌單失敗，請稍後重試", "Failed to update playlist"),
        "未找到匹配剧集": ("未找到符合劇集", "No Matching Episodes"),
        "查看作者": ("查看作者", "View Creator"),
        "查看歌单评论": ("查看歌單評論", "View Playlist Comments"),
        "歌单评论区": ("歌單評論區", "Playlist Comments"),
        "歌单顺序已同步至汽水音乐云端": ("歌單順序已同步至汽水音樂雲端", "Playlist order synced to Qipao Cloud"),
        "正在加载合集剧集…": ("正在載入合集劇集…", "Loading series episodes…"),
        "点赞评论失败，请稍后重试": ("按讚評論失敗，請稍後重試", "Failed to like comment"),
        "当前登录态缺少新版零信任签名，重新扫码登录一次即可将评论点赞同步至手机端": (
            "目前登入態缺少新版零信任簽章，重新掃碼登入一次即可將評論按讚同步至手機端",
            "Re-login via QR once to enable Zero-Trust signing so comment likes sync to mobile"
        ),
        "红心同步至云端失败，请稍后重试": ("紅心同步至雲端失敗，請稍後重試", "Failed to sync like to cloud"),
        "设为公开": ("設為公開", "Make Public"),
        "设为隐私": ("設為隱私", "Make Private"),
        "选集": ("選集", "Episodes"),
        "锁屏与后台也能继续听": ("鎖屏與背景也能繼續聽", "Keep listening in background or Audio-Only mode"),
        "领取失败，请稍后重试": ("領取失敗，請稍後重試", "Failed to claim, please try again"),
        "我的": ("我的", "Library"),
        "我的收藏": ("我的收藏", "Collections"),
        "搜索歌单内歌曲": ("搜尋歌單內歌曲", "Search in playlist"),
        "搜索专辑内歌曲": ("搜尋專輯內歌曲", "Search in album"),
        "新建第一个歌单…": ("新建第一個歌單…", "Create your first playlist…"),
        "取消收藏歌单…": ("取消收藏歌單…", "Remove from Collected…"),
        "单曲与 EP": ("單曲與 EP", "Singles & EPs"),
        "相似歌手": ("相似歌手", "Similar Artists"),
        "热门视频": ("熱門影片", "Music Videos"),

        // Complete UI Controls, Menus, Alerts & Tooltips Audit
        "macOS 原生 Swift 6 客户端 · Apple Music × Liquid Glass 视觉体系": (
            "macOS 原生 Swift 6 用戶端 · Apple Music × Liquid Glass 視覺體系",
            "Native macOS Swift 6 Client · Apple Music × Liquid Glass"
        ),
        "上一条视频（↑）": ("上一部影片（↑）", "Previous Video (↑)"),
        "下一条视频（↓）": ("下一部影片（↓）", "Next Video (↓)"),
        "下一首播放全部": ("下一首播放全部", "Play All Next"),
        "不感兴趣并切换下一条": ("不感興趣並切換下一部", "Not Interested & Skip"),
        "主页": ("主頁", "Profile"),
        "仅移除本机歌单分组，已导入的本地音频文件不会被删除。": (
            "僅移除本機歌單分組，已匯入的本機音訊檔案不會被刪除。",
            "Removes this local playlist group only; your imported audio files stay on disk."
        ),
        "仅自己可见": ("僅自己可見", "Only Visible to You"),
        "保存头像图片…": ("儲存頭像圖片…", "Save Avatar Image…"),
        "全屏沉浸": ("全螢幕沉浸", "Full Stage"),
        "切换悬浮桌面歌词": ("切換懸浮桌面歌詞", "Toggle Desktop Lyrics"),
        "删除后将同步从汽水音乐云端移除，不可恢复。": (
            "刪除後將同步從汽水音樂雲端移除，無法復原。",
            "This playlist will be permanently deleted from Qipao Cloud."
        ),
        "删除歌单…": ("刪除歌單…", "Delete Playlist…"),
        "取消收藏": ("取消收藏", "Unsave"),
        "取消收藏后，该歌单将从你的「收藏的歌单」列表中移除。": (
            "取消收藏後，該歌單將從你的「收藏的歌單」列表中移除。",
            "This playlist will be removed from your Saved Playlists."
        ),
        "在喜欢的音乐中搜索": ("在喜歡的音樂中搜尋", "Search in Liked Songs"),
        "复制分享链接": ("複製分享連結", "Copy Share Link"),
        "复制头像图片": ("複製頭像圖片", "Copy Avatar Image"),
        "将同步加入新建的汽水云端歌单 · %@": ("將同步加入新建的汽水雲端歌單 · %@", "Will be added to new cloud playlist · %@"),
        "将热门单曲加入播放队列": ("將熱門單曲加入播放佇列", "Add Top Songs to Queue"),
        "年度 / 听歌报告…": ("年度 / 聽歌報告…", "Listening Report…"),
        "开启歌手电台": ("開啟歌手電台", "Start Artist Radio"),
        "开启电台漫游": ("開啟電台漫遊", "Start Radio"),
        "打开全屏沉浸播放页": ("打開全螢幕沉浸播放頁", "Open Now Playing"),
        "排序歌曲": ("排序歌曲", "Sort Songs"),
        "播放歌单": ("播放歌單", "Play Playlist"),
        "播放热门单曲": ("播放熱門單曲", "Play Top Songs"),
        "支持键盘上下方向键无缝切换视频流": ("支援鍵盤上下方向鍵無縫切換影片串流", "Use ↑ / ↓ arrow keys to switch videos"),
        "收藏到歌单": ("收藏到歌單", "Add to Playlist"),
        "新建歌单…": ("新建歌單…", "New Playlist…"),
        "新建歌单（右键可导入外部歌单）": ("新建歌單（右鍵可匯入外部歌單）", "New Playlist (Right-click to import)"),
        "暂停播放": ("暫停播放", "Pause"),
        "暂无详细歌手简介。": ("暫無詳細歌手簡介。", "No artist biography available."),
        "更多操作": ("更多操作", "More"),
        "查看个人主页（再次点击管理账号）": ("查看個人主頁（再次點擊管理帳號）", "View Profile (Click again for account)"),
        "查看歌手简介与档案…": ("查看歌手簡介與檔案…", "View Artist Bio…"),
        "查看视频热评": ("查看影片熱評", "View Comments"),
        "查看评论…": ("查看評論…", "View Comments…"),
        "查看高清头像": ("查看高畫質頭像", "View HD Avatar"),
        "检查更新": ("檢查更新", "Check for Updates"),
        "汽水音乐云端已连接": ("汽水音樂雲端已連線", "Qipao Cloud Connected"),
        "汽水音效与均衡器": ("汽水音效與等化器", "Audio Studio & EQ"),
        "清除搜索": ("清除搜尋", "Clear Search"),
        "确定": ("確定", "OK"),
        "确定要删除本机歌单「%@」吗？": ("確定要刪除本機歌單「%@」嗎？", "Delete local playlist \"%@\"?"),
        "确定要删除歌单「%@」吗？": ("確定要刪除歌單「%@」嗎？", "Delete playlist \"%@\"?"),
        "确定要取消收藏「%@」吗？": ("確定要取消收藏「%@」嗎？", "Remove \"%@\" from Saved Playlists?"),
        "确定要移除该歌单吗？": ("確定要移除該歌單嗎？", "Remove this playlist?"),
        "红心收藏": ("紅心收藏", "Liked"),
        "纯听省电": ("純聽省電", "Audio Only"),
        "编辑歌单": ("編輯歌單", "Edit Playlist"),
        "编辑歌单资料…": ("編輯歌單資料…", "Edit Playlist…"),
        "请输入新歌单名称": ("請輸入新歌單名稱", "Enter playlist name"),
        "账号与会员权益…": ("帳號與會員權益…", "Account & VIP…"),
        "轻点开启听歌识曲": ("輕點開啟聽歌識曲", "Click to Start Listening"),
        "输入歌单名称，创建后将同步保存至汽水音乐云端。": (
            "輸入歌單名稱，建立後將同步儲存至汽水音樂雲端。",
            "Enter a name to create and sync this playlist to Qipao Cloud."
        ),
        "连播视频": ("連播影片", "Play All Videos"),
        "重命名歌单": ("重新命名歌單", "Rename Playlist"),
        "重命名歌单…": ("重新命名歌單…", "Rename Playlist…"),
        "该歌单暂无可播放曲目": ("該歌單暫無可播放曲目", "No playable tracks in this playlist"),
        "已删除本机歌单": ("已刪除本機歌單", "Local playlist deleted"),

        // Server AI Creation Statuses & Discover / Playlist-Square Categories
        "生成成功，请发布": ("產生成功，請發佈", "Ready to publish"),
        "生成成功": ("產生成功", "Generated"),
        "正在生成中": ("正在產生中", "Generating…"),
        "正在排队中": ("正在排隊中", "Queued…"),
        "每日推荐": ("每日推薦", "Daily Picks"),
        "官方": ("官方", "Official"),
        "睡前": ("睡前", "Bedtime"),
        "精品": ("精品", "Curated"),
        "精选": ("精選", "Featured"),
        "热歌": ("熱歌", "Hot Hits"),
        "新歌": ("新歌", "New Releases"),
        "经典": ("經典", "Classics"),
        "网络歌曲": ("網路歌曲", "Viral Hits"),
        "网络热歌": ("網路熱歌", "Viral Hits"),
        "抖音热歌": ("抖音熱歌", "Douyin Hits"),
        "抖音神曲": ("抖音神曲", "Douyin Anthems"),
        "慢摇": ("慢搖", "Slow Groove"),
        "车载DJ": ("車載DJ", "Driving DJ"),
        "广场舞": ("廣場舞", "Dance Fitness"),
        "运动": ("運動", "Workout"),
        "健身": ("健身", "Fitness"),
        "跑步": ("跑步", "Running"),
        "清晨": ("清晨", "Morning"),
        "夜晚": ("夜晚", "Night"),
        "深夜": ("深夜", "Late Night"),
        "下午茶": ("下午茶", "Afternoon Tea"),
        "咖啡馆": ("咖啡館", "Cafe"),
        "通勤": ("通勤", "Commute"),
        "地铁": ("地鐵", "Transit"),
        "散步": ("散步", "Stroll"),
        "旅行": ("旅行", "Travel"),
        "自驾": ("自駕", "Road Trip"),
        "露营": ("露營", "Camping"),
        "阅读": ("閱讀", "Reading"),
        "看书": ("看書", "Reading"),
        "写作业": ("寫作業", "Homework"),
        "办公": ("辦公", "Office"),
        "冥想": ("冥想", "Meditation"),
        "瑜伽": ("瑜伽", "Yoga"),
        "放松": ("放鬆", "Relax"),
        "解压": ("解壓", "Stress Relief"),
        "安静": ("安靜", "Quiet"),
        "孤独": ("孤獨", "Solitude"),
        "思念": ("思念", "Missing You"),
        "失恋": ("失戀", "Heartbreak"),
        "甜蜜": ("甜蜜", "Sweet"),
        "恋爱": ("戀愛", "Romance"),
        "浪漫": ("浪漫", "Romantic"),
        "快乐": ("快樂", "Happy"),
        "开心": ("開心", "Upbeat"),
        "治愈系": ("治癒系", "Healing"),
        "励志": ("勵志", "Uplifting"),
        "燃": ("燃", "Hype"),
        "燃曲": ("燃曲", "Hype"),
        "超燃": ("超燃", "Epic Hype"),
        "带感": ("帶感", "Groovy"),
        "复古": ("復古", "Retro"),
        "蒸汽波": ("蒸汽波", "Vaporwave"),
        "蓝调": ("藍調", "Blues"),
        "布鲁斯": ("布魯斯", "Blues"),
        "金属": ("金屬", "Metal"),
        "朋克": ("龐克", "Punk"),
        "独立": ("獨立", "Indie"),
        "另类": ("另類", "Alternative"),
        "后摇": ("後搖", "Post-Rock"),
        "迷幻": ("迷幻", "Psychedelic"),
        "雷鬼": ("雷鬼", "Reggae"),
        "拉丁": ("拉丁", "Latin"),
        "乡村": ("鄉村", "Country"),
        "世界音乐": ("世界音樂", "World"),
        "新世纪": ("新世紀", "New Age"),
        "器乐": ("器樂", "Instrumental"),
        "钢琴": ("鋼琴", "Piano"),
        "吉他": ("吉他", "Guitar"),
        "小提琴": ("小提琴", "Violin"),
        "大提琴": ("大提琴", "Cello"),
        "萨克斯": ("薩克斯風", "Saxophone"),
        "古筝": ("古箏", "Guzheng"),
        "琵琶": ("琵琶", "Pipa"),
        "二胡": ("二胡", "Erhu"),
        "笛子": ("笛子", "Flute"),
        "儿歌": ("兒歌", "Kids"),
        "亲子": ("親子", "Family"),
        "胎教": ("胎教", "Prenatal"),
        "游戏": ("遊戲", "Gaming"),
        "动漫": ("動漫", "Anime"),
        "二次元": ("二次元", "Anime & ACG"),
        "综艺": ("綜藝", "Variety"),
        "影视": ("影視", "Soundtracks"),
        "原声": ("原聲", "OST"),
        "背景音乐": ("背景音樂", "BGM"),
        "白噪音": ("白噪音", "White Noise"),
        "雨声": ("雨聲", "Rain"),
        "80后": ("80後", "80s Born"),
        "90后": ("90後", "90s Born"),
        "00后": ("00後", "00s Born"),
        "70年代": ("70年代", "70s"),
        "80年代": ("80年代", "80s"),
        "90年代": ("90年代", "90s"),
        "00年代": ("00年代", "2000s"),
        "国语": ("國語", "Mandarin"),
        "闽南语": ("閩南語", "Hokkien"),
        "泰语": ("泰語", "Thai"),
        "俄语": ("俄語", "Russian"),
        "法语": ("法語", "French"),
        "西语": ("西語", "Spanish"),
        "德语": ("德語", "German"),
        "纯享": ("純享", "Pure Audio"),
        "翻唱": ("翻唱", "Covers"),
        "现场": ("現場", "Live"),
        "合唱": ("合唱", "Chorus & Duets"),
        "女声": ("女聲", "Female Vocals"),
        "男声": ("男聲", "Male Vocals"),
        "烟嗓": ("煙嗓", "Raspy Vocals")
    ]
}

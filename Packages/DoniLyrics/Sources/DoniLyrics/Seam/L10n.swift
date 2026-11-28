import Foundation
import Support

/// 3-language (`简体中文`, `繁體中文`, `English`) localization seam for `DoniLyrics`.
public enum L10n {
    private static let strings: [String: String] = [
        "ui.common.cancel": "取消",
        "ui.common.custom": "自定义",
        "ui.common.off": "关闭",
        "ui.common.replace": "替换",
        "ui.common.spoken_separator": "、",
        "ui.common.title_detail_separator": " — ",
        "ui.desktop.lyrics.unavailable": "暂无歌词",
        "ui.desktop.lyrics.current_unavailable": "当前歌曲暂无歌词",
        "ui.lyrics.accessibility.romanization": "罗马音：%@",
        "ui.lyrics.accessibility.translation": "翻译：%@",
        "ui.lyrics.browse_focus": "正在查看此行",
        "ui.lyrics.current_browse_focus": "正在播放，正在查看此行",
        "ui.lyrics.empty": "暂无歌词",
        "ui.lyrics.interaction_disabled_hint": "歌词交互已在设置中关闭",
        "ui.lyrics.loading": "正在加载歌词…",
        "ui.lyrics.long_press_share_hint": "长按分享此句歌词",
        "ui.lyrics.share.character_count": "%ld / %ld 字",
        "ui.lyrics.share.character_limit_message": "所选歌词超过 %ld 字上限，无法分享。",
        "ui.lyrics.share.excerpt": "歌词摘录：%@",
        "ui.lyrics.share.excerpt_song": "歌词摘录 · %@",
        "ui.lyrics.share.none_selected": "未选择歌词",
        "ui.lyrics.share.replace_confirmation": "要替换之前选择的歌词吗？",
        "ui.lyrics.share.select_hint": "点击任意一行歌词进行分享",
        "ui.lyrics.share.selected_lines": "已选择 %ld 行歌词",
        "ui.lyrics.share.title": "分享歌词",
        "ui.lyrics.tap_seek_hint": "点击跳转到此句",
        "ui.lyrics.tap_seek_long_press_share": "点击跳转到此句；长按分享歌词",
        "ui.player.now_playing": "正在播放",
        "ui.settings.font_weight.bold": "粗体",
        "ui.settings.font_weight.heavy": "特粗",
        "ui.settings.font_weight.light": "细体",
        "ui.settings.font_weight.medium": "中等",
        "ui.settings.font_weight.regular": "常规",
        "ui.settings.font_weight.semibold": "半粗",
        "ui.settings.lyrics.auxiliary.all_lines": "显示全部翻译",
        "ui.settings.lyrics.auxiliary.focused_line": "仅当前句显示翻译",
        "ui.settings.lyrics.interlude.automatic": "自动（含 LRC 间奏估算）",
        "ui.settings.lyrics.interlude.automatic.detail": "优先使用逐字精准时间戳，并对普通 LRC 歌词智能估算间奏。",
        "ui.settings.lyrics.interlude.hidden.detail": "隐藏前奏与间奏圆点动画。",
        "ui.settings.lyrics.interlude.precise": "仅精准时间轴",
        "ui.settings.lyrics.interlude.precise.detail": "仅根据逐字音节结束时间显示器乐间奏。",
        "ui.settings.lyrics.lift.character": "逐字上浮",
        "ui.settings.lyrics.lift.word": "逐词上浮",
        "ui.settings.lyrics.long_syllable.character": "按字检测长音",
        "ui.settings.lyrics.long_syllable.word": "按词检测长音",
        "ui.settings.lyrics.motion_preset.apple_music_26": "Apple Music 26",
        "ui.settings.lyrics.motion_preset.apple_music_26.mobile_detail": "采用原生流体排版、透明度与逐行弹簧跟随曲线。",
        "ui.settings.lyrics.motion_preset.custom.detail": "使用自定义排版、焦点与弹簧参数。"
    ]

    public static func string(_ key: String, comment: StaticString? = nil) -> String {
        guard let base = strings[key] else { return key }
        return QishuiL10n.s(base)
    }

    public static func format(_ key: String, _ arguments: CVarArg...) -> String {
        guard let base = strings[key] else { return key }
        return QishuiL10n.format(base, arguments)
    }

    public static func joined(_ values: [String], separatorKey: String) -> String {
        values.joined(separator: string(separatorKey))
    }
}

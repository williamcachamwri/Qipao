import SwiftUI
import Support

struct LyricsShareSheet: View {
    let payload: LyricSharePayload
    let artwork: QipaoImage?
    let onComplete: (Bool) -> Void

    var body: some View {
        SystemShareSheet(
            activityItems: activityItems,
            onComplete: onComplete
        )
    }

    private var activityItems: [Any] {
        #if os(iOS)
        [
            LyricShareURLActivityItemSource(
                payload: payload,
                artwork: artwork
            ),
            LyricShareTextActivityItemSource(payload: payload),
        ]
        #else
        // 向桌面端原生分享面板直接提供歌曲链接与所选歌词文本。
        [payload.songURL as NSURL, payload.originalLyricsText as NSString]
        #endif
    }
}

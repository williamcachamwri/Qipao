import SwiftUI

/// The app's mark rendered with Apple's 22.5% continuous superellipse icon mask.
struct DoniLogo: View {
    var side: CGFloat = 72

    var body: some View {
        Image("DoniMark")
            .resizable()
            .interpolation(.high)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
            .accessibilityLabel("汽水音乐")
    }
}

enum AppAbout {
    static let copyright = "© 2026 Le Vinh Khang (@williamcachamwri)"
    static let telegramHandle = "@williamcachamwri"
    static let telegramURL = URL(string: "https://t.me/w1lliamcachamwri")!

    struct Licence: Identifiable {
        let name: String
        let licence: String
        var id: String { name }
    }

    static let licences: [Licence] = [
        Licence(name: "汽水音乐 macOS 原生客户端（Liquid Glass 设计系统）", licence: "GPL-3.0"),
        Licence(name: "QishuiCore Swift 6 + CENC 音频引擎", licence: "MIT"),
        Licence(name: "SQLite3 本地资料库", licence: "Public Domain"),
        Licence(name: "CommonCrypto / Security / CoreAudio", licence: "Apple SDK"),
        Licence(name: "汽水逐字 KRC · LRCLIB · AMLL · 网易云 · QQ 音乐", licence: "歌词数据源")
    ]
}

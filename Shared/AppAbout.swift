import SwiftUI

/// The app's mark rendered with Apple's 22.5% continuous superellipse icon mask.
struct QipaoLogo: View {
    var side: CGFloat = 72

    var body: some View {
        Image("QipaoMark")
            .resizable()
            .interpolation(.high)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
            .accessibilityLabel(tr("气泡音"))
    }
}

enum AppAbout {
    static let copyright = "© 2026 Le Vinh Khang (@williamcachamwri)"
    static let telegramHandle = "@williamcachamwri"
    static let telegramURL = URL(string: "https://t.me/w1lliamcachamwri")!

    struct Licence: Identifiable {
        let nameKey: String
        let licenceKey: String
        var id: String { nameKey }
        var name: String { tr(nameKey) }
        var licence: String { tr(licenceKey) }
    }

    static let licences: [Licence] = [
        Licence(nameKey: "气泡音 macOS 原生客户端（Liquid Glass 设计系统）", licenceKey: "GPL-3.0"),
        Licence(nameKey: "QipaoCore Swift 6 + CENC 音频引擎", licenceKey: "MIT"),
        Licence(nameKey: "Sparkle 2 原生自动更新框架", licenceKey: "MIT"),
        Licence(nameKey: "SQLite3 本地资料库", licenceKey: "Public Domain"),
        Licence(nameKey: "CommonCrypto / Security / CoreAudio", licenceKey: "Apple SDK"),
        Licence(nameKey: "汽水逐字 KRC · LRCLIB · AMLL · 网易云 · QQ 音乐", licenceKey: "歌词数据源")
    ]
}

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
            .accessibilityLabel("Doni · Qishui Music")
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
        Licence(name: "Doni macOS UI & Design System", licence: "GPL-3.0"),
        Licence(name: "QishuiCore Native Swift 6 + CENC Engine", licence: "MIT"),
        Licence(name: "SQLite3", licence: "Public Domain"),
        Licence(name: "CommonCrypto / Security / CoreAudio", licence: "Apple SDK"),
        Licence(name: "Qishui KRC · LRCLIB · AMLL · NetEase · QQ Music", licence: "Lyrics Providers")
    ]
}

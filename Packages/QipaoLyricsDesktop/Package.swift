// swift-tools-version:6.0
import PackageDescription

// 桌面端高帧率同步歌词渲染包，复用核心歌词数据模型与时间轴算法并独立封装桌面视图。
let package = Package(
    name: "QipaoLyricsDesktop",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "QipaoLyricsDesktop", targets: ["QipaoLyricsDesktop"])
    ],
    dependencies: [
        .package(name: "Support", path: "../Support"),
        .package(name: "QipaoLyrics", path: "../QipaoLyrics")
    ],
    targets: [
        .target(
            name: "QipaoLyricsDesktop",
            dependencies: [
                .product(name: "Support", package: "Support"),
                .product(name: "QipaoLyrics", package: "QipaoLyrics")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)

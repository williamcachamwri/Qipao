// swift-tools-version:6.0
import PackageDescription

// 独立封装歌词核心解析与同步渲染模块，隔离不同语言并发检查模式。
let package = Package(
    name: "QipaoLyrics",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "QipaoLyrics", targets: ["QipaoLyrics"])
    ],
    dependencies: [
        .package(name: "Support", path: "../Support")
    ],
    targets: [
        .target(
            name: "QipaoLyrics",
            dependencies: [
                .product(name: "Support", package: "Support")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)

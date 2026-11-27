// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TelegramDesignSystem",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "TelegramDesignSystem", targets: ["TelegramDesignSystem"])
    ],
    targets: [
        .target(name: "TelegramDesignSystem"),
        .testTarget(name: "TelegramDesignSystemTests", dependencies: ["TelegramDesignSystem"])
    ]
)

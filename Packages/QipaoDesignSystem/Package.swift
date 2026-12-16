// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "QipaoDesignSystem",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "QipaoDesignSystem", targets: ["QipaoDesignSystem"])
    ],
    targets: [
        .target(name: "QipaoDesignSystem"),
        .testTarget(name: "QipaoDesignSystemTests", dependencies: ["QipaoDesignSystem"])
    ]
)

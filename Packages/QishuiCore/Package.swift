// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "QishuiCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "QishuiCore", targets: ["QishuiCore"]),
        .library(name: "QishuiNativeBridge", targets: ["QishuiNativeBridge"])
    ],
    dependencies: [
        .package(name: "DoniLyrics", path: "../DoniLyrics"),
        .package(name: "Support", path: "../Support")
    ],
    targets: [
        .target(
            name: "QishuiNativeBridge",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("include")
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .target(
            name: "QishuiCore",
            dependencies: [
                "QishuiNativeBridge",
                .product(name: "DoniLyrics", package: "DoniLyrics"),
                .product(name: "Support", package: "Support")
            ],
            resources: [
                .copy("Resources/SecurityHost"),
                .copy("Resources/QishuiEmojis")
            ],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("WebKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreImage")
            ]
        ),
        .testTarget(
            name: "QishuiCoreTests",
            dependencies: ["QishuiCore"]
        )
    ],
    cxxLanguageStandard: .cxx17
)

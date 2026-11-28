// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "QipaoCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "QipaoCore", targets: ["QipaoCore"]),
        .library(name: "QipaoNativeBridge", targets: ["QipaoNativeBridge"])
    ],
    dependencies: [
        .package(name: "QipaoLyrics", path: "../QipaoLyrics"),
        .package(name: "Support", path: "../Support")
    ],
    targets: [
        .target(
            name: "QipaoNativeBridge",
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
            name: "QipaoCore",
            dependencies: [
                "QipaoNativeBridge",
                .product(name: "QipaoLyrics", package: "QipaoLyrics"),
                .product(name: "Support", package: "Support")
            ],
            resources: [
                .copy("Resources/SecurityHost"),
                .copy("Resources/QipaoEmojis")
            ],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("WebKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreImage")
            ]
        ),
        .testTarget(
            name: "QipaoCoreTests",
            dependencies: ["QipaoCore"]
        )
    ],
    cxxLanguageStandard: .cxx17
)

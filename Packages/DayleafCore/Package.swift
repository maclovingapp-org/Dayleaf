// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DayleafCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "DayleafCore", targets: ["DayleafCore"]),
    ],
    targets: [
        .target(
            name: "DayleafCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "DayleafCoreTests",
            dependencies: ["DayleafCore"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

// MosaicCore holds everything that is not SwiftUI: models, the payload envelope,
// identity, the GRDB store, settings, networking and the sync client. It builds
// and tests on macOS (`swift test`), which is the fast lane in docs/ios-plan.md.
let package = Package(
    name: "MosaicCore",
    platforms: [
        .iOS("26.0"),
        .macOS("14.0"),
    ],
    products: [
        .library(name: "MosaicCore", targets: ["MosaicCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "MosaicCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .testTarget(
            name: "MosaicCoreTests",
            dependencies: ["MosaicCore"]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GlassBridgeKit",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "GlassBridgeKit", targets: ["GlassBridgeKit"]),
    ],
    targets: [
        .target(name: "GlassBridgeKit"),
        .testTarget(name: "GlassBridgeKitTests", dependencies: ["GlassBridgeKit"]),
    ]
)

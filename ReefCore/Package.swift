// swift-tools-version: 6.2
// ReefCore: pure calculation logic of the ReefVista app (no UI), with unit tests.
import PackageDescription

let package = Package(
    name: "ReefCore",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [.library(name: "ReefCore", targets: ["ReefCore"])],
    targets: [
        .target(name: "ReefCore"),
        .testTarget(name: "ReefCoreTests", dependencies: ["ReefCore"]),
    ]
)

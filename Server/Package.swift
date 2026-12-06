// swift-tools-version: 6.2
// reefserver: web server for ReefVista (SQLite + JSON API + web app). Builds on macOS and Linux.
import PackageDescription

let package = Package(
    name: "ReefServer",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../ReefCore"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        // Linux only: SHA-256 and PBKDF2 (on macOS CryptoKit/CommonCrypto). Already part of Hummingbird's dependency graph.
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"6.0.0"),
    ],
    targets: [
        .target(name: "ReefServerLib", dependencies: [
            .product(name: "ReefCore", package: "ReefCore"),
            .product(name: "Hummingbird", package: "hummingbird"),
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
            .product(name: "_CryptoExtras", package: "swift-crypto", condition: .when(platforms: [.linux])),
            .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            .target(name: "CZlib", condition: .when(platforms: [.linux])),
        ]),
        // Linux only: system SQLite and zlib (on macOS the SDK modules SQLite3 and Compression).
        .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
        .systemLibrary(name: "CZlib", providers: [.apt(["zlib1g-dev"])]),
        .executableTarget(name: "reefserver", dependencies: ["ReefServerLib"]),
        .testTarget(name: "ReefServerTests", dependencies: [
            "ReefServerLib",
            .product(name: "HummingbirdTesting", package: "hummingbird"),
        ], resources: [.copy("Fixtures")]),
    ]
)

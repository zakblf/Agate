// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VaultKit",
    defaultLocalization: "en",
    platforms: [
        .macOS("26.0"),
        .iOS("26.0"),
    ],
    products: [
        // Linked into the Mac app: loading a library of its own cost
        // 10 to 17 ms at launch.
        .library(name: "VaultKit", targets: ["VaultKit"]),
        // Dynamic, for the iPhone app and its Share extension: one copy,
        // in the app's Frameworks, rather than each carrying its own
        // (about 5 MB, with GRDB and Yams).
        .library(name: "VaultKitShared", type: .dynamic, targets: ["VaultKit"]),
        // Agate's tools for an AI, over MCP (docs/mcp.md).
        .executable(name: "agate-mcp", targets: ["AgateMCP"]),
    ],
    dependencies: [
        // One version each: a new one comes in once read and tested, never
        // by itself in a build.
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
        .package(url: "https://github.com/jpsim/Yams.git", exact: "5.4.0"),
    ],
    targets: [
        .target(
            name: "VaultKit",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Yams", package: "Yams"),
            ],
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "AgateMCP",
            dependencies: ["VaultKit"]
        ),
        .testTarget(
            name: "VaultKitTests",
            dependencies: ["VaultKit"]
        ),
    ]
)

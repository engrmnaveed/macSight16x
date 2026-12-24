// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightUpdates",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightUpdates", targets: ["SightUpdates"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightExplain"),
        // The rules for updates, which this package carries out with the library (`UpdaterService`).
        .package(path: "../SightPresentation"),
    ],
    targets: [
        .target(
            name: "SightUpdates",
            dependencies: [
                "Sparkle",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightExplain", package: "SightExplain"),
                .product(name: "SightPresentation", package: "SightPresentation"),
            ],
            swiftSettings: strictSettings
        ),
        // App only (architecture §3). The archive its publisher builds for one release, pinned by its SHA-256 here: any
        // other bytes at that address stop the build. Scripts/check-imports.swift holds the same address and digest;
        // docs/engineering/updates.md records why this release, its license and how the pin is moved.
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
        ),
        .testTarget(
            name: "SightUpdatesTests",
            dependencies: [
                "SightUpdates",
                "Sparkle",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightExplain", package: "SightExplain"),
                .product(name: "SightPresentation", package: "SightPresentation"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightActors",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightActorsCore", targets: ["SightActorsCore"]),
        .library(name: "SightActorsSessions", targets: ["SightActorsSessions"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
    ],
    targets: [
        .target(
            name: "SightActorsCore",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightActorsCoreTests",
            dependencies: [
                "SightActorsCore",
                .product(name: "SightCore", package: "SightCore"),
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "SightActorsSessions",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                "SightActorsCore",
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightActorsSessionsTests",
            dependencies: [
                "SightActorsSessions",
                "SightActorsCore",
                .product(name: "SightCore", package: "SightCore"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

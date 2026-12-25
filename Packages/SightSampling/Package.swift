// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

/// Two targets, so that the compiler holds the boundary (architecture §16.9): `SightSampling` is the pure pass, the
/// scheduler, the gap rules and the seams, and reads nothing of the Mac; `SightSamplingLive` holds the live readers
/// behind the seams, the only code that calls the system. The live target depends on the pure one, never the other way
/// round, so pure code cannot call a live reader or reach the system through one.
let package = Package(
    name: "SightSampling",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightSampling", targets: ["SightSampling"]),
        .library(name: "SightSamplingLive", targets: ["SightSamplingLive"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightNet"),
        .package(path: "../SightActors"),
    ],
    targets: [
        .target(
            name: "SightSampling",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "SightSamplingLive",
            dependencies: [
                "SightSampling",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightActorsCore", package: "SightActors"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightSamplingTests",
            dependencies: [
                "SightSampling",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                // For the tests alone, which run the session engine on what the sampler tells (architecture §3).
                .product(name: "SightActorsSessions", package: "SightActors"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightSamplingLiveTests",
            dependencies: [
                "SightSamplingLive",
                "SightSampling",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

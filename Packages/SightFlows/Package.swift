// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

/// The flow pipeline (M2-07, architecture §3) and its model: the values it hands the store and a reader gets back, the
/// rules that key an actor and a destination and say whose far ends are not stored, and the store's side of the seam as
/// a protocol. No file, no system call, no database, and no clock but the one the pipeline is handed
/// (`Scripts/check-imports.swift` holds it to that).
let package = Package(
    name: "SightFlows",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightFlows", targets: ["SightFlows"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightNet"),
        .package(path: "../SightActors"),
    ],
    targets: [
        .target(
            name: "SightFlows",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightFlowsTests",
            dependencies: [
                "SightFlows",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

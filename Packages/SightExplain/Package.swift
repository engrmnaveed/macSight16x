// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightExplain",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightExplain", targets: ["SightExplain"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightActors"),
        .package(path: "../SightFlows"),
        .package(path: "../SightNet"),
        .package(path: "../SightPolicy"),
        .package(path: "../SightVitals"),
    ],
    targets: [
        .target(
            name: "SightExplain",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
                .product(name: "SightFlows", package: "SightFlows"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightPolicy", package: "SightPolicy"),
                .product(name: "SightVitals", package: "SightVitals"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightExplainTests",
            dependencies: [
                "SightExplain",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
                .product(name: "SightFlows", package: "SightFlows"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightPolicy", package: "SightPolicy"),
                .product(name: "SightVitals", package: "SightVitals"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

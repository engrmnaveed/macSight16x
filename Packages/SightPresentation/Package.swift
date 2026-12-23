// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightPresentation",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightPresentation", targets: ["SightPresentation"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightVitals"),
        .package(path: "../SightExplain"),
        .package(path: "../SightUI"),
        // The holds that wait and what an answer changes. The tests also make connections with its verdicts and keys.
        .package(path: "../SightPolicy"),
        // Tests only: the sample hour, to check the meter against it. The library never links demo mode.
        .package(path: "../SightDemo"),
        // Tests only: the public suffix list the activity feed's tests make their sentence context with.
        .package(path: "../SightNet"),
        // Tests only: the agent registry the sample day's activity names its agents by, as the app does.
        .package(path: "../SightActors"),
    ],
    targets: [
        .target(
            name: "SightPresentation",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightVitals", package: "SightVitals"),
                .product(name: "SightExplain", package: "SightExplain"),
                .product(name: "SightUI", package: "SightUI"),
                .product(name: "SightPolicy", package: "SightPolicy"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightPresentationTests",
            dependencies: [
                "SightPresentation",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightVitals", package: "SightVitals"),
                .product(name: "SightExplain", package: "SightExplain"),
                .product(name: "SightUI", package: "SightUI"),
                .product(name: "SightDemo", package: "SightDemo"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightPolicy", package: "SightPolicy"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

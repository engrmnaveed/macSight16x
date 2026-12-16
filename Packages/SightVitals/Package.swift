// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightVitals",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightVitals", targets: ["SightVitals"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
    ],
    targets: [
        .target(
            name: "SightVitals",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightVitalsTests",
            dependencies: [
                "SightVitals",
                .product(name: "SightCore", package: "SightCore"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

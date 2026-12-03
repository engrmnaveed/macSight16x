// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightUI",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightUI", targets: ["SightUI"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
    ],
    targets: [
        .target(
            name: "SightUI",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightUITests",
            dependencies: ["SightUI"],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

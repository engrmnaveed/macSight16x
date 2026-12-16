// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightCapture",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightCapture", targets: ["SightCapture"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightNet"),
    ],
    targets: [
        .target(
            name: "SightCapture",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightCaptureTests",
            dependencies: [
                "SightCapture",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

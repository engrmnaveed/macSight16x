// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// The same strict settings as the Sight packages: Swift 6 language mode (complete concurrency
/// checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

/// The traffic lab: a developer tool that makes connections of its own on the loopback address and holds what the
/// sampling provider says of them, and of who made them, against what the lab knows. It links Sight's own packages and
/// no third-party code. It is not part of the app.
let package = Package(
    name: "traffic-lab",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "traffic-lab", targets: ["traffic-lab"]),
    ],
    dependencies: [
        .package(path: "../../Packages/SightCore"),
        .package(path: "../../Packages/SightNet"),
        .package(path: "../../Packages/SightActors"),
        .package(path: "../../Packages/SightSampling"),
        .package(path: "../../Packages/SightFlows"),
    ],
    targets: [
        .target(
            name: "TrafficLab",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
                .product(name: "SightSampling", package: "SightSampling"),
                .product(name: "SightSamplingLive", package: "SightSampling"),
                .product(name: "SightFlows", package: "SightFlows"),
            ],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "traffic-lab",
            dependencies: ["TrafficLab"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "TrafficLabTests",
            dependencies: [
                "TrafficLab",
                // Its program is what the live test's stand-ins run.
                "traffic-lab",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightSampling", package: "SightSampling"),
                .product(name: "SightSamplingLive", package: "SightSampling"),
            ],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

// Made up.

let package = Package(
    name: "s6-es",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "S6Shared",
            path: "Shared",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .target(
            name: "S6Client",
            dependencies: ["S6Shared"],
            path: "Client/Core",
            swiftSettings: [
                .define("SIGHT_NOTIFY_ONLY"),
                .treatAllWarnings(as: .error),
            ],
            linkerSettings: [.linkedLibrary("bsm")]
        ),
        .target(
            name: "S6ClientSystem",
            dependencies: ["S6Client", "S6Shared"],
            path: "Client/System",
            exclude: ["main.swift"],
            swiftSettings: [
                .define("SIGHT_NOTIFY_ONLY"),
                .treatAllWarnings(as: .error),
            ],
            linkerSettings: [.linkedLibrary("EndpointSecurity"), .linkedLibrary("bsm")]
        ),
        .testTarget(
            name: "S6SharedTests",
            dependencies: ["S6Shared"],
            path: "Tests/S6SharedTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "S6ClientTests",
            dependencies: ["S6Client", "S6Shared"],
            path: "Tests/S6ClientTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
    ],
    swiftLanguageModes: [.v6]
)

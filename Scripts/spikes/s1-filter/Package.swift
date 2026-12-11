// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Spike S1's shared code, as a package of its own so that it can be tested with `swift test` without building, let
/// alone loading, the extension. The Xcode project (project.yml) compiles the same files straight into the host and
/// the filter; nothing here is linked into either. Throwaway spike code, not product code.
let package = Package(
    name: "s1-filter",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "S1Shared",
            path: "Shared",
            swiftSettings: [
                // The same condition the filter is built with: without it, WatchVerdict.swift stops the build.
                .define("SIGHT_WATCH_ONLY"),
                .treatAllWarnings(as: .error),
            ],
            linkerSettings: [.linkedLibrary("bsm")]
        ),
        .testTarget(
            name: "S1SharedTests",
            dependencies: ["S1Shared"],
            path: "Tests/S1SharedTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
    ],
    swiftLanguageModes: [.v6]
)

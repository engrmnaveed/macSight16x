// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Spike S6's shared code, as a package of its own so that it can be tested with `swift test` with no Endpoint
/// Security client built, signed or loaded. The client (a later pass) compiles the same files straight into its own
/// target; nothing here is linked into it. Throwaway spike code, not product code. No dependency, and no system
/// module but Foundation (for the report's JSON).
let package = Package(
    name: "s6-es",
    platforms: [.macOS(.v26)],
    targets: [
        .target(
            name: "S6Shared",
            path: "Shared",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "S6SharedTests",
            dependencies: ["S6Shared"],
            path: "Tests/S6SharedTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// The package of a clean spike for Scripts/check-watch-only: made up, and never built. The check's self-test pins it
/// as it is, and every case that changes it must be refused.
let package = Package(
    name: "clean",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "Shared", path: "Shared"),
    ],
    swiftLanguageModes: [.v6]
)

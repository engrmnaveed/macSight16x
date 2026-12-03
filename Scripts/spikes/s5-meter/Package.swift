// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

// Spike S5 prototype: the 16-cell menu bar meter, drawn natively with AppKit and
// Core Graphics from fake data. A throwaway measuring tool, not product code.
// No dependencies. Needs no entitlement, no permission and no developer account.
let package = Package(
    name: "s5-meter",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "s5-meter",
            path: "Sources/s5-meter"
        ),
    ]
)

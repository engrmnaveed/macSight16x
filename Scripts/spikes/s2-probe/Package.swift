// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

// Spike S2 probe. A throwaway measuring tool, not product code.
// No dependencies. Runs as the logged-in user with no entitlement and no root.
let package = Package(
    name: "s2-probe",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "s2-probe",
            path: "Sources/s2-probe"
        ),
    ]
)

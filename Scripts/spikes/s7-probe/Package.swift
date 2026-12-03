// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

// Spike S7 probe. A throwaway measuring tool, not product code.
// No dependencies. Runs as the logged-in user with no entitlement.
let package = Package(
    name: "s7-probe",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "s7-probe",
            path: "Sources/s7-probe"
        ),
    ]
)

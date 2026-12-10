// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// The same strict settings as the Sight packages: Swift 6 language mode (complete concurrency
/// checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

/// The probe: a developer tool that reads, for the processes it is pointed at, the facts an agent
/// registry rule matches on. Foundation and system frameworks only. It is not part of the app.
let package = Package(
    name: "probe",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "probe", targets: ["probe"]),
    ],
    targets: [
        .target(
            name: "ProbeKit",
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "probe",
            dependencies: ["ProbeKit"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "ProbeKitTests",
            dependencies: ["ProbeKit"],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

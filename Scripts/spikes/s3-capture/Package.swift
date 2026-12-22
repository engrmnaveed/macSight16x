// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Spike S3's two ordinary-user tools and their tests. Throwaway spike code, not product code.
///
/// - `s3-lab` (Lab/) makes known traffic and writes down which of its processes used which ports: the truth.
/// - `s3-tally` (Tally/) reads a pcapng capture from its standard input, compares it with that truth and prints counts.
///   In a scoped run it also writes the lab's own packets to a sample file, through the pcapng code of `SightCapture`.
/// - `S3Shared` (Shared/) is what both use: the truth file, the kinds a report is made of, and the fixed names.
///
/// Neither tool captures a packet, opens a capture device or runs as root. What does (Apple's `tcpdump`, started by a
/// person on the test Mac) stands on the other side of a pipe. `SightCapture` is the one dependency, a local package.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "s3-capture",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "s3-lab", targets: ["S3Lab"]),
        .executable(name: "s3-tally", targets: ["S3Tally"]),
    ],
    dependencies: [
        .package(path: "../../../Packages/SightCapture"),
    ],
    targets: [
        .target(name: "S3Shared", path: "Shared", swiftSettings: strictSettings),
        .executableTarget(name: "S3Lab", dependencies: ["S3Shared"], path: "Lab", swiftSettings: strictSettings),
        .executableTarget(
            name: "S3Tally",
            dependencies: ["S3Shared", .product(name: "SightCapture", package: "SightCapture")],
            path: "Tally",
            swiftSettings: strictSettings
        ),
        // What both sets of tests use; no tool links it.
        .target(
            name: "S3TestSupport",
            dependencies: ["S3Shared"],
            path: "Tests/Support",
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "S3LabTests",
            dependencies: ["S3Lab", "S3Shared", "S3TestSupport"],
            path: "Tests/S3LabTests",
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "S3TallyTests",
            dependencies: [
                "S3Tally", "S3Shared", "S3TestSupport", .product(name: "SightCapture", package: "SightCapture"),
            ],
            path: "Tests/S3TallyTests",
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

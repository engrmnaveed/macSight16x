// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Spike S1's shared code, as a package of its own so that it can be tested with `swift test` without building, let
/// alone loading, the extension. The Xcode project (project.yml) compiles the same files straight into the host and
/// the filter; nothing here is linked into either. Throwaway spike code, not product code.
///
/// `S1HostClient` is the host's XPC client alone, so that its error paths can be tested with no filter: a connection
/// to a service name that does not exist. It reaches Shared/'s internal declarations with `@testable import`, which
/// needs a build with testing enabled, as `swift test` makes; the package is for the tests only.
///
/// `s1-lab` is the lab tool (Lab/), which makes known traffic on the test Mac. It reaches Shared/'s internal
/// declarations (`LabFixed`, the report's kinds, the XPC protocol) the same way, so the build script builds it with
/// testing enabled too. It is the one product, and the only code here that is not also in the Xcode project.
let package = Package(
    name: "s1-filter",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "s1-lab", targets: ["S1Lab"]),
    ],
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
        .target(
            name: "S1HostClient",
            dependencies: ["S1Shared"],
            path: "Host",
            // The rest of the host is the app, which only the Xcode project builds. Each file is named, so that a new
            // one makes `swift test` warn (and the build script stop) until it is placed on one side or the other.
            exclude: [
                "ExtensionRequestDelegate.swift",
                "GroupContainerCheck.swift",
                "HostApp.swift",
                "HostFacts.swift",
                "HostModel.swift",
                "HostView.swift",
                "ReportStore.swift",
            ],
            sources: ["FilterClient.swift"],
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .executableTarget(
            name: "S1Lab",
            dependencies: ["S1Shared"],
            path: "Lab",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "S1SharedTests",
            dependencies: ["S1Shared"],
            path: "Tests/S1SharedTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "S1HostClientTests",
            dependencies: ["S1HostClient", "S1Shared"],
            path: "Tests/S1HostClientTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
        .testTarget(
            name: "S1LabTests",
            dependencies: ["S1Lab", "S1Shared"],
            path: "Tests/S1LabTests",
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Spike S6's shared code and client, as a package of its own so that they can be tested with `swift test` with no
/// Endpoint Security client made, built, signed or loaded. The spike's project (a later part) compiles Shared/ and
/// Client/ straight into the extension, as one module; nothing here is linked into it. Throwaway spike code, not
/// product code. No dependency.
///
/// - `S6Shared`: the allowed events, the report and the classifiers (Foundation only, for the report's JSON).
/// - `S6Client`: Client/Core, the client's code that the tests reach: the message reader, the handler, the state's
///   lock, the controller, the report's writer (which the tests run on folders of their own), and the seam that stands
///   between them and Endpoint Security. It names the system's types and constants and calls none of its functions,
///   so it does not link the framework.
/// - `S6ClientSystem`: Client/System, the thin shell that calls the system: the real seam and the entry. It is
///   compiled, so that it is checked, but no test depends on it, so no test binary links it and no test can make a
///   client. Its `main.swift` is left out: only the spike's project builds a program.
///
/// `S6Client` and `S6ClientSystem` reach the declarations of the targets before them with `@testable import`, which
/// needs a build with testing enabled, as `swift test` makes: the package is for the tests only.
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
                // The same condition the extension is built with: without it, SystemEvents.swift stops the build.
                .define("SIGHT_NOTIFY_ONLY"),
                .treatAllWarnings(as: .error),
            ],
            // audit_token_to_pid and audit_token_to_pidversion live in libbsm.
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

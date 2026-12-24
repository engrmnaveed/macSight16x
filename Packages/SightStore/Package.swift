// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

/// Every Sight package uses the same strict settings: Swift 6 language mode
/// (complete concurrency checking) and every warning treated as an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SightStore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SightStore", targets: ["SightStore"]),
    ],
    dependencies: [
        .package(path: "../SightCore"),
        .package(path: "../SightVitals"),
        .package(path: "../SightNet"),
        .package(path: "../SightActors"),
        .package(path: "../SightFlows"),
        // Test only: what the pages are told of a stored day, and the sample day they are built on. SightStore itself
        // imports neither, and neither of them ever depends on SightStore (Scripts/check-imports.swift).
        .package(path: "../SightExplain"),
        .package(path: "../SightDemo"),
        // App only (architecture §3). Pinned to one release; docs/engineering/store.md records why and its license.
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
    ],
    targets: [
        .target(
            name: "SightStore",
            dependencies: [
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightVitals", package: "SightVitals"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
                .product(name: "SightFlows", package: "SightFlows"),
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            swiftSettings: strictSettings
        ),
        // Test only: a process the crash test kills part-way through a write. Never linked into the app.
        .executableTarget(
            name: "SightStoreCrashWriter",
            dependencies: [
                "SightStore",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightVitals", package: "SightVitals"),
                .product(name: "SightNet", package: "SightNet"),
            ],
            path: "Tests/SightStoreCrashWriter",
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "SightStoreTests",
            dependencies: [
                "SightStore",
                "SightStoreCrashWriter",
                .product(name: "SightCore", package: "SightCore"),
                .product(name: "SightVitals", package: "SightVitals"),
                .product(name: "SightNet", package: "SightNet"),
                .product(name: "SightActorsCore", package: "SightActors"),
                .product(name: "SightActorsSessions", package: "SightActors"),
                .product(name: "SightFlows", package: "SightFlows"),
                .product(name: "SightExplain", package: "SightExplain"),
                .product(name: "SightDemo", package: "SightDemo"),
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

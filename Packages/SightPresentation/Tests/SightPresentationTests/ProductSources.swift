// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The app's own sources and those of the packages this one is built from, as text, for the tests that look through
/// them.
///
/// `Scripts/check` tests a package in a folder that holds only the files the package may read. The packages below are
/// there because this one depends on them. The app's folder is there because of the line `Reads:` below, and so a
/// change to the app tests this package. Each folder has a number of files it must have, so that one that is there
/// only in part does not pass as read.
///
/// Not read, since every change to them would then test this package: `SightCapture`, `SightFlows`, `SightIPC`,
/// `SightSampling` and `SightStore`. This package does not depend on them, nor they on it.
enum ProductSources {
    // Reads: App

    /// A source: its path from the repository's top, and its text.
    struct File: Sendable {
        let path: String
        let text: String
    }

    /// A folder that has fewer sources than it must have, or none.
    struct TooFew: Error, CustomStringConvertible {
        let folder: String
        let found: Int
        var description: String {
            "only \(found) sources were found in \(folder)"
        }
    }

    /// Each folder, and how many sources it has at the least.
    static let folders: KeyValuePairs = [
        "App": 20,
        "Packages/SightActors/Sources": 100,
        "Packages/SightCore/Sources": 40,
        "Packages/SightDemo/Sources": 50,
        "Packages/SightExplain/Sources": 200,
        "Packages/SightNet/Sources": 50,
        "Packages/SightPolicy/Sources": 100,
        "Packages/SightPresentation/Sources": 80,
        "Packages/SightUI/Sources": 200,
        "Packages/SightVitals/Sources": 100,
    ]

    private static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightPresentationTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightPresentation
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    /// One file, by its path from the repository's top.
    static func file(_ path: String) throws -> File {
        try File(path: path, text: String(contentsOf: root.appending(path: path), encoding: .utf8))
    }

    /// Every Swift file of these folders, or of all of them. A name that is not on the list is an error too.
    static func files(in wanted: String...) throws -> [File] {
        for name in wanted where !folders.contains(where: { $0.key == name }) {
            throw TooFew(folder: name, found: 0)
        }
        return try folders.filter { wanted.isEmpty || wanted.contains($0.key) }.flatMap { folder, least in
            let paths = try FileManager.default
                .subpathsOfDirectory(atPath: root.appending(path: folder).path())
                .filter { $0.hasSuffix(".swift") }
            guard paths.count >= least else { throw TooFew(folder: folder, found: paths.count) }
            return try paths.sorted().map { try file("\(folder)/\($0)") }
        }
    }
}

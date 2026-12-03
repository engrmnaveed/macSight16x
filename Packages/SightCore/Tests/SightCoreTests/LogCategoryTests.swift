// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct LogCategoryTests {
    /// Every package under `Packages/` has a category with its name, and the only others are the app, the network
    /// filter and the helper. Adding or removing a package without its category fails here.
    @Test func `there is one category per package and one per process`() throws {
        let packages = try FileManager.default.contentsOfDirectory(atPath: Self.packagesURL.path).filter { name in
            FileManager.default.fileExists(atPath: Self.packagesURL.appending(path: "\(name)/Package.swift").path)
        }
        #expect(!packages.isEmpty)

        let names = Set(LogCategory.allCases.map(\.rawValue))
        #expect(Set(packages).subtracting(names).isEmpty, "packages with no category")
        #expect(names.subtracting(packages) == ["App", "NetworkFilter", "Helper"])
    }

    /// This file is `Packages/SightCore/Tests/SightCoreTests/LogCategoryTests.swift`, so dropping four path
    /// components leaves the `Packages` folder.
    private static let packagesURL: URL = {
        var url = URL(filePath: #filePath)
        for _ in 0 ..< 4 {
            url.deleteLastPathComponent()
        }
        return url
    }()
}

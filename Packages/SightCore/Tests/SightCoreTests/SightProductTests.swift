// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct SightProductTests {
    @Test func `bundle identifiers are well formed`() {
        let identifiers = [SightProduct.bundleIdentifierPrefix, SightProduct.appBundleIdentifier]
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        for identifier in identifiers {
            #expect(identifier.unicodeScalars.allSatisfy(allowed.contains), "\(identifier)")
            #expect(identifier.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty })
        }
        #expect(SightProduct.appBundleIdentifier.hasPrefix(SightProduct.bundleIdentifierPrefix))
    }

    @Test func `short name is part of the full name`() {
        #expect(SightProduct.name.hasSuffix(SightProduct.shortName))
    }

    /// `project.yml` names the product and the bundle identifier prefix once each.
    /// They must match the Swift constants, or the built app and the code disagree.
    @Test func `project spec matches the constants`() throws {
        let spec = try String(contentsOf: Self.projectSpecURL, encoding: .utf8)
        #expect(Self.values(of: "SIGHT_PRODUCT_NAME", in: spec) == [SightProduct.name])
        #expect(Self.values(of: "SIGHT_BUNDLE_ID_PREFIX", in: spec) == [SightProduct.bundleIdentifierPrefix])
    }

    /// This file is `Packages/SightCore/Tests/SightCoreTests/SightProductTests.swift`,
    /// so dropping five path components leaves the repository root.
    private static let projectSpecURL: URL = {
        var url = URL(filePath: #filePath)
        for _ in 0 ..< 5 {
            url.deleteLastPathComponent()
        }
        return url.appending(path: "project.yml")
    }()

    /// Every value given to `key` in a YAML file, with surrounding quotes removed.
    private static func values(of key: String, in yaml: String) -> [String] {
        yaml.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(key + ":") else { return nil }
            let value = trimmed.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

// Reads: SECURITY.md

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
        let spec = try String(contentsOf: Self.root.appending(path: "project.yml"), encoding: .utf8)
        #expect(Self.values(of: "SIGHT_PRODUCT_NAME", in: spec) == [SightProduct.name])
        #expect(Self.values(of: "SIGHT_BUNDLE_ID_PREFIX", in: spec) == [SightProduct.bundleIdentifierPrefix])
    }

    /// The security policy sends people to the same repository, so a move of it is made in both places.
    @Test func `the repository is the one the security policy names`() throws {
        let address = try #require(URL(string: SightProduct.repository))
        #expect(address.scheme == "https" && address.host() == "github.com")
        let policy = try String(contentsOf: Self.root.appending(path: "SECURITY.md"), encoding: .utf8)
        #expect(policy.contains("<\(SightProduct.repository)/security/"))
    }

    @Test func `new versions are downloaded from the same repository`() throws {
        let page = try #require(URL(string: SightProduct.downloadPage))
        #expect(page.absoluteString.hasPrefix(SightProduct.repository + "/"))
        #expect(page.pathComponents.suffix(2) == ["releases", "latest"])
    }

    /// This file is `Packages/SightCore/Tests/SightCoreTests/SightProductTests.swift`,
    /// so dropping five path components leaves the repository root.
    private static let root: URL = {
        var url = URL(filePath: #filePath)
        for _ in 0 ..< 5 {
            url.deleteLastPathComponent()
        }
        return url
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

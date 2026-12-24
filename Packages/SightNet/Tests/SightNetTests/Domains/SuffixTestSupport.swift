// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightNet
import Testing

/// Public suffix lists made in the test target. Names are from the reserved `example`, `test` and `invalid` names,
/// except where a rule under test needs a real public suffix.
enum SuffixFixture {
    static let beginICANN = "// ===BEGIN ICANN DOMAINS==="
    static let endICANN = "// ===END ICANN DOMAINS==="
    static let beginPrivate = "// ===BEGIN PRIVATE DOMAINS==="
    static let endPrivate = "// ===END PRIVATE DOMAINS==="

    /// A list's text with both sections, each line ended by a line feed.
    static func text(icann: [String], private privateRules: [String] = [], header: [String] = ["// A fixture."])
        -> String
    {
        (header + [beginICANN] + icann + [endICANN, ""] + [beginPrivate] + privateRules + [endPrivate])
            .map { $0 + "\n" }
            .joined()
    }

    static func bytes(icann: [String], private privateRules: [String] = []) -> [UInt8] {
        Array(text(icann: icann, private: privateRules).utf8)
    }

    /// The list read from fixture bytes, with no digest check.
    static func list(icann: [String], private privateRules: [String] = []) -> PublicSuffixList {
        PublicSuffixList(checkedBytes: bytes(icann: icann, private: privateRules))
    }

    /// Why the reader refuses these bytes, or `nil` if it reads them.
    static func refusal(_ bytes: [UInt8]) -> PublicSuffixRefusal? {
        do {
            _ = try SuffixListReader.read(bytes)
            return nil
        } catch {
            return error
        }
    }

    static func refusal(icann: [String], private privateRules: [String] = []) -> PublicSuffixRefusal? {
        refusal(bytes(icann: icann, private: privateRules))
    }

    /// A label in Unicode, encoded as the list's reader encodes it.
    static func encoded(_ label: String) throws -> String {
        let output = try #require(Punycode.encode(label.unicodeScalars.map(\.value), maximumBytes: 59))
        return "xn--" + asciiText(output)
    }

    /// A label as ASCII: as it is, or `xn--` and its Punycode if it has a code point past ASCII. Empty if it does not
    /// fit in a label.
    static func asciiLabel(_ label: Substring) -> [UInt8] {
        let scalars = label.unicodeScalars.map(\.value)
        guard scalars.contains(where: { $0 >= 0x80 }) else { return Array(label.utf8) }
        return Array("xn--".utf8) + (Punycode.encode(scalars, maximumBytes: 59) ?? [])
    }
}

/// A host and its registrable domain under the ICANN section and under both sections, as `registrable` gives them.
struct RegistrableCase: Sendable, CustomTestStringConvertible {
    let host: String
    let icannOnly: String
    let both: String

    init(_ host: String, _ icannOnly: String, _ both: String) {
        self.host = host
        self.icannOnly = icannOnly
        self.both = both
    }

    var testDescription: String {
        host
    }
}

/// The bundled list, read from this checkout.
enum BundledList {
    /// The root of this checkout.
    static let repositoryRoot = URL(filePath: #filePath)
        .deletingLastPathComponent() // Domains
        .deletingLastPathComponent() // SightNetTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightNet
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    static let path = "Resources/Registry/public_suffix_list.dat"

    /// The file's bytes, exactly as they are on disk. If it is not there, the test that asks first fails.
    static let bytes: [UInt8] = {
        do {
            return try [UInt8](Data(contentsOf: repositoryRoot.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
            return []
        }
    }()

    /// The file as text. It is UTF-8; the reader's tests check that.
    static let text = String(validating: bytes, as: UTF8.self) ?? ""

    /// The bundled list read with no digest check. The digest has its own test.
    static let list = PublicSuffixList(checkedBytes: bytes)
}

/// The registrable domain as text, `"(none)"`, or `"(not known)"`, so a table can state it in one column.
func registrable(_ list: PublicSuffixList, _ text: String, _ sections: PublicSuffixSections = .icannAndPrivate)
    throws -> String
{
    switch try list.registrableDomain(of: host(text), in: sections) {
    case let .domain(domain): domain.untrusted
    case .none: "(none)"
    case .notKnown: "(not known)"
    }
}

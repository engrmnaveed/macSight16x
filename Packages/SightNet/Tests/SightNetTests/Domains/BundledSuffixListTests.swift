// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightCore
@testable import SightNet
import Testing

/// The bundled list, read from this checkout: its digest, what the reader makes of it, and the checks on its Unicode
/// labels that the app leaves to this test so that it needs no Unicode tables at run time.
@Suite("Bundled public suffix list")
struct BundledSuffixListTests {
    static var sha256: [UInt8] {
        Array(SHA256.hash(data: BundledList.bytes))
    }

    @Test func `the file's digest is the one compiled in, and its version and commit lines match`() throws {
        try #require(!BundledList.bytes.isEmpty, "the bundled file was not found in this checkout")
        #expect(Self.sha256 == PublicSuffixList.bundledSHA256)
        let lines = BundledList.text.split(separator: "\n")
        #expect(lines.contains { $0 == "// VERSION: \(PublicSuffixList.bundledVersion)" })
        #expect(lines.contains { $0 == "// COMMIT: \(PublicSuffixList.bundledCommit)" })
    }

    @Test func `the bundled list is read with its digest, and every rule is kept`() throws {
        let list = PublicSuffixList(bundled: BundledList.bytes, sha256: Self.sha256)
        #expect(list.refusal == nil)
        // The counts destinations.md §1.2 records for this copy.
        #expect(list.ruleCount == 10575)
        let rules = try SuffixListReader.read(BundledList.bytes)
        #expect(rules.count { $0.kind == .wildcard } == 326)
        #expect(rules.count { $0.kind == .exception } == 8)
        #expect(rules.count { $0.section == .privateDomains } > 0)
    }

    @Test func `with any other digest the bundled list is refused, and gives no registrable domains`() throws {
        var wrong = Self.sha256
        wrong[31] ^= 1
        let refused = PublicSuffixList(bundled: BundledList.bytes, sha256: wrong)
        #expect(refused.refusal == .digestMismatch)
        #expect(try registrable(refused, "www.example.co.uk") == "(not known)")
        #expect(PublicSuffixList(bundled: BundledList.bytes, sha256: Self.sha256.prefix(31)).refusal == .digestMismatch)
        #expect(PublicSuffixList(bundled: BundledList.bytes, sha256: []).refusal == .digestMismatch)
    }

    @Test func `the digest is checked before the file is read`() {
        // A file the reader would refuse for its size is refused for its digest, which comes first.
        let huge = [UInt8](repeating: 0x0A, count: PublicSuffixLimits.fileBytes + 1)
        var wrong = Self.sha256
        wrong[0] ^= 0x80
        #expect(PublicSuffixList(bundled: huge, sha256: wrong).refusal == .digestMismatch)
        #expect(PublicSuffixList(bundled: huge, sha256: Self.sha256).refusal == .tooLarge)
    }

    /// Rules that have been in the list for many years, with the registrable domain each gives.
    static let stable: [RegistrableCase] = [
        RegistrableCase("www.example.com", "example.com", "example.com"),
        RegistrableCase("example.com", "example.com", "example.com"),
        RegistrableCase("com", "(none)", "(none)"),
        RegistrableCase("www.example.co.uk", "example.co.uk", "example.co.uk"),
        RegistrableCase("co.uk", "(none)", "(none)"),
        RegistrableCase("example.github.io", "github.io", "example.github.io"),
        RegistrableCase("www.example.github.io", "github.io", "example.github.io"),
        RegistrableCase("github.io", "github.io", "(none)"),
        // `*.ck` with its exception `!www.ck`.
        RegistrableCase("example.ck", "(none)", "(none)"),
        RegistrableCase("www.example.ck", "www.example.ck", "www.example.ck"),
        RegistrableCase("www.ck", "www.ck", "www.ck"),
        RegistrableCase("a.www.ck", "www.ck", "www.ck"),
        // `*.kawasaki.jp` with its exception `!city.kawasaki.jp`.
        RegistrableCase("example.kawasaki.jp", "(none)", "(none)"),
        RegistrableCase("a.example.kawasaki.jp", "a.example.kawasaki.jp", "a.example.kawasaki.jp"),
        RegistrableCase("city.kawasaki.jp", "city.kawasaki.jp", "city.kawasaki.jp"),
        RegistrableCase("www.city.kawasaki.jp", "city.kawasaki.jp", "city.kawasaki.jp"),
        // No rule ends in `example` or `test`: the default rule `*` applies.
        RegistrableCase("files.drop.example", "drop.example", "drop.example"),
        RegistrableCase("telemetry.toolchain.example", "toolchain.example", "toolchain.example"),
        RegistrableCase("localhost", "(none)", "(none)"),
    ]

    @Test(arguments: stable)
    func `long-standing rules give the registrable domains they always have`(_ row: RegistrableCase) throws {
        #expect(try registrable(BundledList.list, row.host, .icann) == row.icannOnly, "ICANN section")
        #expect(try registrable(BundledList.list, row.host, .icannAndPrivate) == row.both, "both sections")
    }

    @Test func `the list's own notes of Punycode forms match what the encoder makes of its Unicode rules`() {
        // The publisher writes the ASCII form of many internationalized rules in a comment just above them, such as
        // `// xn--4dbrk0ce ("Israel", Hebrew) : IL` above `ישראל`. Each note is compared with the next rule if they
        // have the same number of labels.
        let lines = BundledList.text.split(separator: "\n", omittingEmptySubsequences: false)
        var compared = 0
        var differing: [String] = []
        for (index, line) in lines.enumerated() where line.hasPrefix("// xn--") {
            var note = line.dropFirst(3).prefix { $0 != " " }
            if note.hasSuffix(".") {
                note = note.dropLast()
            }
            guard let rule = lines[(index + 1)...].first(where: { !$0.isEmpty && !$0.hasPrefix("//") }) else {
                continue
            }
            let labels = rule.split(separator: ".").map(SuffixFixture.asciiLabel)
            let noted = note.split(separator: ".").map { Array($0.utf8) }
            guard labels.count == noted.count, rule.unicodeScalars.contains(where: { $0.value >= 0x80 }) else {
                continue
            }
            compared += 1
            if labels != noted {
                differing.append("line \(index + 1)")
            }
        }
        print("Punycode notes compared with the encoder: \(compared)")
        #expect(compared >= 100)
        #expect(differing.isEmpty, "\(differing)")
    }

    @Test func `every Unicode label is NFC, lower case, and made of letters, marks, digits and hyphens`() {
        // The app reads these labels with no Unicode tables, so that the same bytes give the same rules on every
        // macOS. Whether the labels are in the form observed names arrive in is checked here, once, on the bundled
        // file.
        var unicodeLabels = 0
        var problems: [String] = []
        for (index, line) in BundledList.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            guard !line.hasPrefix("//"), !line.isEmpty else { continue }
            let rule = line.prefix { $0 != " " && $0 != "\t" }
            for label in rule.split(separator: ".") where label.unicodeScalars.contains(where: { $0.value >= 0x80 }) {
                unicodeLabels += 1
                let text = String(label)
                let scalars = Array(text.unicodeScalars.map(\.value))
                if Array(text.precomposedStringWithCanonicalMapping.unicodeScalars.map(\.value)) != scalars {
                    problems.append("line \(index + 1): not NFC")
                }
                if Array(text.lowercased().unicodeScalars.map(\.value)) != scalars {
                    problems.append("line \(index + 1): not lower case")
                }
                let allowed = text.unicodeScalars.allSatisfy { scalar in
                    switch scalar.properties.generalCategory {
                    case .lowercaseLetter, .otherLetter, .modifierLetter, .nonspacingMark, .spacingMark,
                         .enclosingMark, .decimalNumber:
                        true
                    default:
                        scalar == "-"
                    }
                }
                if !allowed {
                    problems.append("line \(index + 1): a character that is not a letter, mark, digit or hyphen")
                }
            }
        }
        print("Unicode labels checked: \(unicodeLabels)")
        #expect(unicodeLabels > 0)
        #expect(problems.isEmpty, "\(problems.prefix(10))")
    }
}

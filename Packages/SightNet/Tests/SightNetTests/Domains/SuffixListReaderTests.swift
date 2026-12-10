// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// The reader refuses a list whole, with one fixed case for each rule it breaks.
@Suite("Public suffix list reader")
struct SuffixListReaderTests {
    typealias Fixture = SuffixFixture

    static let longest = SuffixReaderCases.longest
    static let longestWildcard = SuffixReaderCases.longestWildcard

    @Test(arguments: SuffixReaderCases.rules)
    func `a rule that breaks the format refuses the whole list`(_ row: DomainCase<String, PublicSuffixRefusal>) {
        #expect(Fixture.refusal(icann: ["example", row.input, "co.example"]) == row.expected)
    }

    @Test func `rules at each limit are read`() throws {
        #expect(Self.longest.utf8.count == 253)
        #expect(Self.longestWildcard.utf8.count == 253)
        let label63 = String(repeating: "a", count: 63) + ".example"
        // 57 Cyrillic letters encode to 59 bytes, 63 with xn--.
        let unicode = String(repeating: "\u{0436}", count: 57)
        #expect(try Fixture.encoded(unicode).utf8.count == 63)
        // An exception of 253 bytes without its `!`, under the longest wildcard.
        let exception = "!b." + Self.longest.dropFirst(2)
        #expect(exception.utf8.count == 254)
        #expect(
            Fixture.refusal(icann: ["example", Self.longest, Self.longestWildcard, label63, unicode, exception]) == nil
        )
    }

    @Test func `a good list is read, with each rule's kind and section`() throws {
        let rules = try SuffixListReader.read(Fixture.bytes(
            icann: ["example", "*.wild.example", "!keep.wild.example", "\u{0436}.example"],
            private: ["pages.example"]
        ))
        let encoded = try Fixture.encoded("\u{0436}") + ".example"
        #expect(rules == [
            SuffixRule(name: Array("example".utf8), kind: .plain, section: .icannDomains),
            SuffixRule(name: Array("wild.example".utf8), kind: .wildcard, section: .icannDomains),
            SuffixRule(name: Array("keep.wild.example".utf8), kind: .exception, section: .icannDomains),
            SuffixRule(name: Array(encoded.utf8), kind: .plain, section: .icannDomains),
            SuffixRule(name: Array("pages.example".utf8), kind: .plain, section: .privateDomains),
        ])
    }

    // MARK: Lines

    @Test func `a rule is the text before the first space or tab, and the rest of the line is ignored`() throws {
        let rules = try SuffixListReader.read(Fixture.bytes(icann: ["example and more", "test\tmore"]))
        #expect(rules.map(\.name) == [Array("example".utf8), Array("test".utf8)])
    }

    @Test func `blank lines and lines of only whitespace hold no rule`() throws {
        let rules = try SuffixListReader.read(Fixture.bytes(icann: ["", "   ", "\t", "example"]))
        #expect(rules.count == 1)
    }

    @Test func `a line that starts with whitespace and has more on it is refused`() {
        #expect(Fixture.refusal(icann: [" example"]) == .indentedLine)
        #expect(Fixture.refusal(icann: ["\t// a comment"]) == .indentedLine)
    }

    @Test func `a last line with no line feed is read`() throws {
        var text = Fixture.text(icann: ["example"])
        text.removeLast()
        #expect(text.last != "\n")
        #expect(try SuffixListReader.read(Array(text.utf8)).count == 1)
    }

    @Test func `an empty file is refused, for it has no sections`() {
        #expect(Fixture.refusal([]) == .sectionMarkers)
    }

    @Test(arguments: SuffixReaderCases.bytes)
    func `a byte that is not allowed refuses the list, in a comment as in a rule`(
        _ row: DomainCase<[UInt8], PublicSuffixRefusal>
    ) {
        let comment = Array("// a comment ".utf8) + row.input
        let rule = Array("example".utf8) + row.input
        let before = Array((Fixture.text(icann: []).split(separator: "\n", omittingEmptySubsequences: false)
                .prefix(2).joined(separator: "\n") + "\n").utf8)
        let after = Array(Fixture.text(icann: []).utf8).dropFirst(before.count)
        #expect(Fixture.refusal(before + comment + [0x0A] + after) == row.expected, "in a comment")
        #expect(Fixture.refusal(before + rule + [0x0A] + after) == row.expected, "in a rule")
    }

    @Test func `a tab is whitespace, not a control byte`() {
        #expect(Fixture.refusal(icann: ["// a\tcomment", "example\t// after a tab"]) == nil)
    }

    @Test func `a byte order mark at the start is refused`() {
        #expect(Fixture.refusal([0xEF, 0xBB, 0xBF] + Fixture.bytes(icann: ["example"])) == .byteOrderMark)
    }

    // MARK: Sections

    @Test(arguments: SuffixReaderCases.sections)
    func `the four markers come once each, in order, and every rule is inside a section`(
        _ row: DomainCase<[String], PublicSuffixRefusal>
    ) {
        let bytes = Array(row.input.map { $0 + "\n" }.joined().utf8)
        #expect(Fixture.refusal(bytes) == row.expected)
    }

    // MARK: Rules against rules

    @Test(arguments: SuffixReaderCases.lists)
    func `rules that contradict or repeat each other refuse the list`(
        _ row: DomainCase<ListRules, PublicSuffixRefusal>
    ) {
        #expect(Fixture.refusal(icann: row.input.icann, private: row.input.privateRules) == row.expected)
    }

    @Test func `a wildcard and a plain rule for the same name are both read`() {
        #expect(Fixture.refusal(icann: ["example", "*.example"]) == nil)
        #expect(Fixture.refusal(icann: ["*.example", "!a.example", "!b.example", "*.c.example"]) == nil)
    }

    // MARK: Refusals carry nothing from the file

    @Test func `a refusal prints as its own fixed name, whatever the file held`() {
        let files: [[UInt8]] = [
            Fixture.bytes(icann: ["Secret.example"]),
            Fixture.bytes(icann: ["secret..example"]),
            Fixture.bytes(icann: ["!secret.example"]),
            Array("secret.example\n".utf8),
        ]
        for file in files {
            let refusal = Fixture.refusal(file)
            #expect(refusal != nil)
            #expect(!"\(String(describing: refusal))".contains("secret"))
        }
        for refusal in PublicSuffixRefusal.allCases {
            let text = "\(refusal)"
            #expect(
                text.utf8
                    .allSatisfy { NameBytes.isLowerLetter($0) || NameBytes.isUpperLetter($0) || NameBytes.isDigit($0) },
                "\(text)"
            )
        }
    }
}

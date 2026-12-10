// SPDX-License-Identifier: Apache-2.0

@testable import SightNet

/// The rules of an ICANN section and of a private section, for a table row.
struct ListRules: Sendable {
    let icann: [String]
    let privateRules: [String]

    init(_ icann: [String], _ privateRules: [String]) {
        self.icann = icann
        self.privateRules = privateRules
    }
}

/// Lists with one thing wrong, and the refusal each must get.
enum SuffixReaderCases {
    typealias Fixture = SuffixFixture

    /// A rule of 253 bytes: 123 one-byte labels and `example`.
    static let longest = [String](repeating: "a", count: 123).joined(separator: ".") + ".example"

    /// A wildcard rule of 253 bytes, `*.` included.
    static let longestWildcard = "*." + [String](repeating: "a", count: 122).joined(separator: ".") + ".example"

    /// One rule with one fault, in the ICANN section of an otherwise good list.
    static let rules: [DomainCase<String, PublicSuffixRefusal>] = [
        DomainCase("an ASCII capital", "Example", .upperCase),
        DomainCase("two dots in a row", "a..example", .emptyLabel),
        DomainCase("a dot first", ".example", .emptyLabel),
        DomainCase("a dot last", "example.", .emptyLabel),
        DomainCase("an exception of nothing but a dot", "!.example", .emptyLabel),
        DomainCase("an underscore", "a_b.example", .byteNotAllowed),
        DomainCase("a slash", "a/b.example", .byteNotAllowed),
        DomainCase("a colon", "a:b.example", .byteNotAllowed),
        DomainCase("an at sign", "a@b.example", .byteNotAllowed),
        DomainCase("a percent sign", "a%b.example", .byteNotAllowed),
        DomainCase("a single slash first", "/example", .byteNotAllowed),
        DomainCase("two wildcards", "*.*.example", .badWildcard),
        DomainCase("a wildcard in the middle", "a.*.example", .badWildcard),
        DomainCase("a wildcard joined to text", "*a.example", .badWildcard),
        DomainCase("two wildcards in one label", "**.example", .badWildcard),
        DomainCase("a wildcard last", "a.*", .badWildcard),
        DomainCase("a wildcard alone", "*", .badWildcard),
        DomainCase("an exclamation mark inside", "a.!b.example", .badException),
        DomainCase("an exception of a wildcard", "!*.example", .badException),
        DomainCase("an exception of one label", "!example", .badException),
        DomainCase("an exclamation mark alone", "!", .badException),
        DomainCase("two exclamation marks", "!!a.example", .badException),
        DomainCase("Punycode in the list", "xn--p1ai", .punycodeInList),
        DomainCase("Punycode under a label", "a.xn--p1ai", .punycodeInList),
        DomainCase("Punycode in capitals", "XN--P1AI", .upperCase),
        DomainCase("a 64-byte ASCII label", String(repeating: "a", count: 64) + ".example", .labelTooLong),
        // 57 of these letters encode to 63 bytes with xn--, the most a label may have; 58 encode to 64.
        DomainCase("a Unicode label of 64 bytes once encoded", String(repeating: "\u{0436}", count: 58), .labelTooLong),
        DomainCase("a Unicode label far over 63 bytes", String(repeating: "\u{10FFFF}", count: 200), .labelTooLong),
        DomainCase("an ASCII capital in a Unicode label", "A\u{0436}.example", .upperCase),
        DomainCase("an underscore in a Unicode label", "a_\u{0436}.example", .byteNotAllowed),
        DomainCase("a wildcard joined to a Unicode label", "*\u{0436}.example", .badWildcard),
        DomainCase("254 bytes", "a" + longest, .ruleTooLong),
        DomainCase("a wildcard rule of 254 bytes", "*.a" + longestWildcard.dropFirst(2), .ruleTooLong),
        DomainCase("an exception of 254 bytes", "!a" + longest, .ruleTooLong),
    ]

    /// One byte that is not allowed, in a comment or in a rule.
    static let bytes: [DomainCase<[UInt8], PublicSuffixRefusal>] = [
        DomainCase("a carriage return", [0x0D], .controlByte),
        DomainCase("a NUL byte", [0x00], .controlByte),
        DomainCase("a delete byte", [0x7F], .controlByte),
        DomainCase("an escape byte", [0x1B], .controlByte),
        DomainCase("a vertical tab", [0x0B], .controlByte),
        DomainCase("a form feed", [0x0C], .controlByte),
        DomainCase("a byte that never starts UTF-8", [0xFF], .notUTF8),
        DomainCase("a lone continuation byte", [0x80], .notUTF8),
        DomainCase("an overlong slash", [0xC0, 0xAF], .notUTF8),
        DomainCase("a surrogate", [0xED, 0xA0, 0x80], .notUTF8),
        DomainCase("a code point past U+10FFFF", [0xF4, 0x90, 0x80, 0x80], .notUTF8),
        DomainCase("a cut sequence", [0xE2, 0x82], .notUTF8),
    ]

    /// The lines of a whole file, whose markers are wrong or whose rule is outside a section.
    static let sections: [DomainCase<[String], PublicSuffixRefusal>] = [
        DomainCase("no markers", ["// only a comment"], .sectionMarkers),
        DomainCase(
            "no end of the private section",
            [Fixture.beginICANN, "example", Fixture.endICANN, Fixture.beginPrivate, "pages.example"],
            .sectionMarkers
        ),
        DomainCase(
            "the private section first",
            [
                Fixture.beginPrivate,
                "pages.example",
                Fixture.endPrivate,
                Fixture.beginICANN,
                "example",
                Fixture.endICANN,
            ],
            .sectionMarkers
        ),
        DomainCase(
            "ICANN begun twice",
            [
                Fixture.beginICANN,
                Fixture.beginICANN,
                "example",
                Fixture.endICANN,
                Fixture.beginPrivate,
                Fixture.endPrivate,
            ],
            .sectionMarkers
        ),
        DomainCase(
            "ICANN ended twice",
            [
                Fixture.beginICANN,
                "example",
                Fixture.endICANN,
                Fixture.endICANN,
                Fixture.beginPrivate,
                Fixture.endPrivate,
            ],
            .sectionMarkers
        ),
        DomainCase(
            "a marker after the end",
            [Fixture.beginICANN, Fixture.endICANN, Fixture.beginPrivate, Fixture.endPrivate, Fixture.beginICANN],
            .sectionMarkers
        ),
        DomainCase(
            "a marker with a space after it is only a comment",
            [Fixture.beginICANN + " ", Fixture.endICANN, Fixture.beginPrivate, Fixture.endPrivate],
            .sectionMarkers
        ),
        DomainCase(
            "a rule with no markers at all",
            ["example"],
            .ruleOutsideSection
        ),
        DomainCase(
            "a rule before the ICANN section",
            ["example", Fixture.beginICANN, Fixture.endICANN, Fixture.beginPrivate, Fixture.endPrivate],
            .ruleOutsideSection
        ),
        DomainCase(
            "a rule between the sections",
            [Fixture.beginICANN, Fixture.endICANN, "example", Fixture.beginPrivate, Fixture.endPrivate],
            .ruleOutsideSection
        ),
        DomainCase(
            "a rule after the private section",
            [Fixture.beginICANN, Fixture.endICANN, Fixture.beginPrivate, Fixture.endPrivate, "example"],
            .ruleOutsideSection
        ),
    ]

    /// Rules that repeat or contradict each other.
    static let lists: [DomainCase<ListRules, PublicSuffixRefusal>] = [
        DomainCase("a rule twice", ListRules(["example", "co.example", "co.example"], []), .repeatedRule),
        DomainCase("a rule in both sections", ListRules(["example", "co.example"], ["co.example"]), .repeatedRule),
        DomainCase("a wildcard twice", ListRules(["*.example", "*.example"], []), .repeatedRule),
        DomainCase("an exception twice", ListRules(["*.example", "!a.example", "!a.example"], []), .repeatedRule),
        DomainCase("a rule and its exception", ListRules(["*.example", "a.example", "!a.example"], []), .repeatedRule),
        DomainCase(
            "an exception with no wildcard",
            ListRules(["example", "!a.example"], []),
            .exceptionWithoutWildcard
        ),
        DomainCase(
            "an exception under a plain rule",
            ListRules(["example", "a.example", "!b.a.example"], []),
            .exceptionWithoutWildcard
        ),
        DomainCase(
            "an exception under a deeper wildcard",
            ListRules(["*.b.example", "!b.example"], []),
            .exceptionWithoutWildcard
        ),
        DomainCase(
            "an exception whose wildcard is in the other section",
            ListRules(["*.example"], ["!a.example"]),
            .exceptionWithoutWildcard
        ),
        DomainCase(
            "an exception under another exception",
            ListRules(["*.example", "*.b.example", "!b.example", "!a.b.example"], []),
            .nestedException
        ),
        DomainCase(
            "an exception under another, across the sections",
            ListRules(["*.example", "!b.example"], ["*.b.example", "!a.b.example"]),
            .nestedException
        ),
    ]
}

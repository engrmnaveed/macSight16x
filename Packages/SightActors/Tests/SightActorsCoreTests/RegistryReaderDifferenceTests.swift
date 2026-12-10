// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
import Testing

/// One input, and what the structural pass reads from it.
struct ReadCase: Sendable, CustomTestStringConvertible {
    var name: String
    var text: String
    var node: JSONNode

    init(_ name: String, _ text: String, _ node: JSONNode) {
        self.name = name
        self.text = text
        self.node = node
    }

    var testDescription: String {
        name
    }
}

/// The inputs on which Foundation's JSON reader and the structural pass are documented to differ.
///
/// The random hostile-input test holds the structural pass to Foundation's reader, as a second opinion, only where
/// the two agree. Where they do not, the structural pass is the one that decides, because it is the reader the app
/// and CI both call; it is the stricter of the two in each case below. Each difference is a case of its own here, so
/// that a seed which happens to hit one is not reported as a fault of the structural pass.
enum ReaderDifferences {
    /// Inputs the structural pass reads, and the value it reads, that Foundation's reader gives differently (it
    /// drops a U+FEFF that starts a string, whether written raw or as an escape, and a key that starts with one) or
    /// refuses, or reads as infinity (a number that does not fit a Double). What Foundation does is as observed when
    /// this was written, and is not asserted: only what the structural pass does is.
    static let reads: [ReadCase] = [
        ReadCase("a U+FEFF that starts a string value", "\"\u{FEFF}name\"", .string("\u{FEFF}name")),
        // A backslash and the letter u, which is how JSON writes the character.
        ReadCase(
            "a U+FEFF that starts a string value, written as an escape",
            "\"\\uFEFFname\"",
            .string("\u{FEFF}name")
        ),
        ReadCase(
            "a U+FEFF that starts a key",
            "{\"\u{FEFF}name\":1}",
            .object([JSONMember(key: "\u{FEFF}name", value: .number("1"))])
        ),
        ReadCase("a U+FEFF that starts a string in a list", "[\"\u{FEFF}\"]", .array([.string("\u{FEFF}")])),
        ReadCase("a number out of range", "1e999", .number("1e999")),
        ReadCase("a negative number out of range", "-1e999", .number("-1e999")),
        ReadCase("a number out of range in a list", "[0,1e999]", .array([.number("0"), .number("1e999")])),
    ]

    /// Inputs Foundation's reader reads and the structural pass refuses: a comma before the end of a list or object.
    /// The structural pass refuses before there is a value to compare, so these never reach the comparison.
    static let refused: [ReadCase] = [
        ReadCase("a trailing comma in a list", "[1,]", .null),
        ReadCase("a trailing comma in a list of several", "[1,2,]", .null),
        ReadCase("a trailing comma in an object", #"{"a":1,}"#, .null),
    ]

    /// Inputs both readers read to the same value, close to each difference above, so that the cases above are not
    /// skipped more widely than they are documented.
    static let agreeing: [ReadCase] = [
        ReadCase("a U+FEFF inside a string", "\"a\u{FEFF}b\"", .string("a\u{FEFF}b")),
        ReadCase("a U+FEFF at the end of a string", "[\"a\u{FEFF}\"]", .array([.string("a\u{FEFF}")])),
        ReadCase(
            "a U+FEFF that follows a space at the start of a string",
            "[\" \u{FEFF}a\"]",
            .array([.string(" \u{FEFF}a")])
        ),
        ReadCase(
            "the largest numbers a Double holds",
            "[1.7976931348623157e308,-1.7976931348623157e308]",
            .array([.number("1.7976931348623157e308"), .number("-1.7976931348623157e308")])
        ),
        ReadCase("a number that rounds to zero", "[1e-999,-0]", .array([.number("1e-999"), .number("-0")])),
        ReadCase(
            "a long number in range",
            "[123456789012345678901234567890]",
            .array([.number("123456789012345678901234567890")])
        ),
        ReadCase(
            "a key and a value with no difference between them",
            #"{"name":"example","list":[1,2.5,true,null]}"#,
            .object([
                JSONMember(key: "name", value: .string("example")),
                JSONMember(key: "list", value: .array([.number("1"), .number("2.5"), .bool(true), .null])),
            ])
        ),
    ]

    /// Whether a value read by the structural pass has a part on which the two readers are documented to differ,
    /// and so is not held against Foundation's reader: a string or key that starts with U+FEFF, or a number that
    /// does not fit a Double.
    static func involves(_ node: JSONNode) -> Bool {
        switch node {
        case let .object(members):
            members.contains { startsWithByteOrderMark($0.key) || involves($0.value) }
        case let .array(elements):
            elements.contains(where: involves)
        case let .string(text):
            startsWithByteOrderMark(text)
        case let .number(text):
            !(Double(text)?.isFinite ?? false)
        case .bool, .null:
            false
        }
    }

    private static func startsWithByteOrderMark(_ text: String) -> Bool {
        text.unicodeScalars.first == "\u{FEFF}"
    }
}

@Suite("Where Foundation's reader and the structural pass differ")
struct ReaderDifferenceTests {
    @Test(arguments: ReaderDifferences.reads + ReaderDifferences.agreeing)
    func `the structural pass reads these whole`(_ read: ReadCase) throws {
        #expect(try structure(read.text).get() == read.node, "\(read.name)")
    }

    @Test(arguments: ReaderDifferences.reads)
    func `the random test does not hold such a value against Foundation's reader`(_ read: ReadCase) {
        let trial = RandomHostileInputTests.trial(bytes: Array(read.text.utf8), name: read.name)

        #expect(ReaderDifferences.involves(read.node), "\(read.name)")
        #expect(trial.problem == nil, "\(read.name): \(trial.problem ?? "")")
        #expect(!trial.compared, "\(read.name)")
    }

    @Test(arguments: ReaderDifferences.refused)
    func `the structural pass refuses a trailing comma, which Foundation's reader reads`(_ read: ReadCase) {
        let trial = RandomHostileInputTests.trial(bytes: Array(read.text.utf8), name: read.name)

        #expect(structure(read.text).failure == .notJSON, "\(read.name)")
        #expect(File.refusal(Array(read.text.utf8)) == .notJSON, "\(read.name)")
        #expect(trial.problem == nil, "\(read.name)")
        #expect(!trial.compared, "\(read.name)")
    }

    @Test(arguments: ReaderDifferences.agreeing)
    func `where the readers agree, the random test holds the value against Foundation's reader`(_ read: ReadCase) {
        let trial = RandomHostileInputTests.trial(bytes: Array(read.text.utf8), name: read.name)

        #expect(!ReaderDifferences.involves(read.node), "\(read.name)")
        #expect(trial.problem == nil, "\(read.name): \(trial.problem ?? "")")
        #expect(trial.compared, "\(read.name)")
    }

    @Test func `a file that carries one of these values is refused by the typed checks`() {
        #expect(File.refusal(File.file().with([("\u{FEFF}name", 1)])) == .unknownField)
        #expect(File.refusal(File.file(agents: [File.entry(vendor: "\u{FEFF}Example Vendor")])) == .badDisplayText)
        #expect(File.refusal(File.file(sequence: .number("1e999"))) == .badSequence)
        #expect(File.refusal(File.file(sequence: .number("-1e999"))) == .badSequence)
    }
}

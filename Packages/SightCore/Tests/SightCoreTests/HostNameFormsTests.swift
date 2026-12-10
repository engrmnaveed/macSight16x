// SPDX-License-Identifier: Apache-2.0

@testable import SightCore
import Testing

/// The written form: a host name as a person types it or a data file holds it, stricter than an observed one, and
/// the other ways a host name is made and read.
@Suite("Host names: the written form")
struct HostNameFormsTests {
    static let label63 = String(repeating: "a", count: 63)
    /// 253 bytes: four labels of 62 and the dots between them, and a last label of one byte.
    static let longest = [String](repeating: String(repeating: "b", count: 62), count: 4).joined(separator: ".") + ".c"

    @Test(arguments: [
        "code.example", "api.code.example", "a-b.example", "1password.example", "x1.example", "xn--cde-mkc.example",
        "a.b", "\(label63).example", longest,
    ])
    func `written names that are canonical are read as they are, and typed the same`(_ text: String) throws {
        let name = try HostName(written: text)
        #expect(name.untrusted == text)
        #expect(try HostName(typed: text) == name)
        #expect(HostName(ObservedString(text)) == name)
    }

    /// The policy's table of refusals (`DomainNameTests` in `SightPolicy`), row for row.
    static let refusals: [DomainCase<String, HostNameRefusal>] = [
        DomainCase("empty", "", .empty),
        DomainCase("254 bytes", "a" + longest, .tooLong),
        DomainCase("a final dot", "code.example.", .endsWithDot),
        DomainCase("one label", "localhost", .oneLabel),
        DomainCase("a dot first", ".code.example", .labelEmpty),
        DomainCase("two dots in a row", "code..example", .labelEmpty),
        DomainCase("a 64-byte label", "\(String(repeating: "a", count: 64)).example", .labelTooLong),
        DomainCase("a hyphen first", "-code.example", .labelHyphenAtEdge),
        DomainCase("a hyphen last", "code-.example", .labelHyphenAtEdge),
        DomainCase("a last label of digits", "host.123", .lastLabelStartsWithDigit),
        DomainCase("an address", "203.0.113.7", .lastLabelStartsWithDigit),
        DomainCase("a last label starting with a digit", "api.0x7f", .lastLabelStartsWithDigit),
        DomainCase("upper case", "Code.example", .byteNotAllowed),
        DomainCase("a wildcard", "*.code.example", .byteNotAllowed),
        DomainCase("a port", "code.example:443", .byteNotAllowed),
        DomainCase("an underscore", "_service.code.example", .byteNotAllowed),
        DomainCase("a space", "code .example", .byteNotAllowed),
        DomainCase("a slash", "code.example/", .byteNotAllowed),
        DomainCase("a Unicode label", "b\u{FC}cher.example", .notASCII),
        DomainCase("a Cyrillic letter", "\u{0441}ode.example", .notASCII),
        DomainCase("a Kelvin sign", "\u{212A}it.example", .notASCII),
    ]

    @Test(arguments: refusals)
    func `anything else written is refused with the rule it breaks`(_ row: DomainCase<String, HostNameRefusal>) {
        #expect(throws: row.expected) { try HostName(written: row.input) }
    }

    /// Text that breaks several rules gives the first in a fixed order: empty, not ASCII, too long, a final dot, then
    /// each label from the left (empty, too long, a byte, a hyphen at an edge), then one label, then the last label.
    static let order: [DomainCase<String, HostNameRefusal>] = [
        DomainCase("not ASCII before too long", String(repeating: "a", count: 300) + "\u{FC}", .notASCII),
        DomainCase("not ASCII after a bad byte", "_.\u{FC}.example", .notASCII),
        DomainCase("too long before a final dot", "a" + longest + ".", .tooLong),
        DomainCase("a final dot before an empty label", "a..b.", .endsWithDot),
        DomainCase("an empty label before a later bad byte", ".a_.example", .labelEmpty),
        DomainCase(
            "a long label before its own bad byte",
            String(repeating: "a", count: 63) + "_.example",
            .labelTooLong
        ),
        DomainCase("a bad byte before a hyphen at its edge", "-a_.example", .byteNotAllowed),
        DomainCase("a hyphen in an earlier label before a bad byte", "-a.b_.example", .labelHyphenAtEdge),
        DomainCase("a bad byte before one label", "a_", .byteNotAllowed),
        DomainCase("one label before a digit", "1a", .oneLabel),
        DomainCase("a hyphen before a digit", "a-.1", .labelHyphenAtEdge),
    ]

    @Test(arguments: order)
    func `the first rule broken is the one given`(_ row: DomainCase<String, HostNameRefusal>) {
        #expect(throws: row.expected) { try HostName(written: row.input) }
    }

    @Test(arguments: [
        ("upper case", "CODE.Example", "code.example"),
        ("one final dot", "code.example.", "code.example"),
        ("both", "Api.Code.Example.", "api.code.example"),
    ])
    func `typed text has its ASCII letters folded and one final dot dropped`(
        _ what: String,
        typed: String,
        written: String
    ) throws {
        #expect(try HostName(typed: typed).untrusted == written, "\(what)")
    }

    @Test(arguments: [
        ("two final dots", "code.example..", HostNameRefusal.endsWithDot),
        ("only a dot", ".", .endsWithDot),
        ("a Kelvin sign, which Unicode would fold to k", "\u{212A}it.example", .notASCII),
        ("a fullwidth letter", "\u{FF43}ode.example", .notASCII),
        ("a wildcard", "*.Code.Example", .byteNotAllowed),
    ])
    func `typed text is folded only in ASCII`(_ what: String, typed: String, refusal: HostNameRefusal) {
        #expect(throws: refusal, "\(what)") { try HostName(typed: typed) }
    }

    /// Folding changes capitals and nothing else. A fold that set the same bit on every byte would turn a carriage
    /// return into a hyphen and the byte after it into a dot, and the bytes from 0x10 into digits: typed text with
    /// one of those bytes is refused as it stands, never read as another name.
    @Test(arguments: [UInt8(0x0D), 0x0E] + Array(UInt8(0x10) ... 0x19))
    func `typed text with a control byte is refused, never folded into a name`(_ byte: UInt8) {
        let typed = "a" + String(UnicodeScalar(byte)) + "b.example"
        #expect(throws: HostNameRefusal.byteNotAllowed) { try HostName(typed: typed) }
        #expect(HostName(ObservedString(typed)) == nil)
    }

    @Test func `every written name is an observed name, in the same bytes`() throws {
        for text in ["code.example", "a.b", "xn--cde-mkc.example", "1password.example", Self.longest] {
            #expect(try HostName(ObservedString(text)) == HostName(written: text))
        }
    }

    @Test func `bytes from the wire follow the observed rule, without a cut to check`() {
        func read(_ text: String) -> HostName? {
            let bytes = Array(text.utf8)
            let name = HostName(observedBytes: bytes.span)
            #expect(HostName.isObservedName(bytes.span) == (name != nil), "\(text)")
            return name
        }
        #expect(read("API.Example.") == HostName(ObservedString("api.example")))
        #expect(read("_acme-challenge.example") != nil)
        #expect(read("192.0.2.1") == nil)
        #expect(read("example..") == nil)
        #expect(read(Self.longest + ".") != nil)
        #expect(read("a" + Self.longest) == nil)
        #expect(read(String(repeating: "a.", count: 30000)) == nil)
    }

    @Test func `a name is within a domain when it equals it or ends in a dot and the domain`() throws {
        let domain = try HostName(written: "code.example")
        #expect(try host("code.example").isWithin(domain))
        #expect(try host("Api.Code.Example.").isWithin(domain))
        #expect(try !host("evilcode.example").isWithin(domain))
        #expect(try !host("code.example.evil.example").isWithin(domain))
        #expect(try !host("code.exampl").isWithin(domain))
        #expect(try !host("example").isWithin(domain))
    }

    @Test func `the last labels of a name are a name, and only whole labels can be taken`() throws {
        let name = try host("a.b.code.example")
        #expect(try name.lastLabels(1) == host("example"))
        #expect(try name.lastLabels(2) == host("code.example"))
        #expect(name.lastLabels(4) == name)
        #expect(name.lastLabels(0) == nil)
        #expect(name.lastLabels(5) == nil)
        #expect(name.lastLabels(-1) == nil)
    }

    @Test func `the bytes are ASCII, lower case, with no final dot`() throws {
        #expect(try host("Code.Example.").untrustedBytes == Array("code.example".utf8))
    }

    @Test func `refusals carry nothing of the text`() {
        #expect(HostNameRefusal.allCases.count == 10)
    }
}

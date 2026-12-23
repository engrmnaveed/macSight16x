// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPolicy
import Testing

/// A domain name is made only by its parser, and holds only canonical A-labels.
@Suite("Domain names")
struct DomainNameTests {
    static let label63 = String(repeating: "a", count: 63)
    /// 253 bytes: four labels of 62 and the dots between them, and a last label of one byte.
    static let longest = [String](repeating: String(repeating: "b", count: 62), count: 4).joined(separator: ".") + ".c"

    @Test(arguments: [
        "code.example",
        "api.code.example",
        "a-b.example",
        "1password.example",
        "x1.example",
        "xn--cde-mkc.example",
        "a.b",
        "\(label63).example",
        longest,
        LongNameTests.name(16),
    ])
    func `canonical names are read as they are`(_ text: String) throws {
        let name = try DomainName(text)
        #expect(name.text == text)
        #expect(try DomainName(typed: text) == name)
    }

    @Test(arguments: [
        ("empty", "", ModelRefusal.nameEmpty),
        ("254 bytes", "a" + longest, .nameTooLong),
        ("a final dot", "code.example.", .nameEndsWithDot),
        ("one label", "localhost", .nameHasOneLabel),
        ("17 labels", LongNameTests.name(17), .nameHasTooManyLabels),
        ("127 labels", LongNameTests.name(127), .nameHasTooManyLabels),
        ("17 labels, the last of digits", LongNameTests.name(16) + ".1", .lastLabelStartsWithDigit),
        ("a dot first", ".code.example", .labelEmpty),
        ("two dots in a row", "code..example", .labelEmpty),
        ("a 64-byte label", "\(String(repeating: "a", count: 64)).example", .labelTooLong),
        ("a hyphen first", "-code.example", .labelHyphenAtEdge),
        ("a hyphen last", "code-.example", .labelHyphenAtEdge),
        ("a last label of digits", "host.123", .lastLabelStartsWithDigit),
        ("an address", "203.0.113.7", .lastLabelStartsWithDigit),
        ("a last label starting with a digit", "api.0x7f", .lastLabelStartsWithDigit),
        ("upper case", "Code.example", .nameByteNotAllowed),
        ("a wildcard", "*.code.example", .nameByteNotAllowed),
        ("a port", "code.example:443", .nameByteNotAllowed),
        ("an underscore", "_service.code.example", .nameByteNotAllowed),
        ("a space", "code .example", .nameByteNotAllowed),
        ("a slash", "code.example/", .nameByteNotAllowed),
        ("a Unicode label", "b\u{FC}cher.example", .nameNotASCII),
        ("a Cyrillic letter", "\u{0441}ode.example", .nameNotASCII),
        ("a Kelvin sign", "\u{212A}it.example", .nameNotASCII),
    ])
    func `anything else is refused with the rule it breaks`(_ what: String, text: String, refusal: ModelRefusal) {
        #expect(throws: refusal, "\(what)") { try DomainName(text) }
    }

    @Test(arguments: [
        ("upper case", "CODE.Example", "code.example"),
        ("one final dot", "code.example.", "code.example"),
        ("both", "Api.Code.Example.", "api.code.example"),
    ])
    func `typed text has its ASCII letters folded and one final dot dropped`(
        _ what: String,
        typed: String,
        canonical: String
    ) throws {
        #expect(try DomainName(typed: typed).text == canonical, "\(what)")
    }

    @Test(arguments: [
        ("two final dots", "code.example..", ModelRefusal.nameEndsWithDot),
        ("only a dot", ".", .nameEndsWithDot),
        ("a Kelvin sign, which Unicode would fold to k", "\u{212A}it.example", .nameNotASCII),
        ("a fullwidth letter", "\u{FF43}ode.example", .nameNotASCII),
        ("a wildcard", "*.Code.Example", .nameByteNotAllowed),
        ("17 labels and a final dot", LongNameTests.name(17) + ".", .nameHasTooManyLabels),
    ])
    func `typed text is folded only in ASCII`(_ what: String, typed: String, refusal: ModelRefusal) {
        #expect(throws: refusal, "\(what)") { try DomainName(typed: typed) }
    }

    @Test func `names compare by their bytes`() throws {
        #expect(try DomainName("code.example") == DomainName(typed: "CODE.EXAMPLE."))
        #expect(try DomainName("code.example") != DomainName("code.example.example"))
        #expect(try Set([DomainName("code.example"), DomainName(typed: "Code.Example")]).count == 1)
    }

    @Test func `a name codes as its text, and decoding parses it again`() throws {
        let name = try DomainName("api.code.example")
        #expect(try Coding.throughJSON(name) == name)
        #expect(try Coding.throughPropertyList(name) == name)
        #expect(try String(data: JSONEncoder().encode(name), encoding: .utf8) == #""api.code.example""#)
        for text in [
            "Code.example", "code.example.", "*.code.example", "localhost", "203.0.113.7", LongNameTests.name(17),
        ] {
            #expect(throws: (any Error).self, "\(text)") { try Coding.decode(DomainName.self, json: "\"\(text)\"") }
        }
    }
}

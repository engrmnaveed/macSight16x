// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPolicy
import Testing

/// Which observed text counts as a name at all. Text that is no name matches only address entries.
@Suite("Observed names")
struct ObservedNameTests {
    static let label63 = String(repeating: "a", count: 63)
    static let label64 = String(repeating: "a", count: 64)
    /// 253 bytes: four labels of 62 and the dots between them, and a last label of one byte.
    static let longest = [String](repeating: String(repeating: "b", count: 62), count: 4).joined(separator: ".") + ".c"

    @Test(arguments: [
        ("a plain name", "code.example", true),
        ("one label", "localhost", true),
        ("an underscore", "_service.code.example", true),
        ("a hyphen at a label's edge", "-a-.code.example", true),
        ("mixed case", "CODE.Example", true),
        ("one final dot", "code.example.", true),
        ("a first label that starts with a digit", "1password.example", true),
        ("a 63-byte label", "\(label63).code.example", true),
        ("253 bytes", longest, true),
        ("253 bytes and a final dot", longest + ".", true),
        ("empty", "", false),
        ("only a dot", ".", false),
        ("two final dots", "code.example..", false),
        ("a dot first", ".code.example", false),
        ("two dots in a row", "code..example", false),
        ("a 64-byte label", "\(label64).code.example", false),
        ("254 bytes", "a" + longest, false),
        ("a wildcard", "*.code.example", false),
        ("a port", "code.example:443", false),
        ("a space", "code example", false),
        ("a tab at the end", "code.example\t", false),
        ("a NUL byte", "code.example\u{0}", false),
        ("a slash", "code.example/", false),
        ("an IPv4 address", "203.0.113.7", false),
        ("an IPv4 address and a final dot", "203.0.113.7.", false),
        ("a last label all digits", "host.123", false),
        ("a last label that starts with a digit", "host.1a", false),
        ("an address in hexadecimal", "0x7f000001", false),
        ("an address with a hexadecimal part", "1.2.3.0x4", false),
        ("a number with an exponent", "1e1", false),
        ("an IPv6 address", "2001:db8::1", false),
        ("an IPv6 address in brackets", "[2001:db8::1]", false),
        ("a Cyrillic letter", "\u{0441}ode.example", false),
        ("a Kelvin sign", "\u{212A}it.example", false),
        ("a fullwidth dot", "code\u{FF0E}example", false),
        ("a combining accent", "code\u{301}.example", false),
    ])
    func `text is a name only if it passes every rule`(_ what: String, text: String, isName: Bool) {
        #expect((ObservedName(ObservedString(text)) != nil) == isName, "\(what)")
    }

    @Test func `text that was cut is no name, whatever it held`() {
        let long = String(repeating: "a.", count: 2048) + "code.example"
        let observed = ObservedString(long)
        #expect(observed.isTruncated)
        #expect(ObservedName(observed) == nil)
    }

    @Test func `a short name from a record that says it was cut is no name`() throws {
        // A record decoded from storage or from another process carries its own mark.
        let json = Data(#"{"text":"code.example","truncated":true}"#.utf8)
        let observed = try JSONDecoder().decode(ObservedString.self, from: json)
        #expect(observed.isTruncated)
        #expect(observed.untrusted == "code.example")
        #expect(ObservedName(observed) == nil)
    }

    @Test func `a 4,097-byte name is cut on the way in, so it is no name`() {
        let text = String(repeating: "a", count: 4097 - ".code.example".utf8.count) + ".code.example"
        #expect(text.utf8.count == 4097)
        #expect(ObservedName(ObservedString(text)) == nil)
    }

    @Test func `letters are folded and one final dot is dropped`() throws {
        let name = try #require(ObservedName(ObservedString("Api.CODE.Example.")))
        #expect(name.bytes == Array("api.code.example".utf8))
    }

    @Test func `the name is never printed`() throws {
        let name = try #require(ObservedName(ObservedString("secret.example")))
        #expect("\(name)" == "<observed name>")
        #expect(String(reflecting: name) == "<observed name>")
        var dumped = ""
        dump(name, to: &dumped)
        #expect(!dumped.contains("secret"))
    }
}

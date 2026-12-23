// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCore
import Testing

/// Which observed text is a host name at all. Text that is not one is never looked up.
@Suite("Host names")
struct HostNameTests {
    static let label63 = String(repeating: "a", count: 63)
    static let label64 = String(repeating: "a", count: 64)
    /// 253 bytes: four labels of 62 and the dots between them, and a last label of one byte.
    static let longest = [String](repeating: String(repeating: "b", count: 62), count: 4).joined(separator: ".") + ".c"

    /// The table of policy-engine §3.1's observed-name rule, row for row (`ObservedNameTests` in `SightPolicy`, as
    /// merged with pull request 62). Both rules must give these answers, so that the product has one.
    static let policyTable: [DomainCase<String, Bool>] = [
        DomainCase("a plain name", "code.example", true),
        DomainCase("one label", "localhost", true),
        DomainCase("an underscore", "_service.code.example", true),
        DomainCase("a hyphen at a label's edge", "-a-.code.example", true),
        DomainCase("mixed case", "CODE.Example", true),
        DomainCase("one final dot", "code.example.", true),
        DomainCase("a first label that starts with a digit", "1password.example", true),
        DomainCase("a 63-byte label", "\(label63).code.example", true),
        DomainCase("253 bytes", longest, true),
        DomainCase("253 bytes and a final dot", longest + ".", true),
        DomainCase("empty", "", false),
        DomainCase("only a dot", ".", false),
        DomainCase("two final dots", "code.example..", false),
        DomainCase("a dot first", ".code.example", false),
        DomainCase("two dots in a row", "code..example", false),
        DomainCase("a 64-byte label", "\(label64).code.example", false),
        DomainCase("254 bytes", "a" + longest, false),
        DomainCase("a wildcard", "*.code.example", false),
        DomainCase("a port", "code.example:443", false),
        DomainCase("a space", "code example", false),
        DomainCase("a tab at the end", "code.example\t", false),
        DomainCase("a NUL byte", "code.example\u{0}", false),
        DomainCase("a slash", "code.example/", false),
        DomainCase("an IPv4 address", "203.0.113.7", false),
        DomainCase("an IPv4 address and a final dot", "203.0.113.7.", false),
        DomainCase("a last label all digits", "host.123", false),
        DomainCase("a last label that starts with a digit", "host.1a", false),
        DomainCase("an address in hexadecimal", "0x7f000001", false),
        DomainCase("an address with a hexadecimal part", "1.2.3.0x4", false),
        DomainCase("a number with an exponent", "1e1", false),
        DomainCase("an IPv6 address", "2001:db8::1", false),
        DomainCase("an IPv6 address in brackets", "[2001:db8::1]", false),
        DomainCase("a Cyrillic letter", "\u{0441}ode.example", false),
        DomainCase("a Kelvin sign", "\u{212A}it.example", false),
        DomainCase("a fullwidth dot", "code\u{FF0E}example", false),
        DomainCase("a combining accent", "code\u{301}.example", false),
    ]

    /// The look-alike and boundary cases of the destinations plan (§3 and §11) that are about the text alone.
    static let lookAlikes: [DomainCase<String, Bool>] = [
        DomainCase("a Cyrillic a in front of pple", "\u{0430}pple.example", false),
        DomainCase("a dotless i", "g\u{0131}thub.example", false),
        DomainCase("an ideographic full stop", "code\u{3002}example", false),
        DomainCase("a halfwidth ideographic full stop", "code\u{FF61}example", false),
        DomainCase("a fullwidth letter", "\u{FF43}ode.example", false),
        DomainCase("a soft hyphen", "co\u{00AD}de.example", false),
        DomainCase("a zero-width space", "code\u{200B}.example", false),
        DomainCase("a space at the start", " code.example", false),
        DomainCase("a space at the end", "code.example ", false),
        DomainCase("a NUL byte at the start", "\u{0}code.example", false),
        DomainCase("a user and an at sign", "user@code.example", false),
        DomainCase("a percent escape", "code%2Eexample", false),
        DomainCase("a backslash", "code\\example", false),
        DomainCase("a carriage return", "code.example\r", false),
        DomainCase("a line feed", "code.example\n", false),
        DomainCase("a port of 443", "code.example:443", false),
        DomainCase("an IPv4 address written in hex", "0x7f.0.0.1", false),
        DomainCase("a name under a last label in hex", "api.0x7f", false),
        DomainCase("a last label of one digit and letters", "code.example.9z", false),
        DomainCase("a digit first in an inner label only", "code.9z.example", true),
        DomainCase("an IPv4-mapped address", "::ffff:127.0.0.1", false),
        DomainCase("the known name under another name", "code.example.evil.example", true),
        DomainCase("the known name run into another label", "evilcode.example", true),
        DomainCase("Punycode, compared as plain ASCII", "xn--pple-43d.example", true),
    ]

    @Test(arguments: policyTable)
    func `text is a host name exactly when policy's observed-name rule says it is a name`(_ row: DomainCase<
        String,
        Bool
    >) {
        #expect((HostName(ObservedString(row.input)) != nil) == row.expected)
    }

    @Test(arguments: lookAlikes)
    func `look-alike text is never a host name, and is never repaired into one`(_ row: DomainCase<String, Bool>) {
        #expect((HostName(ObservedString(row.input)) != nil) == row.expected)
    }

    @Test func `letters are folded and one final dot is dropped`() throws {
        let name = try host("Api.CODE.Example.")
        #expect(name.bytes == Array("api.code.example".utf8))
        #expect(name.untrusted == "api.code.example")
        #expect(name.labelCount == 3)
        #expect(try name == host("api.code.example"))
    }

    @Test func `only ASCII capitals are folded, and nothing else is changed`() throws {
        let name = try host("A-Z_0.9-Q.Example")
        #expect(name.untrusted == "a-z_0.9-q.example")
    }

    @Test func `the most labels a host name can have is 127`() throws {
        let most = [String](repeating: "a", count: 127).joined(separator: ".")
        #expect(most.utf8.count == HostName.maximumBytes)
        #expect(try host(most).labelCount == HostName.maximumLabels)
        #expect(HostName(ObservedString("a." + most)) == nil)
    }

    @Test func `a list can hold a name of up to 16 labels, however long they are`() throws {
        for count in 1 ... HostName.maximumLabels {
            let name = try host([String](repeating: "a", count: count).joined(separator: "."))
            #expect(name.isListable == (count <= 16), "\(count) labels")
        }
        let long = [String](repeating: String(repeating: "a", count: 14), count: 16).joined(separator: ".")
        #expect(try host(long).isListable)
    }

    @Test func `a 4 KiB host made of one-byte labels is refused before any lookup`() {
        let text = [String](repeating: "a", count: 2048).joined(separator: ".")
        #expect(text.utf8.count == 4095)
        let observed = ObservedString(text)
        #expect(!observed.isTruncated)
        #expect(HostName(observed) == nil)
    }

    @Test func `text that was cut is not a host name, even where its kept part ends in a known name`() {
        let long = String(repeating: "a.", count: 2042) + "code.example" + ".evil.example"
        let observed = ObservedString(long)
        #expect(observed.isTruncated)
        #expect(observed.untrusted.hasSuffix("code.example"))
        #expect(HostName(observed) == nil)
    }

    @Test func `a 4,097-byte name is cut on the way in, so it is not a host name`() {
        let text = String(repeating: "a", count: 4097 - ".code.example".utf8.count) + ".code.example"
        #expect(text.utf8.count == 4097)
        #expect(HostName(ObservedString(text)) == nil)
    }

    @Test func `a short name from a record that says it was cut is not a host name`() throws {
        let json = Data(#"{"text":"code.example","truncated":true}"#.utf8)
        let observed = try JSONDecoder().decode(ObservedString.self, from: json)
        #expect(observed.isTruncated)
        #expect(HostName(observed) == nil)
    }

    @Test func `the name is never printed`() throws {
        let name = try host("secret.example")
        #expect("\(name)" == "<host name>")
        #expect(String(reflecting: name) == "<host name>")
        var dumped = ""
        dump(name, to: &dumped)
        #expect(!dumped.contains("secret"))
    }
}

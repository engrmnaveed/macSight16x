// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// One comparison: a domain, a host or a block against a destination. These are the tables of plan §7: names that
/// only look alike, and addresses at the edges of their blocks.
@Suite("Destination patterns")
struct DestinationPatternTests {
    static let domain = DestinationPattern.domain(Fixture.domain("code.example"))
    static let host = DestinationPattern.host(Fixture.domain("code.example"))
    static let label63 = String(repeating: "a", count: 63)

    /// Observed text, and whether it matches the domain `code.example` and the host `code.example`.
    @Test(arguments: [
        ("the name itself", "code.example", true, true),
        ("a name under it", "api.code.example", true, false),
        ("two levels under it", "eu.api.code.example", true, false),
        ("mixed case", "CODE.Example", true, true),
        ("mixed case and a final dot", "Code.Example.", true, true),
        ("a name under it in mixed case with a final dot", "Api.CODE.example.", true, false),
        ("an underscore label under it", "_service.code.example", true, false),
        ("a 63-byte label under it", "\(label63).code.example", true, false),
        ("a suffix that does not start at a label", "evilcode.example", false, false),
        ("a hyphen before the suffix", "evil-code.example", false, false),
        ("the name further left in a longer one", "code.example.evil.example", false, false),
        ("the name further left, ending in a dot", "code.example.evil.", false, false),
        ("a shorter last label", "code.exampl", false, false),
        ("a longer last label", "code.examples", false, false),
        ("a shorter first label", "ode.example", false, false),
        ("another first letter", "bode.example", false, false),
        ("a name under another first letter", "api.bode.example", false, false),
        ("another last letter", "code.exampla", false, false),
        ("its last label alone", "example", false, false),
        ("two final dots", "code.example..", false, false),
        ("a dot first", ".code.example", false, false),
        ("two dots in a row", "code..example", false, false),
        ("a wildcard", "*.code.example", false, false),
        ("a port", "code.example:443", false, false),
        ("a Cyrillic letter", "\u{0441}ode.example", false, false),
        ("a Cyrillic letter under it", "api.\u{0441}ode.example", false, false),
        ("a Punycode look-alike", "xn--cde-mkc.example", false, false),
        ("a 64-byte label under it", "\(String(repeating: "a", count: 64)).code.example", false, false),
        ("an address given as a name", "203.0.113.7", false, false),
        ("empty", "", false, false),
    ])
    func `a name matches only at a label boundary, byte for byte`(
        _ what: String,
        text: String,
        domainHit: Bool,
        hostHit: Bool
    ) {
        let destination = Fixture.named(text)
        #expect((Self.domain.match(destination) != nil) == domainHit, "domain: \(what)")
        #expect((Self.host.match(destination) != nil) == hostHit, "host: \(what)")
    }

    @Test func `a Kelvin sign is not the letter K`() {
        let host = DestinationPattern.host(Fixture.domain("kit.example"))
        // Swift's own comparison calls these equal once lower-cased; matching must not.
        #expect("\u{212A}it.example".lowercased() == "kit.example")
        #expect(host.match(Fixture.named("\u{212A}it.example")) == nil)
        #expect(host.match(Fixture.named("Kit.example")) != nil)
    }

    @Test func `a 4,097-byte name under the domain matches nothing`() {
        let text = String(repeating: "a.", count: 2042) + "api.code.example"
        #expect(text.utf8.count == 4100)
        #expect(Self.domain.match(Fixture.named(text)) == nil)
    }

    @Test func `the longest name that is not cut still matches`() {
        // 253 bytes: labels of 63, 63, 63 and 48 bytes and the domain's two, with five dots between.
        let labels = [label(63), label(63), label(63), label(48)]
        let text = (labels + ["code", "example"]).joined(separator: ".")
        #expect(text.utf8.count == 253)
        #expect(Self.domain.match(Fixture.named(text)) != nil)
        #expect(Self.domain.match(Fixture.named("a" + text)) == nil)
    }

    private func label(_ count: Int) -> String {
        String(repeating: "a", count: count)
    }

    @Test func `a name pattern does not match a destination with no name`() {
        #expect(Self.domain.match(Fixture.at(Fixture.documentationAddress)) == nil)
        #expect(Self.host.match(Fixture.at(Fixture.documentationAddress)) == nil)
    }

    @Test func `anywhere matches every destination, with or without a name or an address`() {
        #expect(DestinationPattern.anywhere.match(Fixture.named("code.example")) == .boundNameOrAddress)
        #expect(DestinationPattern.anywhere.match(Fixture.destination(address: nil)) == .boundNameOrAddress)
    }

    /// A block, an address, and whether the block holds it.
    @Test(arguments: [
        ("10.0.0.0/8", "9.255.255.255", false),
        ("10.0.0.0/8", "10.0.0.0", true),
        ("10.0.0.0/8", "10.255.255.255", true),
        ("10.0.0.0/8", "11.0.0.0", false),
        ("10.0.0.0/8", "::ffff:10.0.0.1", true),
        ("10.0.0.0/8", "64:ff9b::a00:1", false),
        ("10.0.0.0/8", "::10.0.0.1", false),
        ("0.0.0.0/0", "192.0.2.1", true),
        ("0.0.0.0/0", "203.0.113.255", true),
        ("0.0.0.0/0", "::ffff:192.0.2.1", true),
        ("0.0.0.0/0", "2001:db8::1", false),
        ("0.0.0.0/0", "::1", false),
        ("192.0.2.0/31", "192.0.1.255", false),
        ("192.0.2.0/31", "192.0.2.0", true),
        ("192.0.2.0/31", "192.0.2.1", true),
        ("192.0.2.0/31", "192.0.2.2", false),
        ("192.0.2.7/32", "192.0.2.6", false),
        ("192.0.2.7/32", "192.0.2.7", true),
        ("192.0.2.7/32", "192.0.2.8", false),
        ("192.0.2.7/32", "::ffff:192.0.2.7", true),
        ("198.51.100.128/25", "198.51.100.127", false),
        ("198.51.100.128/25", "198.51.100.128", true),
        ("198.51.100.128/25", "198.51.100.255", true),
        ("::/0", "2001:db8::1", true),
        ("::/0", "::1", true),
        ("::/0", "192.0.2.1", false),
        ("::/0", "::ffff:192.0.2.1", false),
        ("2001:db8::/32", "2001:db7:ffff:ffff:ffff:ffff:ffff:ffff", false),
        ("2001:db8::/32", "2001:db8::", true),
        ("2001:db8::/32", "2001:db8:ffff:ffff:ffff:ffff:ffff:ffff", true),
        ("2001:db8::/32", "2001:db9::", false),
        ("2001:db8::/32", "192.0.2.1", false),
        ("2001:db8:8000::/33", "2001:db8:7fff:ffff:ffff:ffff:ffff:ffff", false),
        ("2001:db8:8000::/33", "2001:db8:8000::", true),
        ("2001:db8:0:1::/64", "2001:db8:0:0:ffff:ffff:ffff:ffff", false),
        ("2001:db8:0:1::/64", "2001:db8:0:1::", true),
        ("2001:db8:0:1::/64", "2001:db8:0:1:ffff:ffff:ffff:ffff", true),
        ("2001:db8:0:1::/64", "2001:db8:0:2::", false),
        ("2001:db8:0:1:8000::/65", "2001:db8:0:1:7fff:ffff:ffff:ffff", false),
        ("2001:db8:0:1:8000::/65", "2001:db8:0:1:8000::", true),
        ("2001:db8:0:1:8000::/65", "2001:db8:0:1:ffff:ffff:ffff:ffff", true),
        ("2001:db8:0:1:8000::/65", "2001:db8:0:2::", false),
        ("2001:db8::6/127", "2001:db8::5", false),
        ("2001:db8::6/127", "2001:db8::6", true),
        ("2001:db8::6/127", "2001:db8::7", true),
        ("2001:db8::6/127", "2001:db8::8", false),
        ("2001:db8::7/128", "2001:db8::6", false),
        ("2001:db8::7/128", "2001:db8::7", true),
        ("2001:db8::7/128", "2001:db8::8", false),
        ("64:ff9b::/96", "64:ff9b::a00:1", true),
        ("64:ff9b::/96", "10.0.0.1", false),
        ("::ffff:192.0.2.0/120", "192.0.2.5", true),
        ("::ffff:192.0.2.0/120", "::ffff:192.0.2.5", true),
        ("::ffff:192.0.2.0/120", "192.0.3.5", false),
    ])
    func `a block holds an address only within its prefix and family`(
        _ block: String,
        address: String,
        holds: Bool
    ) {
        let pattern = DestinationPattern.range(Address.range(block))
        let basis = pattern.match(Fixture.at(Address.any(address)))
        #expect((basis != nil) == holds, "\(block) holding \(address)")
        if holds {
            #expect(basis == .boundNameOrAddress)
        }
    }

    @Test(arguments: [
        ("127.0.0.0", true),
        ("127.0.0.1", true),
        ("127.255.255.255", true),
        ("126.255.255.255", false),
        ("128.0.0.0", false),
        ("::1", true),
        ("::ffff:127.0.0.1", true),
        ("::", false),
        ("::2", false),
        ("::127.0.0.1", false),
        ("192.0.2.1", false),
    ])
    func `loopback is 127.0.0.0/8 and ::1 in every form`(_ address: String, isLoopback: Bool) {
        let destination = Fixture.at(Address.any(address))
        let hit = AddressRange.loopback.contains { DestinationPattern.range($0).match(destination) != nil }
        #expect(hit == isLoopback, "\(address)")
    }

    @Test func `a block does not match a destination whose address is unknown`() {
        let pattern = DestinationPattern.range(Address.range("0.0.0.0/0"))
        #expect(pattern.match(Fixture.destination([Fixture.name("code.example")], address: nil)) == nil)
    }
}

// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A far end written as one text: the address as `InternetAddress.sentenceText` writes it from its bytes, then ":" and
/// the port, an IPv6 address in square brackets before a port.
struct EndpointSentenceTests {
    static let formatter = Formats.formatter

    /// A mapped IPv4 address as its eight groups: `::ffff:203.0.113.77`.
    static let mapped = InternetAddress.ipv6(high: 0, low: 0x0000_FFFF_CB00_714D)

    @Test(arguments: [
        (InternetAddress.ipv4(203, 0, 113, 77), 443 as UInt16, "203.0.113.77:443"),
        (.ipv4(127, 0, 0, 1), 5432, "127.0.0.1:5432"),
        (.ipv4(192, 168, 1, 24), 1, "192.168.1.24:1"),
        (.ipv4(198, 51, 100, 10), 65535, "198.51.100.10:65535"),
        // IPv6, in RFC 5952's form, in brackets.
        (.ipv6(high: 0x2001_0DB8_0000_0000, low: 0x0000_0000_0000_0007), 443, "[2001:db8::7]:443"),
        (.ipv6(high: 0, low: 1), 8787, "[::1]:8787"),
        // Link-local.
        (.ipv6(high: 0xFE80_0000_0000_0000, low: 1), 22, "[fe80::1]:22"),
        // An address in the well-known prefix for translating IPv4, in mixed notation (RFC 5952 §5).
        (.ipv6(high: 0x0064_FF9B_0000_0000, low: 0x0000_0000_C000_0201), 443, "[64:ff9b::192.0.2.1]:443"),
        // An IPv4-mapped address is the IPv4 address it carries, and is not bracketed.
        (mapped, 443, "203.0.113.77:443"),
    ])
    func `an endpoint is its address and port, an IPv6 address in brackets`(
        address: InternetAddress, port: UInt16, expected: String
    ) {
        #expect(Endpoint(address: address, port: port).sentenceText(formatter: Self.formatter) == expected)
    }

    /// A port that cannot be one is left out with its colon, and an IPv6 address is then not bracketed.
    @Test func `a port of zero is left out`() {
        #expect(Endpoint(address: .ipv4(203, 0, 113, 77), port: 0).sentenceText(formatter: Self.formatter)
            == "203.0.113.77")
        let documentation = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 7)
        #expect(Endpoint(address: documentation, port: 0).sentenceText(formatter: Self.formatter) == "2001:db8::7")
    }

    /// The address part is the one every sentence uses.
    @Test func `its address is the sentences' address text`() {
        let linkLocal = InternetAddress.ipv6(high: 0xFE80_0000_0000_0000, low: 1)
        for address in [InternetAddress.ipv4(203, 0, 113, 77), Self.mapped, linkLocal] {
            let text = Endpoint(address: address, port: 443).sentenceText(formatter: Self.formatter)
            #expect(text.contains(address.sentenceText))
        }
    }

    @Test func `the text is ASCII, made from bytes alone`() {
        let text = Endpoint(address: Self.mapped, port: 443).sentenceText(formatter: Self.formatter)
        #expect(text.allSatisfy { $0.isASCII })
    }
}

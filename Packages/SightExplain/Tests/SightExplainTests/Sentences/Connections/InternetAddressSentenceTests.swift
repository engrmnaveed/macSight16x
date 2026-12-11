// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import SightNet
import Testing

/// An address as a sentence writes it: dotted IPv4, and IPv6 in RFC 5952's form. Addresses are from the documentation
/// ranges.
struct InternetAddressSentenceTests {
    static func ipv6(_ groups: [UInt16]) -> InternetAddress {
        let high = groups.prefix(4).reduce(UInt64(0)) { $0 << 16 | UInt64($1) }
        let low = groups.suffix(4).reduce(UInt64(0)) { $0 << 16 | UInt64($1) }
        return .ipv6(high: high, low: low)
    }

    @Test(arguments: [
        (InternetAddress.ipv4(203, 0, 113, 42), "203.0.113.42"),
        (.ipv4(0, 0, 0, 0), "0.0.0.0"),
        (ipv6([0, 0, 0, 0, 0, 0xFFFF, 0xCB00, 0x712A]), "203.0.113.42"),
        (ipv6([0x2001, 0xDB8, 0, 0, 0, 0, 0, 1]), "2001:db8::1"),
        (ipv6([0, 0, 0, 0, 0, 0, 0, 0]), "::"),
        (ipv6([0, 0, 0, 0, 0, 0, 0, 1]), "::1"),
        (ipv6([1, 0, 0, 0, 0, 0, 0, 0]), "1::"),
        (ipv6([0x2001, 0xDB8, 0, 0, 1, 0, 0, 1]), "2001:db8::1:0:0:1"),
        (ipv6([0x2001, 0xDB8, 0, 1, 0, 0, 0, 1]), "2001:db8:0:1::1"),
        (ipv6([0x2001, 0xDB8, 0, 1, 1, 1, 1, 1]), "2001:db8:0:1:1:1:1:1"),
        (ipv6([0x2001, 0x0DB8, 0x00AB, 0x0C00, 0xFFFF, 0x0001, 0x0010, 0x0100]), "2001:db8:ab:c00:ffff:1:10:100"),
        // The well-known prefix for translating IPv4 (RFC 6052), in mixed notation (RFC 5952 §5; ruling R11).
        (ipv6([0x64, 0xFF9B, 0, 0, 0, 0, 0xC000, 0x0201]), "64:ff9b::192.0.2.1"),
        (ipv6([0x64, 0xFF9B, 0, 0, 0, 0, 0, 0]), "64:ff9b::0.0.0.0"),
        // Only that prefix: one group off is written in hex.
        (ipv6([0x64, 0xFF9B, 0, 0, 0, 1, 0xC000, 0x0201]), "64:ff9b::1:c000:201"),
    ])
    func `an address is written in its usual short form`(_ address: InternetAddress, _ text: String) {
        #expect(address.sentenceText == text)
    }
}

// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import Testing

/// "This Mac only" comes from the address alone.
@Suite("Address classes")
struct AddressClassTests {
    static let thisMac: [(String, InternetAddress)] = [
        ("127.0.0.1", .ipv4(127, 0, 0, 1)),
        ("127.0.0.0, the first of the block", .ipv4(127, 0, 0, 0)),
        ("127.255.255.255, the last of the block", .ipv4(127, 255, 255, 255)),
        ("127.1.2.3", .ipv4(127, 1, 2, 3)),
        ("::1", .ipv6(high: 0, low: 1)),
        ("::ffff:127.0.0.1", .ipv6(high: 0, low: 0xFFFF_7F00_0001)),
        ("::ffff:127.255.255.255", .ipv6(high: 0, low: 0xFFFF_7FFF_FFFF)),
    ]

    static let elsewhere: [(String, InternetAddress)] = [
        ("126.255.255.255, just below the block", .ipv4(126, 255, 255, 255)),
        ("128.0.0.0, just above the block", .ipv4(128, 0, 0, 0)),
        ("0.0.0.0, which is not this Mac's loopback however the system routes it", .ipv4(0, 0, 0, 0)),
        ("a documentation address", .ipv4(203, 0, 113, 7)),
        ("a private-network address", .ipv4(192, 168, 1, 10)),
        ("a link-local address", .ipv4(169, 254, 1, 1)),
        ("::, the unspecified IPv6 address", .ipv6(high: 0, low: 0)),
        ("::2", .ipv6(high: 0, low: 2)),
        ("::1 with a bit set above it", .ipv6(high: 1, low: 1)),
        ("::ffff:126.255.255.255", .ipv6(high: 0, low: 0xFFFF_7EFF_FFFF)),
        ("::ffff:128.0.0.0", .ipv6(high: 0, low: 0xFFFF_8000_0000)),
        ("::127.0.0.1, the old IPv4-compatible form, which is not mapped", .ipv6(high: 0, low: 0x7F00_0001)),
        ("::fffe:127.0.0.1, one bit short of the mapped prefix", .ipv6(high: 0, low: 0xFFFE_7F00_0001)),
        ("::feff:127.0.0.1, one bit short in the prefix's other byte", .ipv6(high: 0, low: 0xFEFF_7F00_0001)),
        ("::ff:127.0.0.1, half the mapped prefix", .ipv6(high: 0, low: 0x00FF_7F00_0001)),
        ("64:ff9b::127.0.0.1, a translated address, which is not mapped", .ipv6(
            high: 0x0064_FF9B_0000_0000,
            low: 0x7F00_0001
        )),
        ("a documentation IPv6 address", .ipv6(high: 0x2001_0DB8_0000_0000, low: 1)),
        ("fe80::1, link-local", .ipv6(high: 0xFE80_0000_0000_0000, low: 1)),
    ]

    @Test(arguments: thisMac)
    func `loopback addresses are this Mac only`(_ what: String, address: InternetAddress) {
        #expect(address.addressClass == .thisMacOnly, "\(what)")
    }

    @Test(arguments: elsewhere)
    func `every other address is not`(_ what: String, address: InternetAddress) {
        #expect(address.addressClass == .other, "\(what)")
    }
}

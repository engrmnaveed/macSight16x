// SPDX-License-Identifier: Apache-2.0

@testable import SightNet
import Testing

/// The one definition of "this Mac": the blocks the classes are made of, which side of a flow each counts on, and
/// the one reading of an IPv4-mapped address that matching and the classes share.
@Suite("Address classes: the blocks")
struct AddressClassBlockTests {
    @Test func `the classes are made of four blocks, in a fixed order`() {
        let blocks = AddressClass.blocks.map { ($0.first, $0.length, $0.addressClass) }
        #expect(blocks.count == 4)
        #expect(blocks[0] == (.ipv4(127, 0, 0, 0), 8, .thisMacOnly))
        #expect(blocks[1] == (.ipv4(0, 0, 0, 0), 32, .unspecified))
        #expect(blocks[2] == (.ipv6(high: 0, low: 1), 128, .thisMacOnly))
        #expect(blocks[3] == (.ipv6(high: 0, low: 0), 128, .unspecified))
    }

    @Test func `loopback is this Mac on either side, the unspecified addresses only as an outbound flow's far end`() {
        #expect(AddressClass.thisMacOnly.isThisMac(asFarEndOf: .outbound))
        #expect(AddressClass.thisMacOnly.isThisMac(asFarEndOf: .inbound))
        #expect(AddressClass.unspecified.isThisMac(asFarEndOf: .outbound))
        #expect(!AddressClass.unspecified.isThisMac(asFarEndOf: .inbound))
        #expect(!AddressClass.other.isThisMac(asFarEndOf: .outbound))
        #expect(!AddressClass.other.isThisMac(asFarEndOf: .inbound))
    }

    @Test(arguments: [
        ("::ffff:127.0.0.1", InternetAddress.ipv6(high: 0, low: 0xFFFF_7F00_0001), InternetAddress.ipv4(127, 0, 0, 1)),
        ("::ffff:0.0.0.0", .ipv6(high: 0, low: 0xFFFF_0000_0000), .ipv4(0, 0, 0, 0)),
        ("::ffff:203.0.113.7", .ipv6(high: 0, low: 0xFFFF_CB00_7107), .ipv4(203, 0, 113, 7)),
        (
            "::127.0.0.1, the old IPv4-compatible form",
            .ipv6(high: 0, low: 0x7F00_0001),
            .ipv6(high: 0, low: 0x7F00_0001)
        ),
        ("::fffe:127.0.0.1", .ipv6(high: 0, low: 0xFFFE_7F00_0001), .ipv6(high: 0, low: 0xFFFE_7F00_0001)),
        ("::1:ffff:127.0.0.1", .ipv6(high: 0, low: 0x1_FFFF_7F00_0001), .ipv6(high: 0, low: 0x1_FFFF_7F00_0001)),
        ("1::ffff:127.0.0.1", .ipv6(high: 1, low: 0xFFFF_7F00_0001), .ipv6(high: 1, low: 0xFFFF_7F00_0001)),
        (
            "64:ff9b::127.0.0.1, NAT64",
            .ipv6(high: 0x0064_FF9B_0000_0000, low: 0x7F00_0001),
            .ipv6(high: 0x0064_FF9B_0000_0000, low: 0x7F00_0001)
        ),
        ("an IPv4 address", .ipv4(127, 0, 0, 1), .ipv4(127, 0, 0, 1)),
    ])
    func `only an IPv4-mapped address is read as IPv4`(
        _ what: String,
        address: InternetAddress,
        read: InternetAddress
    ) {
        #expect(address.ipv4MappedAsIPv4 == read, "\(what)")
    }

    @Test func `a block holds an address of its family whose first bits are its own`() {
        let loopback = InternetAddress.ipv4(127, 0, 0, 0)
        #expect(InternetAddress.ipv4(127, 255, 255, 255).hasPrefix(loopback, length: 8))
        #expect(!InternetAddress.ipv4(126, 255, 255, 255).hasPrefix(loopback, length: 8))
        #expect(!InternetAddress.ipv4(127, 0, 0, 1).hasPrefix(loopback, length: 32))
        #expect(InternetAddress.ipv4(1, 2, 3, 4).hasPrefix(loopback, length: 0))
        #expect(!InternetAddress.ipv6(high: 0, low: 0x7F00_0000).hasPrefix(loopback, length: 8))
        #expect(InternetAddress.ipv6(high: 0, low: 1).hasPrefix(.ipv6(high: 0, low: 1), length: 128))
        #expect(!InternetAddress.ipv6(high: 0, low: 3).hasPrefix(.ipv6(high: 0, low: 1), length: 128))
        #expect(InternetAddress.ipv6(high: 0, low: 3).hasPrefix(.ipv6(high: 0, low: 1), length: 127) == false)
        #expect(InternetAddress.ipv6(high: 0, low: 3).hasPrefix(.ipv6(high: 0, low: 2), length: 127))
        #expect(!InternetAddress.ipv6(high: 1, low: 0).hasPrefix(.ipv6(high: 0, low: 0), length: 64))
        #expect(InternetAddress.ipv6(high: 1, low: 0).hasPrefix(.ipv6(high: 0, low: 0), length: 63))
        #expect(InternetAddress.ipv6(high: 0, low: 5).hasPrefix(.ipv6(high: 0, low: 0), length: 64))
    }
}

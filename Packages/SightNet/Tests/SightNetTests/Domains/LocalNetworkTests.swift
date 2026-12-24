// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

/// Link-local and private addresses are told from every other address by the address alone, at both edges of each
/// block, and nothing next to a block is taken for it.
@Suite("Addresses of a local network")
struct LocalNetworkTests {
    static let linkLocal: [(String, InternetAddress)] = [
        ("169.254.0.0, the first of the block", .ipv4(169, 254, 0, 0)),
        ("169.254.7.12", .ipv4(169, 254, 7, 12)),
        ("169.254.255.255, the last of the block", .ipv4(169, 254, 255, 255)),
        ("fe80::, the first of the block", .ipv6(high: 0xFE80_0000_0000_0000, low: 0)),
        ("fe80::1", .ipv6(high: 0xFE80_0000_0000_0000, low: 1)),
        ("febf:…:ffff, the last of the block", .ipv6(high: 0xFEBF_FFFF_FFFF_FFFF, low: .max)),
        ("::ffff:169.254.7.12", .ipv6(high: 0, low: 0xFFFF_A9FE_070C)),
    ]

    static let privateUse: [(String, InternetAddress)] = [
        ("10.0.0.0, the first of the block", .ipv4(10, 0, 0, 0)),
        ("10.255.255.255, the last of the block", .ipv4(10, 255, 255, 255)),
        ("172.16.0.0, the first of the block", .ipv4(172, 16, 0, 0)),
        ("172.31.255.255, the last of the block", .ipv4(172, 31, 255, 255)),
        ("192.168.0.0, the first of the block", .ipv4(192, 168, 0, 0)),
        ("192.168.255.255, the last of the block", .ipv4(192, 168, 255, 255)),
        ("fc00::, the first of the block", .ipv6(high: 0xFC00_0000_0000_0000, low: 0)),
        ("fd12:3456:789a::1", .ipv6(high: 0xFD12_3456_789A_0000, low: 1)),
        ("fdff:…:ffff, the last of the block", .ipv6(high: 0xFDFF_FFFF_FFFF_FFFF, low: .max)),
        ("::ffff:10.0.0.1", .ipv6(high: 0, low: 0xFFFF_0A00_0001)),
        ("::ffff:172.16.0.1", .ipv6(high: 0, low: 0xFFFF_AC10_0001)),
        ("::ffff:192.168.1.20", .ipv6(high: 0, low: 0xFFFF_C0A8_0114)),
    ]

    static let neither: [(String, InternetAddress)] = [
        ("9.255.255.255, just below 10.0.0.0/8", .ipv4(9, 255, 255, 255)),
        ("11.0.0.0, just above it", .ipv4(11, 0, 0, 0)),
        ("172.15.255.255, just below 172.16.0.0/12", .ipv4(172, 15, 255, 255)),
        ("172.32.0.0, just above it", .ipv4(172, 32, 0, 0)),
        ("192.167.255.255, just below 192.168.0.0/16", .ipv4(192, 167, 255, 255)),
        ("192.169.0.0, just above it", .ipv4(192, 169, 0, 0)),
        ("169.253.255.255, just below 169.254.0.0/16", .ipv4(169, 253, 255, 255)),
        ("169.255.0.0, just above it", .ipv4(169, 255, 0, 0)),
        ("100.64.0.0, the first of the range carriers share", .ipv4(100, 64, 0, 0)),
        ("100.100.100.100, inside it", .ipv4(100, 100, 100, 100)),
        ("100.127.255.255, the last of it", .ipv4(100, 127, 255, 255)),
        ("224.0.0.251, multicast on the local link", .ipv4(224, 0, 0, 251)),
        ("239.255.255.250, multicast", .ipv4(239, 255, 255, 250)),
        ("255.255.255.255, broadcast", .ipv4(255, 255, 255, 255)),
        ("127.0.0.1, this Mac", .ipv4(127, 0, 0, 1)),
        ("0.0.0.0, unspecified", .ipv4(0, 0, 0, 0)),
        ("a documentation address", .ipv4(203, 0, 113, 7)),
        ("fbff:…:ffff, just below fc00::/7", .ipv6(high: 0xFBFF_FFFF_FFFF_FFFF, low: .max)),
        ("fe00::, just above it", .ipv6(high: 0xFE00_0000_0000_0000, low: 0)),
        ("fe7f:…:ffff, just below fe80::/10", .ipv6(high: 0xFE7F_FFFF_FFFF_FFFF, low: .max)),
        ("fec0::, just above it", .ipv6(high: 0xFEC0_0000_0000_0000, low: 0)),
        ("ff02::fb, multicast on the local link", .ipv6(high: 0xFF02_0000_0000_0000, low: 0xFB)),
        ("::1, this Mac", .ipv6(high: 0, low: 1)),
        ("::, unspecified", .ipv6(high: 0, low: 0)),
        ("a documentation IPv6 address", .ipv6(high: 0x2001_0DB8_0000_0000, low: 1)),
        ("::ffff:100.64.0.1", .ipv6(high: 0, low: 0xFFFF_6440_0001)),
        ("::ffff:11.0.0.0", .ipv6(high: 0, low: 0xFFFF_0B00_0000)),
        ("::192.168.1.20, the old IPv4-compatible form, which is not mapped", .ipv6(high: 0, low: 0xC0A8_0114)),
        ("64:ff9b::192.168.1.20, a translated address, which is not mapped", .ipv6(
            high: 0x0064_FF9B_0000_0000,
            low: 0xC0A8_0114
        )),
    ]

    @Test(arguments: linkLocal)
    func `link-local addresses are the network this Mac is attached to`(_ what: String, address: InternetAddress) {
        #expect(address.localNetwork == .linkLocal, "\(what)")
    }

    @Test(arguments: privateUse)
    func `private addresses are of a private network`(_ what: String, address: InternetAddress) {
        #expect(address.localNetwork == .privateUse, "\(what)")
    }

    @Test(arguments: neither)
    func `any other address is of neither, a carrier's shared range among them`(
        _ what: String,
        address: InternetAddress
    ) {
        #expect(address.localNetwork == nil, "\(what)")
    }

    /// The question is a second one, asked beside the address classes: what is this Mac is theirs alone to say, and an
    /// address of a local network stays `other` to them, so the policy and what is stored read it as before.
    @Test func `an address of a local network is no class of its own`() {
        for (what, address) in Self.linkLocal + Self.privateUse {
            #expect(address.addressClass == .other, "\(what)")
        }
        for (what, address) in AddressClassTests.thisMac + AddressClassTests.unspecified {
            #expect(address.localNetwork == nil, "\(what)")
        }
    }
}

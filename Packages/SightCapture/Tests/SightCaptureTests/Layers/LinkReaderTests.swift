// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Ethernet frames and ARP messages.
@Suite("Layers: Ethernet and ARP")
struct LinkReaderTests {
    @Test func `an ARP question decodes, and the frame's padding is its trailer`() {
        let tree = decode(Packet.ethernet(0x0806, Packet.arp() + [UInt8](repeating: 0, count: 18)))
        #expect(tree.outline == """
        ethernet 0..<60
          - destination 0..<6 = 00:00:5e:00:53:02
          - source 6..<12 = 00:00:5e:00:53:01
          - type 12..<14 = 2054
          - trailer 42..<60 = bytes
          arp 14..<42
            - hardwareType 14..<16 = 1
            - protocolType 16..<18 = 2048
            - hardwareLength 18..<19 = 6 bytes (6)
            - protocolLength 19..<20 = 4 bytes (4)
            - operation 20..<22 = 1
            - senderHardware 22..<28 = 00:00:5e:00:53:01
            - senderProtocol 28..<32 = 192.0.2.10
            - targetHardware 32..<38 = 00:00:00:00:00:00
            - targetProtocol 38..<42 = 192.0.2.1
        """)
    }

    @Test func `ARP addresses of other kinds are bytes as long as the message says, and none when it says none`() {
        let other = Packet.ethernet(0x0806, hex("0006 1234 02 03 0002 a1a2 b1b2b3 c1c2 d1d2d3"))
        #expect(decode(other).outline(.arp) == """
        arp 14..<32
          - hardwareType 14..<16 = 6
          - protocolType 16..<18 = 4660
          - hardwareLength 18..<19 = 2 bytes (2)
          - protocolLength 19..<20 = 3 bytes (3)
          - operation 20..<22 = 2
          - senderHardware 22..<24 = bytes
          - senderProtocol 24..<27 = bytes
          - targetHardware 27..<29 = bytes
          - targetProtocol 29..<32 = bytes
        """)
        // Ethernet and IPv4 by their types, but not by their lengths.
        let odd = decode(Packet.ethernet(0x0806, hex("0001 0800 02 00 0001 a1a2 c1c2")))
        #expect(odd.layer(.arp)?.condition == .decoded)
        #expect(odd.layer(.arp)?.field(.arp(.senderHardware))?.value == .bytes)
        #expect(odd.layer(.arp)?.field(.arp(.senderProtocol)) == nil)
    }

    /// Hardware type 6 is IEEE 802 networks and protocol type 0x86DD is IPv6: neither is what the lengths suggest.
    @Test func `ARP addresses of the usual lengths and other kinds are bytes`() {
        let addresses = Packet.here + Packet.source4 + Packet.there + Packet.destination4
        let hardware = decode(Packet.ethernet(0x0806, hex("0006 0800 06 04 0001") + addresses)).layer(.arp)
        #expect(hardware?.field(.arp(.senderHardware))?.value == .bytes)
        #expect(hardware?.field(.arp(.targetHardware))?.value == .bytes)
        #expect(hardware?.field(.arp(.senderProtocol))?.value == .address(.ipv4(192, 0, 2, 10)))
        let other = decode(Packet.ethernet(0x0806, hex("0001 86dd 06 04 0001") + addresses)).layer(.arp)
        #expect(other?.field(.arp(.senderHardware))?.value == .hardwareAddress(HardwareAddress(value: 0x5E00_5301)))
        #expect(other?.field(.arp(.senderProtocol))?.value == .bytes)
        #expect(other?.field(.arp(.targetProtocol))?.value == .bytes)
    }

    @Test func `a provider's tag and a customer's are both read`() {
        let tags = [hex("88a8 2064"), hex("8100 0fff")]
        let tree = decode(Packet.ethernet(0x0800, Packet.ipv4(17, Packet.udp()), tags: tags))
        #expect(tree.summary == "ethernet, ipv4, udp")
        #expect(tree.layers[0].fields.map(\.name) == [
            .ethernet(.destination), .ethernet(.source), .ethernet(.tag), .ethernet(.tag), .ethernet(.type),
        ])
        let vlans = tree.layers[0].fields.compactMap { $0.first(.ethernet(.tagVLAN))?.value }
        #expect(vlans == [.number(100), .number(4095)])
    }

    @Test func `a frame that states a length bounds what it carries, and the rest is its trailer`() {
        let tree = decode(Packet.ethernet(5, [1, 2, 3, 4, 5, 0, 0, 0]))
        #expect(tree.outline == """
        ethernet 0..<22
          - destination 0..<6 = 00:00:5e:00:53:02
          - source 6..<12 = 00:00:5e:00:53:01
          - length 12..<14 = 5 bytes (5)
          - trailer 19..<22 = bytes
          data 14..<19 not decoded: noDecoder
        """)
        #expect(decode(Packet.ethernet(0, [9, 9])).outline.hasSuffix("- trailer 14..<16 = bytes"))
        // The capture kept two of the five bytes.
        let cut = decode(Packet.ethernet(5, [1, 2]), originalLength: 60)
        #expect(cut.layers[0].missingBytes == .known(44))
        #expect(cut.layers[0].carried.map(\.missingBytes) == [.known(3)])
    }

    @Test(arguments: [
        // A length of all but one byte of what is there, then one past it.
        (1500, 1500, "ethernet, data (noDecoder)"),
        (1500, 1499, "ethernet (malformed length)"),
        (1501, 1600, "ethernet (malformed typeOrLength)"),
        (1535, 1600, "ethernet (malformed typeOrLength)"),
        (1536, 1600, "ethernet, data (noDecoder)"),
        (0x88CC, 4, "ethernet, data (noDecoder)"),
        (0x88CC, 0, "ethernet"),
        (0x0800, 0, "ethernet, ipv4 (malformed endsInside)"),
        (0x0806, 7, "ethernet, arp (malformed endsInside)"),
        (0x8100, 1, "ethernet (malformed endsInside)"),
        (0x8100, 2, "ethernet (malformed endsInside)"),
    ])
    func `the type or length says what follows`(type: Int, count: Int, summary: String) {
        let tree = decode(Packet.ethernet(type, [UInt8](repeating: 0, count: count)))
        #expect(tree.summary == summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test(arguments: [
        ("addresses that run past the frame", "0001 0800 06 04 0001 00005e005301", "arp (malformed length)"),
        ("a message that ends inside its fixed fields", "0001 0800 06", "arp (malformed endsInside)"),
        ("no addresses at all", "0001 0800 00 00 0001", "arp"),
    ])
    func `an ARP message is held to its lengths`(name: String, message: String, summary: String) {
        let tree = decode(Packet.ethernet(0x0806, hex(message)))
        #expect(tree.summary == "ethernet, " + summary, "\(name)")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty, "\(name)")
    }
}

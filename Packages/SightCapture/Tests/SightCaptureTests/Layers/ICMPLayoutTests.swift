// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Where each field of each ICMP message is, by the RFCs' figures: every message the decoders read, with a value of its
/// own in every field, so that none can be taken for another.
@Suite("Layers: ICMP layouts")
struct ICMPLayoutTests {
    /// A message, and its fields after the type, the code and the checksum, which all messages have.
    struct Layout: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var type: UInt8
        var code: UInt8 = 0
        /// The message's bytes after the checksum.
        var rest: [UInt8]
        /// The fields in `rest`, as `Layer.layout` writes them.
        var fields: String
        /// Where in the message what it carries is: one place, or none.
        var carried: [Range<Int>]

        init(
            _ name: String,
            _ type: UInt8,
            code: UInt8 = 0,
            _ rest: [UInt8],
            _ fields: String,
            carries carried: Range<Int>? = nil
        ) {
            testDescription = name
            self.type = type
            self.code = code
            self.rest = rest
            self.fields = fields
            self.carried = carried.map { [$0] } ?? []
        }

        /// Every field, the first three with the values `Packet.icmp` gives them.
        var layout: String {
            "type 0..<1 = \(type)\ncode 1..<2 = \(code)\nchecksum 2..<4 = 61453" + (fields.isEmpty ? "" : "\n" + fields)
        }
    }

    static let quoted4 = ICMPReaderTests.quoted4
    static let quoted6 = ICMPReaderTests.quoted6

    /// RFC 792, with the length of the quoted packet as RFC 4884 §4.1 to §4.3 add it: 7 words of four bytes.
    static let messages: [Layout] = [
        Layout("an echo reply", 0, hex("0102 0304 aabb"), """
        identifier 4..<6 = 258
        sequence 6..<8 = 772
        """, carries: 8 ..< 10),
        Layout("an echo request", 8, hex("0102 0304 aabb"), """
        identifier 4..<6 = 258
        sequence 6..<8 = 772
        """, carries: 8 ..< 10),
        Layout("an unreachable destination", 3, code: 1, hex("05 07 0809") + quoted4, """
        unused 4..<5 = 5
        quotedLength 5..<6 = 28 bytes (7)
        unused 6..<8 = 2057
        """, carries: 8 ..< 36),
        // RFC 1191 §4.
        Layout("a packet too large to pass whole", 3, code: 4, hex("05 07 0578") + quoted4, """
        unused 4..<5 = 5
        quotedLength 5..<6 = 28 bytes (7)
        nextHopMTU 6..<8 = 1400
        """, carries: 8 ..< 36),
        Layout("a source quench", 4, hex("01020304") + quoted4, "unused 4..<8 = 16909060", carries: 8 ..< 36),
        Layout("a redirect", 5, code: 1, hex("c0000201") + quoted4, "gateway 4..<8 = 192.0.2.1", carries: 8 ..< 36),
        Layout("a packet whose time ran out", 11, code: 1, hex("05 07 0809") + quoted4, """
        unused 4..<5 = 5
        quotedLength 5..<6 = 28 bytes (7)
        unused 6..<8 = 2057
        """, carries: 8 ..< 36),
        Layout("a parameter problem", 12, hex("14 07 0809") + quoted4, """
        pointer 4..<5 = 20
        quotedLength 5..<6 = 28 bytes (7)
        unused 6..<8 = 2057
        """, carries: 8 ..< 36),
        Layout("a timestamp request", 13, hex("0102 0304 00000005 00000006 00000007"), """
        identifier 4..<6 = 258
        sequence 6..<8 = 772
        originateTimestamp 8..<12 = 5
        receiveTimestamp 12..<16 = 6
        transmitTimestamp 16..<20 = 7
        """),
        Layout("a timestamp reply", 14, hex("0102 0304 00000005 00000006 00000007"), """
        identifier 4..<6 = 258
        sequence 6..<8 = 772
        originateTimestamp 8..<12 = 5
        receiveTimestamp 12..<16 = 6
        transmitTimestamp 16..<20 = 7
        """),
        Layout("another type", 42, hex("0102"), "", carries: 4 ..< 6),
    ]

    /// RFC 4443 §3 and §4, with the length of the quoted packet as RFC 4884 §4.4 and §4.5 add it: 6 words of eight
    /// bytes; and RFC 4861 §4.1 to §4.5.
    static let messages6: [Layout] = [
        Layout("an unreachable destination", 1, code: 4, hex("06 010203") + quoted6, """
        quotedLength 4..<5 = 48 bytes (6)
        reserved 5..<8 = 66051
        """, carries: 8 ..< 56),
        Layout("a packet too big", 2, hex("00000500") + quoted6, "mtu 4..<8 = 1280", carries: 8 ..< 56),
        Layout("a packet whose time ran out", 3, code: 1, hex("06 010203") + quoted6, """
        quotedLength 4..<5 = 48 bytes (6)
        reserved 5..<8 = 66051
        """, carries: 8 ..< 56),
        Layout("a parameter problem", 4, code: 1, hex("00000028") + quoted6, "pointer 4..<8 = 40", carries: 8 ..< 56),
        Layout("an echo request", 128, hex("0102 0304 aabb"), """
        identifier 4..<6 = 258
        sequence 6..<8 = 772
        """, carries: 8 ..< 10),
        Layout("an echo reply", 129, hex("0102 0304 aabb"), """
        identifier 4..<6 = 258
        sequence 6..<8 = 772
        """, carries: 8 ..< 10),
        Layout("a router solicitation", 133, hex("01020304"), "reserved 4..<8 = 16909060"),
        // The flags as RFC 5175 §3 lists them.
        Layout("a router advertisement", 134, hex("40 b5 0708 00000009 0000000a"), """
        hopLimit 4..<5 = 64
        managedAddresses 5..<6 bits 0..<1 = yes
        otherSettings 5..<6 bits 1..<2 = no
        isHomeAgent 5..<6 bits 2..<3 = yes
        routerPreference 5..<6 bits 3..<5 = 2
        isProxy 5..<6 bits 5..<6 = yes
        reserved 5..<6 bits 6..<8 = 1
        routerLifetime 6..<8 = 1800
        reachableTime 8..<12 = 9
        retransmitTime 12..<16 = 10
        """),
        Layout("a neighbor solicitation", 135, hex("01020304") + Packet.source6, """
        reserved 4..<8 = 16909060
        target 8..<24 = 2001:db8::a
        """),
        Layout("a neighbor advertisement", 136, hex("a1020304") + Packet.source6, """
        isRouter 4..<5 bits 0..<1 = yes
        isSolicited 4..<5 bits 1..<2 = no
        isOverride 4..<5 bits 2..<3 = yes
        reserved 4..<8 bits 3..<32 = 16909060
        target 8..<24 = 2001:db8::a
        """),
        Layout("a redirect", 137, hex("01020304") + Packet.source6 + Packet.destination6, """
        reserved 4..<8 = 16909060
        target 8..<24 = 2001:db8::a
        destination 24..<40 = 2001:db8:0:1::14
        """),
        Layout("another type", 143, hex("0102"), "", carries: 4 ..< 6),
    ]

    @Test(arguments: messages)
    func `each field of an ICMP message for IPv4 is where its RFC puts it`(_ test: Layout) throws {
        try Self.check(decode(Packet.ipv4(1, Packet.icmp(test.type, test.code, test.rest)), .ipv4), .icmp, test)
    }

    @Test(arguments: messages6)
    func `each field of an ICMP message for IPv6 is where its RFC puts it`(_ test: Layout) throws {
        try Self.check(decode(Packet.ipv6(58, Packet.icmp(test.type, test.code, test.rest)), .ipv6), .icmpv6, test)
    }

    static func check(_ tree: LayerTree, _ kind: LayerKind, _ test: Layout) throws {
        let message = try #require(tree.layer(kind))
        #expect(message.condition == .decoded)
        #expect(message.layout == test.layout)
        let start = message.range.lowerBound
        #expect(message.carried.map { $0.range.lowerBound - start ..< $0.range.upperBound - start } == test.carried)
        // An error's packet is quoted, and an echo's data is its own.
        #expect(message.carried.allSatisfy { $0.isQuoted == ($0.kind != .data) })
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// The other codes leave those two bytes unused, whatever they hold.
    @Test(arguments: UInt8(0) ... 15)
    func `only an error about a packet too large gives the next network's size`(code: UInt8) throws {
        let tree = decode(Packet.ipv4(1, Packet.icmp(3, code, hex("00 00 0578") + Self.quoted4)), .ipv4)
        let icmp = try #require(tree.layer(.icmp))
        #expect(icmp.fields.last?.name == (code == 4 ? .icmp(.nextHopMTU) : .icmp(.unused)))
        #expect(icmp.fields.last?.value == .number(1400))
    }

    /// An error quotes a packet of its own version. One that quotes the other breaks its format.
    @Test func `a quoted packet of the other version is malformed`() {
        let error4 = decode(Packet.ipv4(1, Packet.icmp(3, 1, hex("00000000") + Self.quoted6)), .ipv4)
        #expect(error4.summary == "ipv4, icmp, ipv4 (malformed version)")
        let error6 = decode(Packet.ipv6(58, Packet.icmp(1, 1, hex("00000000") + Self.quoted4)), .ipv6)
        #expect(error6.summary == "ipv6, icmpv6, ipv6 (malformed version)")
        for tree in [error4, error6] {
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }
}

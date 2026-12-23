// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// TCP segments and UDP datagrams.
@Suite("Layers: TCP and UDP")
struct TransportReaderTests {
    typealias Case = PacketCase

    static func tcp(_ options: String, _ payload: [UInt8] = []) -> [UInt8] {
        Packet.ipv4(6, Packet.tcp(payload, options: hex(options)))
    }

    @Test func `each option a segment may have decodes to its fields`() {
        // The largest segment, selective acknowledgment allowed, window scale, one with no reading here, two runs of
        // bytes received, the end of the list and its padding.
        let options = "0204 05b4 0402 0303 07 fd04 abcd 0512 00000001 00000002 00000003 00000004 00 ffffffff"
        let lines = decode(Self.tcp(options), .ipv4).outline(.tcp).split(separator: "\n")
        #expect(lines.drop { !$0.contains("- options") }.joined(separator: "\n") == """
          - options 40..<76
            - option 40..<44
              - optionKind 40..<41 = 2
              - optionLength 41..<42 = 4 bytes (4)
              - maximumSegmentSize 42..<44 = 1460
            - option 44..<46
              - optionKind 44..<45 = 4
              - optionLength 45..<46 = 2 bytes (2)
            - option 46..<49
              - optionKind 46..<47 = 3
              - optionLength 47..<48 = 3 bytes (3)
              - windowScale 48..<49 = 7
            - option 49..<53
              - optionKind 49..<50 = 253
              - optionLength 50..<51 = 4 bytes (4)
              - optionData 51..<53 = bytes
            - option 53..<71
              - optionKind 53..<54 = 5
              - optionLength 54..<55 = 18 bytes (18)
              - receivedFrom 55..<59 = 1
              - receivedTo 59..<63 = 2
              - receivedFrom 63..<67 = 3
              - receivedTo 67..<71 = 4
            - option 71..<72
              - optionKind 71..<72 = 0
            - optionPadding 72..<76 = bytes
        """)
    }

    /// The last of them is the one RFC 9768 §3.1.1 made of the reserved bit next to the others.
    @Test(arguments: zip(0 ..< 9, [
        LayerFieldName.TCP.finish, .synchronize, .reset, .push, .acknowledge, .urgent, .congestionEcho,
        .congestionWindowReduced, .accurateCongestion,
    ]))
    func `each flag is the bit the header gives it`(bit: Int, flag: LayerFieldName.TCP) throws {
        let tree = decode(Packet.ipv4(6, Packet.tcp(flags: 1 << bit)), .ipv4)
        let flags = try #require(tree.layer(.tcp)?.field(.tcp(.flags)))
        #expect(flags.parts.count == 9)
        #expect(flags.parts.filter { $0.value == .flag(true) }.map(\.name) == [.tcp(flag)])
        #expect(tree.layer(.tcp)?.field(.tcp(.reserved))?.value == .number(0))
    }

    @Test func `the three bits before the flags are reserved`() {
        let tcp = decode(Packet.ipv4(6, Packet.tcp(flags: 0xA00)), .ipv4).layer(.tcp)
        #expect(tcp?.field(.tcp(.reserved))?.value == .number(5))
        #expect(tcp?.field(.tcp(.flags))?.parts.allSatisfy { $0.value == .flag(false) } == true)
    }

    static let segments: [Case] = [
        Case(
            "a header of four words",
            Packet.ipv4(6, Packet.tcp([1], headerWords: 4)),
            "ipv4, tcp (malformed headerLength)"
        ),
        Case(
            "a header of no words",
            Packet.ipv4(6, Packet.tcp([1], headerWords: 0)),
            "ipv4, tcp (malformed headerLength)"
        ),
        Case(
            "a header longer than the segment",
            Packet.ipv4(6, Packet.tcp([1], headerWords: 6)),
            "ipv4, tcp (malformed headerLength)"
        ),
        Case("a header of the whole segment", tcp("01010101"), "ipv4, tcp"),
        Case(
            "a segment that ends inside its header",
            Packet.ipv4(6, Array(Packet.tcp().dropLast())),
            "ipv4, tcp (malformed endsInside)"
        ),
        Case("an option of length 0", tcp("fd000000"), "ipv4, tcp (malformed optionLength)"),
        Case("an option of length 1", tcp("fd010000"), "ipv4, tcp (malformed optionLength)"),
        Case("an option one past the header", tcp("fd050000", [1, 2, 3]), "ipv4, tcp (malformed optionLength)"),
        Case("an option to the header's end", tcp("fd040000", [1]), "ipv4, tcp, data (noDecoder)"),
        Case("an option with no room for its length", tcp("010101fd"), "ipv4, tcp (malformed endsInside)"),
        Case("a largest segment too short", tcp("02030100"), "ipv4, tcp (malformed optionLength)"),
        Case("a largest segment too long", tcp("02050100 00010101"), "ipv4, tcp (malformed optionLength)"),
        Case("a window scale too short", tcp("03020101"), "ipv4, tcp (malformed optionLength)"),
        Case("a window scale too long", tcp("03040100"), "ipv4, tcp (malformed optionLength)"),
        Case(
            "selective acknowledgment allowed, too long",
            tcp("04030100"),
            "ipv4, tcp (malformed optionLength)"
        ),
        Case("runs received, of none", tcp("05020101"), "ipv4, tcp (malformed optionLength)"),
        Case("runs received, of half a run", tcp("05060000 00010101"), "ipv4, tcp (malformed optionLength)"),
        Case(
            "runs received, of a run and a half",
            tcp("050e0000 00010000 00020000 00030101"),
            "ipv4, tcp (malformed optionLength)"
        ),
        Case("timestamps too short", tcp("08080000 00010000"), "ipv4, tcp (malformed optionLength)"),
        Case("timestamps too long", tcp("080c0000 00010000 00020000"), "ipv4, tcp (malformed optionLength)"),
    ]

    static let datagrams: [Case] = [
        Case("a datagram of its header", Packet.ipv4(17, Packet.udp()), "ipv4, udp"),
        Case("a length under the header", Packet.ipv4(17, Packet.udp([1], length: 7)), "ipv4, udp (malformed length)"),
        Case(
            "a length one past the packet",
            Packet.ipv4(17, Packet.udp([1], length: 10)),
            "ipv4, udp (malformed length)"
        ),
        Case(
            "a datagram that ends inside its header",
            Packet.ipv4(17, [1, 2, 3, 4, 5, 6, 7]),
            "ipv4, udp (malformed endsInside)"
        ),
    ]

    @Test(arguments: segments + datagrams)
    func `a segment and a datagram are held to their lengths`(_ test: Case) {
        let tree = decode(test.packet, .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `bytes after a datagram that ends sooner are the packet's trailer`() {
        let tree = decode(Packet.ipv4(17, Packet.udp([1, 2, 3], length: 9)), .ipv4)
        #expect(tree.summary == "ipv4, udp, data (noDecoder)")
        #expect(tree.layer(.ipv4)?.fields.last?.name == .trailer)
        #expect(tree.layer(.ipv4)?.fields.last?.range == 29 ..< 31)
        #expect(tree.layer(.udp)?.range == 20 ..< 29)
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import Testing

/// Measures what decoding one packet costs: ordinary ones, and the ones made to cost the most. It is only meaningful in
/// a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=layers swift test -c release -Xswiftc -enable-testing --package-path Packages/SightCapture \
///         --filter LayerCostTests
///
/// The results are printed; the figures in docs/engineering/architecture.md §10.2 come from it.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "layers"))
struct LayerCostTests {
    static let ordinary = [
        PacketCase(
            "a TCP segment of 1,000 bytes with timestamps, in IPv4",
            Packet.ipv4(6, Packet.tcp(
                [UInt8](repeating: 7, count: 1000),
                options: hex("0101 080a 00000001 00000002")
            )),
            "ipv4, tcp, data (noDecoder)"
        ).framed(0x0800),
        PacketCase(
            "a UDP datagram of 100 bytes in IPv6",
            Packet.ipv6(17, Packet.udp([UInt8](repeating: 7, count: 100))),
            "ipv6, udp, data (noDecoder)"
        ).framed(0x86DD),
        PacketCase(
            "an ICMP error that quotes a UDP datagram",
            Packet.ipv4(1, Packet.icmp(3, 3, hex("00000000") + ICMPReaderTests.quoted4)),
            "ipv4, icmp, ipv4, udp"
        ).framed(0x0800),
        PacketCase("a DHCP answer", Packet.dhcpPacket(DHCPReaderTests.offer), "ipv4, udp, dhcp").framed(0x0800),
        PacketCase("an HTTP request with ten headers", Packet.httpPacket(Packet.http(
            "GET /v1/items?id=7 HTTP/1.1", "Host: api.example.com", "Connection: keep-alive", "Cache-Control: no-cache",
            "User-Agent: Example/1.0 (made up for a test)", "Accept: text/html,application/json;q=0.9,*/*;q=0.8",
            "Referer: https://example.com/items?page=2", "Accept-Encoding: gzip, deflate, br",
            "Accept-Language: en-US,en;q=0.9", "Cookie: a=1; b=2", "Authorization: Bearer made-up"
        )), "ipv4, tcp, http").framed(0x0800),
    ]

    static let hostile = [
        PacketCase("sixteen IPv6 packets inside one another, each with sixteen headers", HostilePackets.nested, "")
            .framed(0x86DD),
        PacketCase("a router advertisement of 2,000 options, 256 of them read", HostilePackets.options, "")
            .framed(0x86DD),
        PacketCase("a DHCP message of 32,000 options, 256 of them read", HostileMessages.options, "").framed(0x0800),
        PacketCase(
            "an HTTP request of 930 headers with long names, 128 of them read",
            Packet.httpPacket(HostileMessages.headers(930, HostileMessages.name + ": a")),
            ""
        ).framed(0x0800),
        PacketCase(
            "an HTTP header of 980 parameters with long names",
            Packet.httpPacket(HostileMessages.headers(1, "A: " + HostileMessages.parameters)),
            ""
        ).framed(0x0800),
        PacketCase(
            "a request's target of 30,000 parameters with a name of one letter",
            Packet.httpPacket(request(30000)),
            ""
        ).framed(0x0800),
        PacketCase(
            "a request's target of 500,000 parameters with a name of one letter, in a jumbo payload",
            JumboPayloadTests.jumbo(6, Packet.tcp(request(500_000))),
            ""
        ).framed(0x86DD),
        PacketCase(
            "an HTTP header of 21,000 escaped percent signs",
            Packet.httpPacket(HostileMessages.headers(1, "A: " + String(repeating: "%25", count: 21000))),
            ""
        ).framed(0x0800),
        PacketCase(
            "a segment of 3,500 HTTP requests, 16 of them read",
            Packet.httpPacket([[UInt8]](repeating: Packet.http("GET / HTTP/1.1"), count: 3500).flatMap(\.self)),
            ""
        ).framed(0x0800),
        PacketCase(
            "a segment of 64,000 letters after a method",
            Packet.httpPacket(Array("GET ".utf8) + [UInt8](repeating: 0x61, count: 64000)),
            ""
        ).framed(0x0800),
    ]

    /// A request whose target has this many parameters, each looked at for nothing.
    private static func request(_ parameters: Int) -> [UInt8] {
        Packet.http("GET \(String(repeating: "s=", count: parameters)) HTTP/1.1")
    }

    @Test func `decoding an ordinary packet`() {
        for packet in Self.ordinary {
            #expect(decode(packet.packet).summary == packet.summary)
            Self.measure(packet, times: 200_000)
        }
        print("a field takes \(MemoryLayout<LayerField>.stride) bytes, a layer \(MemoryLayout<Layer>.stride)")
    }

    @Test func `decoding a hostile packet`() {
        for packet in Self.hostile {
            // As many bytes for each, so that the largest does not take minutes.
            Self.measure(packet, times: 100_000_000 / packet.packet.count)
        }
    }

    /// Decodes a packet many times, in five runs to show how far the machine moves the figure, and prints what one
    /// decoding took in each.
    private static func measure(_ packet: PacketCase, times count: Int) {
        let bytes = PcapngBytes(packet.packet)
        var layers = 0
        let runs = (0 ..< 5).map { _ in
            processorTime {
                for _ in 0 ..< count {
                    let tree = LayerTree(decoding: bytes, originalLength: bytes.count, linkType: .ethernet)
                    layers += tree.layers.count
                }
            }
        }
        #expect(layers >= count * 5)
        let each = runs.map { String(format: "%.2f", $0 / .microseconds(1) / Double(count)) }
        let fields = decode(packet.packet).everyLeaf.count
        print("\(packet.testDescription), \(bytes.count) bytes, \(fields) fields: \(each) microseconds")
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Writes small sample files for a person to open in Wireshark, the check the writer's tests cannot make (M4-01). It
/// runs only when given a folder to write them to:
///
///     SIGHT_PCAPNG_SAMPLES=/path/to/folder swift test --package-path Packages/SightCapture \
///         --filter PcapngSampleFileTests
///
/// Every name, address and number in them is invented, from the documentation ranges (RFC 5737, RFC 3849, RFC 7042)
/// and the documentation enterprise number (RFC 5612).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIGHT_PCAPNG_SAMPLES"] != nil))
struct PcapngSampleFileTests {
    static let ourMAC: [UInt8] = [0x00, 0x00, 0x5E, 0x00, 0x53, 0x01]
    static let peerMAC: [UInt8] = [0x00, 0x00, 0x5E, 0x00, 0x53, 0x02]
    static let ourIPv4: [UInt8] = [192, 0, 2, 10]
    static let peerIPv4: [UInt8] = [198, 51, 100, 20]
    static let otherIPv4: [UInt8] = [203, 0, 113, 5]
    static let ourIPv6: [UInt8] = [0x20, 0x01, 0x0D, 0xB8] + [UInt8](repeating: 0, count: 11) + [0x10]
    static let peerIPv6: [UInt8] = [0x20, 0x01, 0x0D, 0xB8] + [UInt8](repeating: 0, count: 11) + [0x20]
    static let payload = Array("example payload from a Sight test file".utf8)
    /// 2026-12-10 12:00:00 UTC, in nanoseconds.
    static let noon: UInt64 = 1_796_904_000_000_000_000

    /// The sample's blocks in one section of this byte order.
    static func blocks(_ order: PcapngByteOrder) -> [PcapngBlock] {
        let section = PcapngSection(
            byteOrder: order,
            hardware: Fixture.text("Example Hardware"),
            operatingSystem: Fixture.text("Example OS 1.0"),
            application: Fixture.text("\(SightProduct.name) sample file"),
            comments: [Fixture.text("Written by the SightCapture tests to check that Wireshark opens it cleanly.")]
        )
        return [.section(section), .interface(ethernet), .interface(raw)] + packets.map(PcapngBlock.packet)
    }

    /// An Ethernet interface with the options a capture of ours is likely to state.
    static let ethernet = PcapngInterface(
        linkType: .ethernet,
        snapLength: 65535,
        name: Fixture.text("example0"),
        interfaceDescription: Fixture.text("An invented Ethernet interface"),
        ipv4Addresses: [PcapngInterface.IPv4Address(address: .ipv4(192, 0, 2, 10), netmask: .ipv4(255, 255, 255, 0))],
        ipv6Addresses: [
            PcapngInterface.IPv6Address(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 0x10), prefixLength: 64),
        ],
        macAddress: PcapngBytes(ourMAC),
        speed: 1_000_000_000,
        timestampResolution: .nanoseconds,
        operatingSystem: Fixture.text("Example OS 1.0"),
        hardware: Fixture.text("Example NIC"),
        timeZoneName: Fixture.text("Etc/UTC")
    )

    /// An interface whose packets start at the IP header, counting in microseconds.
    static let raw = PcapngInterface(
        linkType: .raw,
        name: Fixture.text("example1"),
        interfaceDescription: Fixture.text("An invented interface with no link-layer header"),
        timestampResolution: .microseconds
    )

    /// A UDP request and reply over IPv4 and a UDP datagram over IPv6, on Ethernet, and an IPv4 datagram on the raw
    /// interface, each with its direction and its process.
    static let packets: [PcapngPacket] = {
        let outbound = PcapngPacketFlags(rawValue: PcapngPacketFlags(direction: .outbound).rawValue | 1 << 2)
        let inbound = PcapngPacketFlags(rawValue: PcapngPacketFlags(direction: .inbound).rawValue | 1 << 2)
        let process = PcapngPacket.ProcessThread(processID: 4242, threadID: 0)
        let request = Frame.ethernet(Frame.ipv4UDP(ourIPv4, peerIPv4, ports: (50000, 50001)), from: ourMAC, to: peerMAC)
        let reply = Frame.ethernet(Frame.ipv4UDP(peerIPv4, ourIPv4, ports: (50001, 50000)), from: peerMAC, to: ourMAC)
        let six = Frame.ethernet(Frame.ipv6UDP(ourIPv6, peerIPv6, ports: (50002, 50003)), from: ourMAC, to: peerMAC)
        let bare = Frame.ipv4UDP(ourIPv4, otherIPv4, ports: (50004, 50005))

        var first = Frame.packet(request, interface: 0, at: noon)
        first.flags = outbound
        first.processes = [process]
        first.comments = [Fixture.text("Sent by invented process 4242.")]
        var second = Frame.packet(reply, interface: 0, at: noon + 1_500_000)
        second.flags = inbound
        second.processes = [process]
        var third = Frame.packet(six, interface: 0, at: noon + 2_000_000)
        third.flags = outbound
        third.dropCount = 0
        third.packetID = 3
        third.queue = 0
        third.processes = [PcapngPacket.ProcessThread(processID: 4242, threadID: 7)]
        // Microseconds on the raw interface.
        var fourth = Frame.packet(bare, interface: 1, at: noon / 1000 + 3000)
        fourth.flags = outbound
        fourth.processes = [PcapngPacket.ProcessThread(processID: 0, threadID: 0)]
        fourth.custom = [PcapngCustomOption(
            enterpriseNumber: Fixture.documentationEnterprise,
            isCopyable: true,
            value: .text(Fixture.text("A custom option under the documentation enterprise number."))
        )]
        return [first, second, third, fourth]
    }()

    @Test func `write the sample files`() throws {
        let path = try #require(ProcessInfo.processInfo.environment["SIGHT_PCAPNG_SAMPLES"])
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files: [(String, [PcapngBlock])] = [
            ("sight-sample-little-endian.pcapng", Self.blocks(.littleEndian)),
            ("sight-sample-big-endian.pcapng", Self.blocks(.bigEndian)),
            ("sight-sample-two-sections.pcapng", Self.blocks(.littleEndian) + Self.blocks(.bigEndian)),
        ]
        for (name, blocks) in files {
            let bytes = try PcapngWriter.bytes(of: blocks)
            #expect(readAll(bytes).blocks == Fixture.asRead(blocks))
            try Data(bytes).write(to: folder.appending(path: name))
            print("Wrote \(name), \(bytes.count) bytes")
        }
    }

    @Test func `the frames' checksums are right`() {
        let datagram = Frame.ipv4UDP(Self.ourIPv4, Self.peerIPv4, ports: (50000, 50001))
        // A header with its checksum in place sums to all ones.
        #expect(Frame.checksum(Array(datagram.prefix(20))) == 0)
        let pseudo = Self.ourIPv4 + Self.peerIPv4 + [0, 17] + Array(datagram[24 ..< 26])
        #expect(Frame.checksum(pseudo + Array(datagram.dropFirst(20))) == 0)
    }
}

/// Builds the frames of the sample: Ethernet (IEEE 802.3), IPv4 (RFC 791), IPv6 (RFC 8200) and UDP (RFC 768), with
/// the Internet checksum of RFC 1071.
enum Frame {
    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var index = 0
        while index < bytes.count {
            let high = UInt32(bytes[index]) << 8
            let low = index + 1 < bytes.count ? UInt32(bytes[index + 1]) : 0
            sum += high | low
            index += 2
        }
        while sum > 0xFFFF {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        return ~UInt16(sum)
    }

    static func bigEndian(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    /// A UDP header and the sample payload, its checksum over `pseudo`, the pseudo-header of the IP version.
    static func udp(ports: (UInt16, UInt16), pseudo: [UInt8]) -> [UInt8] {
        let length = UInt16(8 + PcapngSampleFileTests.payload.count)
        let header = bigEndian(ports.0) + bigEndian(ports.1) + bigEndian(length)
        var sum = checksum(pseudo + header + [0, 0] + PcapngSampleFileTests.payload)
        // A computed checksum of zero is sent as all ones.
        if sum == 0 {
            sum = 0xFFFF
        }
        return header + bigEndian(sum) + PcapngSampleFileTests.payload
    }

    static func ipv4UDP(_ source: [UInt8], _ destination: [UInt8], ports: (UInt16, UInt16)) -> [UInt8] {
        let udpLength = UInt16(8 + PcapngSampleFileTests.payload.count)
        let datagram = udp(ports: ports, pseudo: source + destination + [0, 17] + bigEndian(udpLength))
        var header: [UInt8] = [0x45, 0] + bigEndian(UInt16(20 + datagram.count)) + [0x12, 0x34, 0x40, 0, 64, 17, 0, 0]
        header += source + destination
        let sum = checksum(header)
        header[10] = UInt8(sum >> 8)
        header[11] = UInt8(sum & 0xFF)
        return header + datagram
    }

    static func ipv6UDP(_ source: [UInt8], _ destination: [UInt8], ports: (UInt16, UInt16)) -> [UInt8] {
        let udpLength = UInt16(8 + PcapngSampleFileTests.payload.count)
        let pseudo = source + destination + [0, 0] + bigEndian(udpLength) + [0, 0, 0, 17]
        let datagram = udp(ports: ports, pseudo: pseudo)
        return [0x60, 0, 0, 0] + bigEndian(UInt16(datagram.count)) + [17, 64] + source + destination + datagram
    }

    /// An Ethernet frame of an IPv4 or IPv6 packet, by the packet's version.
    static func ethernet(_ packet: [UInt8], from source: [UInt8], to destination: [UInt8]) -> [UInt8] {
        let type: UInt16 = packet.first.map { $0 >> 4 == 6 } == true ? 0x86DD : 0x0800
        return destination + source + bigEndian(type) + packet
    }

    /// A packet of these whole bytes.
    static func packet(_ data: [UInt8], interface: UInt32, at timestamp: UInt64) -> PcapngPacket {
        PcapngPacket(
            interfaceID: interface,
            timestamp: timestamp,
            originalLength: UInt32(data.count),
            data: PcapngBytes(data)
        )
    }
}

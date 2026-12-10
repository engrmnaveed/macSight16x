// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// The writer's layout, byte for byte, and each block it refuses.
struct PcapngWriterTests {
    /// The smallest file with a packet, as the specification lays it out, in each byte order.
    static let layouts: [(PcapngByteOrder, String)] = [
        (
            .littleEndian,
            "0A0D0D0A 1C000000 4D3C2B1A 0100 0000 FFFFFFFFFFFFFFFF 1C000000"
                + " 01000000 14000000 0100 0000 00000000 14000000"
                + " 06000000 28000000 00000000 01000000 02000000 05000000 07000000 6865 6C6C 6F00 0000 28000000"
        ),
        (
            .bigEndian,
            "0A0D0D0A 0000001C 1A2B3C4D 0001 0000 FFFFFFFFFFFFFFFF 0000001C"
                + " 00000001 00000014 0001 0000 00000000 00000014"
                + " 00000006 00000028 00000000 00000001 00000002 00000005 00000007 6865 6C6C 6F00 0000 00000028"
        ),
    ]

    @Test(arguments: layouts)
    func `the smallest file is laid out as the specification says`(_ order: PcapngByteOrder, hex: String) throws {
        let blocks: [PcapngBlock] = [
            .section(PcapngSection(byteOrder: order)),
            .interface(PcapngInterface(linkType: .ethernet)),
            .packet(PcapngPacket(
                interfaceID: 0,
                timestamp: 0x0000_0001_0000_0002,
                originalLength: 7,
                data: PcapngBytes(Array("hello".utf8))
            )),
        ]

        #expect(try PcapngWriter.bytes(of: blocks) == Self.bytes(hex))
    }

    @Test func `options are padded with zeros and end with the marker`() throws {
        let section = PcapngSection(
            byteOrder: .bigEndian,
            hardware: Fixture.text("abcde"),
            comments: [Fixture.text("")]
        )
        let bytes = try PcapngWriter.bytes(of: [.section(section)])
        let options = Self.bytes("0002 0005 6162636465 000000 0001 0000 0000 0000")

        #expect(Array(bytes[24 ..< bytes.count - 4]) == options)
    }

    @Test func `an interface's numbers, addresses and text are laid out in order`() throws {
        let interface = PcapngInterface(
            linkType: PcapngLinkType(rawValue: 0x1234),
            snapLength: 0x0102_0304,
            ipv4Addresses: [PcapngInterface.IPv4Address(
                address: .ipv4(192, 0, 2, 1),
                netmask: .ipv4(255, 255, 255, 0)
            )],
            ipv6Addresses: [PcapngInterface.IPv6Address(
                address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 1),
                prefixLength: 64
            )],
            timestampResolution: .nanoseconds,
            timestampOffset: -1
        )
        let bytes = try PcapngWriter.bytes(of: [
            .section(PcapngSection(byteOrder: .littleEndian)),
            .interface(interface),
        ])
        let block = Array(bytes.dropFirst(28))
        let expected = Self.bytes(
            "3412 0000 04030201"
                + " 0400 0800 C0000201 FFFFFF00"
                + " 0500 1100 20010DB8000000000000000000000001 40 000000"
                + " 0900 0100 09 000000"
                + " 0E00 0800 FFFFFFFFFFFFFFFF"
                + " 0000 0000"
        )

        #expect(Array(block[8 ..< block.count - 4]) == expected)
    }

    @Test(arguments: Refusal.all)
    func `a block the reader would refuse or read differently is refused, and nothing is written`(
        _ refusal: Refusal
    ) throws {
        var writer = PcapngWriter()
        var output: [UInt8] = []
        for block in refusal.before {
            try writer.write(block, into: &output)
        }
        let before = output

        #expect(throws: refusal.error) { try writer.write(refusal.block, into: &output) }
        #expect(output == before)
        // The writer is as it was: a section, then a valid packet on the first interface, are still written.
        try writer.write(.section(PcapngSection(byteOrder: .bigEndian)), into: &output)
        try writer.write(.interface(PcapngInterface(linkType: .raw)), into: &output)
        try writer.write(
            .packet(PcapngPacket(interfaceID: 0, timestamp: 0, originalLength: 1, data: [1])),
            into: &output
        )
        #expect(readAll(output).error == nil)
    }

    @Test func `the largest packet and other block that fit are written and read back`() throws {
        let data = [UInt8](repeating: 7, count: PcapngLimits.blockBytes - 32)
        let body = [UInt8](repeating: 8, count: PcapngLimits.blockBytes - 12)
        let blocks: [PcapngBlock] = [
            .section(PcapngSection(byteOrder: .littleEndian)),
            .interface(PcapngInterface(linkType: .raw)),
            .packet(PcapngPacket(
                interfaceID: 0,
                timestamp: 0,
                originalLength: UInt32(data.count),
                data: PcapngBytes(data)
            )),
            .other(PcapngOtherBlock(blockType: 0x8000_0001, body: PcapngBytes(body))),
        ]
        let bytes = try PcapngWriter.bytes(of: blocks)

        #expect(bytes.count == 28 + 20 + 2 * PcapngLimits.blockBytes)
        #expect(readAll(bytes, keeping: [0x8000_0001]).blocks == Fixture.asRead(blocks, keeping: [0x8000_0001]))
    }

    @Test func `the interface table is capped as the reader's is`() throws {
        var writer = PcapngWriter()
        var output: [UInt8] = []
        try writer.write(.section(PcapngSection(byteOrder: .littleEndian)), into: &output)
        for _ in 0 ..< PcapngLimits.interfacesPerSection {
            try writer.write(.interface(PcapngInterface(linkType: .raw)), into: &output)
        }

        #expect(throws: PcapngWriteError.tooManyInterfaces) {
            try writer.write(.interface(PcapngInterface(linkType: .raw)), into: &output)
        }
        #expect(readAll(output).error == nil)
    }

    @Test func `a packet too large to write is refused before any of its bytes is copied`() throws {
        var writer = PcapngWriter()
        var output: [UInt8] = []
        try writer.write(.section(PcapngSection(byteOrder: .littleEndian)), into: &output)
        try writer.write(.interface(PcapngInterface(linkType: .raw)), into: &output)
        let written = output
        let capacity = output.capacity
        // A small output and a large packet: had a byte been copied, the output would have grown.
        let data = PcapngBytes([UInt8](repeating: 1, count: 4 * PcapngLimits.blockBytes))
        let packet = PcapngPacket(interfaceID: 0, timestamp: 0, originalLength: UInt32(data.count), data: data)

        #expect(throws: PcapngWriteError.blockTooLarge) { try writer.write(.packet(packet), into: &output) }
        #expect(output.capacity == capacity)
        #expect(output == written)
        let body = PcapngBytes([UInt8](repeating: 1, count: 4 * PcapngLimits.blockBytes))
        #expect(throws: PcapngWriteError.blockTooLarge) {
            try writer.write(.other(PcapngOtherBlock(blockType: 0xBAD, body: body)), into: &output)
        }
        #expect(output.capacity == capacity)
    }

    @Test func `text for a new file is refused when it would not read back the same`() throws {
        #expect(throws: PcapngWriteError.zeroInText) { try PcapngText(ObservedString("en\u{0}0")) }
        #expect(throws: PcapngWriteError.zeroInText) { try PcapngText(ObservedString("\u{0}")) }
        let limit = String(repeating: "a", count: PcapngText.shownLimit)
        #expect(throws: PcapngWriteError.textTooLong) { try PcapngText(ObservedString(limit + "a")) }
        // Four bytes in one character: 1,025 of them are over the limit, though fewer than 4,096 characters.
        #expect(throws: PcapngWriteError.textTooLong) {
            try PcapngText(ObservedString(String(repeating: "\u{1F600}", count: 1025)))
        }
        let text = try PcapngText(ObservedString(limit))
        #expect(text.text.untrusted == limit)
        #expect(!text.isCut)
        #expect(!text.hasBytesNotShown)
    }

    /// Bytes from hexadecimal digits, ignoring spaces.
    static func bytes(_ hex: String) -> [UInt8] {
        let digits = Array(hex.filter { $0 != " " })
        return stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0 ... $0 + 1]), radix: 16) }
    }
}

extension PcapngBlock {
    /// The same packet on another interface.
    func withInterface(_ id: UInt32) -> PcapngBlock {
        guard case var .packet(packet) = self else { return self }
        packet.interfaceID = id
        return .packet(packet)
    }
}

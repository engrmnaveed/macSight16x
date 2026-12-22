// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// The obsolete packet block: its packets are read as any other, its rules are enforced, and they are written back as
/// enhanced packets that hold the same.
struct PcapngObsoletePacketTests {
    @Test(arguments: PcapngByteOrder.allCases)
    func `an obsolete packet is read as any packet and written back as an enhanced one`(
        _ order: PcapngByteOrder
    ) throws {
        let start = Raw.sectionHeader(order) + Raw.interface(order) + Raw.interface(order)
        let options = Raw.option(2, Raw.u32(0x0000_0005, order), order) + Raw.option(3, [2, 1, 2, 3, 4], order)
            + Raw.option(3, [0, 9], order) + Raw.option(1, Array("a comment".utf8), order)
            + Raw.option(0x8001, [6], order)
        let file = start + Raw.obsoletePacket(
            order,
            interface: 1,
            drops: 258,
            timestamp: 0x0000_0001_0000_0002,
            data: [1, 2, 3],
            originalLength: 40,
            options: options + Raw.endOfOptions(order)
        )
        let packet = PcapngPacket(
            interfaceID: 1,
            timestamp: 0x0000_0001_0000_0002,
            originalLength: 40,
            data: [1, 2, 3],
            flags: PcapngPacketFlags(rawValue: 5),
            hashes: [.init(algorithm: 2, value: [1, 2, 3, 4]), .init(algorithm: 0, value: [9])],
            dropCount: 258,
            comments: [Fixture.text("a comment")],
            others: [PcapngOption(code: 0x8001, value: [6])]
        )

        #expect(try readPackets(file) == [packet])
        let rewritten = try PcapngWriter.bytes(of: readAll(file).blocks)
        #expect(order.load(rewritten, at: start.count, width: 4) == UInt64(BlockType.enhancedPacket))
        #expect(try readPackets(rewritten) == [packet])
    }

    /// The number a block gives for the packets dropped before it, and what the packet says.
    static let drops: [(written: UInt16, count: UInt64?)] = [(0, 0), (1, 1), (0xFFFE, 0xFFFE), (0xFFFF, nil)]

    @Test(arguments: drops)
    func `an obsolete packet's drops are a count, or not known`(_ written: UInt16, count: UInt64?) throws {
        let file = Raw.headerAndInterface + Raw.obsoletePacket(drops: written, data: [1])
        #expect(try readPackets(file).first?.dropCount == count)
    }

    @Test func `an option the obsolete block does not have is kept unread, and left out of a rewrite`() throws {
        // Codes 4 to 8 mean something in an enhanced packet only. Read as that, eight bytes of code 4 would be drops.
        let options = (UInt16(4) ... 9).flatMap { Raw.option($0, [1, 2, 3, 4, 5, 6, 7, UInt8($0)]) }
        let file = Raw.headerAndInterface + Raw.obsoletePacket(drops: 7, data: [1], options: options)
        let packet = try #require(readPackets(file).first)

        #expect(packet.dropCount == 7)
        #expect(packet.packetID == nil && packet.queue == nil && packet.verdicts.isEmpty && packet.processes.isEmpty)
        #expect(packet.others.map(\.code) == Array(4 ... 9))
        #expect(packet.others.map(\.isLeftOutOfRewrites) == [true, true, true, true, true, false])
        let again = try #require(readPackets(PcapngWriter.bytes(of: readAll(file).blocks)).first)
        #expect(again.others == [PcapngOption(code: 9, value: [1, 2, 3, 4, 5, 6, 7, 9])])
        #expect(again.dropCount == 7)
    }

    static let faults: [Fault] = [
        Fault("before any interface", Raw.header + Raw.obsoletePacket(data: [1]), .unknownInterface),
        Fault("on interface 1 of 1", Raw.headerAndInterface + Raw.obsoletePacket(interface: 1), .unknownInterface),
        Fault("of 28 bytes", Raw.headerAndInterface + Raw.obsoletePacket(length: 28), .blockTooShort),
        Fault(
            "with a captured length one past",
            Raw.headerAndInterface + Raw.obsoletePacket(data: [1, 2, 3, 4], capturedLength: 5),
            .packetPastBlock
        ),
        Fault(
            "with a captured length of all ones",
            Raw.headerAndInterface + Raw.obsoletePacket(capturedLength: .max),
            .packetPastBlock
        ),
        Fault(
            "with two flags",
            Raw.headerAndInterface
                + Raw.obsoletePacket(options: Raw.option(2, Raw.u32(1)) + Raw.option(2, Raw.u32(1))),
            .repeatedOption
        ),
        Fault(
            "with flags of 2 bytes",
            Raw.headerAndInterface + Raw.obsoletePacket(options: Raw.option(2, [1, 2])),
            .badOptionLength
        ),
        Fault(
            "with a CRC32 hash of 3 bytes",
            Raw.headerAndInterface + Raw.obsoletePacket(options: Raw.option(3, [2, 1, 2, 3])),
            .badOptionLength
        ),
    ]

    @Test(arguments: faults)
    func `an obsolete packet that breaks a rule is refused`(_ fault: Fault) {
        #expect(readAll(fault.bytes).error == fault.error)
    }

    @Test func `an obsolete packet that would not fit as an enhanced one is refused`() throws {
        // Its drops become an option of 12 bytes, and its option list may gain a marker of 4.
        let comment = Raw.option(1, [1, 2, 3, 4])
        func file(_ count: Int) -> [UInt8] {
            Raw.headerAndInterface
                + Raw.obsoletePacket(drops: 1, data: [UInt8](repeating: 1, count: count), options: comment)
        }
        let most = PcapngLimits.blockBytes - 32 - 16 - comment.count
        let blocks = readAll(file(most)).blocks
        #expect(blocks.count == 3)
        let rewritten = try PcapngWriter.bytes(of: blocks)
        #expect(rewritten.count == Raw.headerAndInterface.count + PcapngLimits.blockBytes)
        #expect(readAll(rewritten).blocks == blocks)
        #expect(readAll(file(most + 1)).error == .blockTooLarge)

        func options(_ count: Int) -> [UInt8] {
            Raw.headerAndInterface
                + Raw.obsoletePacket(drops: 1, options: (0 ..< count).flatMap { _ in Raw.option(1, []) })
        }
        let full = readAll(options(PcapngLimits.optionsPerBlock - 1)).blocks
        #expect(full.count == 3)
        #expect(try readAll(PcapngWriter.bytes(of: full)).blocks == full)
        #expect(readAll(options(PcapngLimits.optionsPerBlock)).error == .tooManyOptions)
    }

    @Test func `neither a simple nor an obsolete packet is kept as another block, or written as one`() throws {
        let types = [BlockType.simplePacket, BlockType.obsoletePacket]
        let file = Raw.headerAndInterface + Raw.simplePacket(data: [1]) + Raw.obsoletePacket(data: [2])
        let read = readAll(file, keeping: Set(types))
        #expect(read.blocks == readAll(file).blocks)
        #expect(read.report.skipped.total == 0)
        for type in types {
            var writer = PcapngWriter()
            var output: [UInt8] = []
            try writer.write(.section(PcapngSection(byteOrder: .littleEndian)), into: &output)
            #expect(throws: PcapngWriteError.reservedBlockType) {
                try writer.write(.other(PcapngOtherBlock(blockType: type, body: [0, 0, 0, 0])), into: &output)
            }
        }
    }

    @Test func `the packets of both blocks decode to their layers`() throws {
        let frame = Packet.ethernet(0x0800, Packet.ipv4(17, Packet.udp([1, 2, 3])))
        let packets = try readPackets(
            Raw.headerAndInterface + Raw.simplePacket(data: frame) + Raw.obsoletePacket(data: frame)
        )
        #expect(packets.count == 2)
        for packet in packets {
            let tree = LayerTree(decoding: packet, linkType: .ethernet)
            #expect(tree.path.map(\.kind) == [.ethernet, .ipv4, .udp, .data])
        }
    }
}

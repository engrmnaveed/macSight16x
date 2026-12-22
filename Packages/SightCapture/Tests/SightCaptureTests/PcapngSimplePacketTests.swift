// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// The packets of a file, which must be read to its end.
func readPackets(_ bytes: [UInt8]) throws -> [PcapngPacket] {
    let read = readAll(bytes)
    if let error = read.error {
        throw error
    }
    return read.blocks.compactMap { block in
        guard case let .packet(packet) = block else { return nil }
        return packet
    }
}

/// Simple packet blocks, which hold no time: their packets are read as any other, their rules are enforced, and a
/// packet with no time is written as one or refused.
struct PcapngSimplePacketTests {
    @Test(arguments: PcapngByteOrder.allCases)
    func `a simple packet is on the first interface and has no time`(_ order: PcapngByteOrder) throws {
        let file = Raw.sectionHeader(order) + Raw.interface(order) + Raw.interface(order, linkType: 101)
            + Raw.simplePacket(order, data: [1, 2, 3])
        #expect(try readPackets(file) == [
            PcapngPacket(interfaceID: 0, timestamp: nil, originalLength: 3, data: [1, 2, 3]),
        ])

        var reader = PcapngReader(bytes: file)
        for _ in 0 ..< 3 {
            _ = try reader.next()
        }
        guard case let .packet(packet) = try reader.next() else {
            Issue.record("not a packet")
            return
        }
        let context = try #require(reader.context(of: packet))
        #expect(context.linkType == .ethernet)
        #expect(context.time(of: packet) == .unknown(.notReported))
        // It is written back as it was: a simple packet, with no time made up for it.
        #expect(try PcapngWriter.bytes(of: readAll(file).blocks) == file)
    }

    /// A packet's length on the wire, its interface's snapshot length, and how many bytes the block must hold.
    struct KeptLength: Sendable {
        let original: UInt32
        let snapLength: UInt32
        let kept: Int

        init(_ original: UInt32, snapLength: UInt32, kept: Int) {
            self.original = original
            self.snapLength = snapLength
            self.kept = kept
        }
    }

    static let keptLengths = [
        KeptLength(0, snapLength: 0, kept: 0),
        KeptLength(0, snapLength: 5, kept: 0),
        KeptLength(9, snapLength: 0, kept: 9),
        KeptLength(9, snapLength: 1, kept: 1),
        KeptLength(9, snapLength: 8, kept: 8),
        KeptLength(9, snapLength: 9, kept: 9),
        KeptLength(9, snapLength: 10, kept: 9),
        KeptLength(.max, snapLength: 6, kept: 6),
        KeptLength(6, snapLength: .max, kept: 6),
    ]

    @Test(arguments: keptLengths)
    func `a simple packet's data is as long as its interface keeps`(_ length: KeptLength) throws {
        let start = Raw.header + Raw.interface(snapLength: length.snapLength)
        func file(_ count: Int) -> [UInt8] {
            start + Raw.simplePacket(data: [UInt8](repeating: 7, count: count), originalLength: length.original)
        }

        let whole = file(length.kept)
        let packet = try #require(readPackets(whole).first)
        #expect(packet.data.count == length.kept)
        #expect(packet.originalLength == length.original)
        #expect(try PcapngWriter.bytes(of: readAll(whole).blocks) == whole)
        // A word less is a packet past its block. A word more is bytes one reader would show and another would not.
        #expect(readAll(file(length.kept + 4)).error == .bytesAfterPacket)
        if length.kept > 0 {
            #expect(readAll(file(max(length.kept - 4, 0))).error == .packetPastBlock)
        }
    }

    static let faults: [Fault] = [
        Fault("before any interface", Raw.header + Raw.simplePacket(data: [1]), .unknownInterface),
        Fault(
            "after another section's interface",
            Raw.headerAndInterface + Raw.header + Raw.simplePacket(data: [1]),
            .unknownInterface
        ),
        Fault("of 12 bytes", Raw.headerAndInterface + Raw.block(BlockType.simplePacket, []), .blockTooShort),
        Fault(
            "with a length of all ones and no snapshot length",
            Raw.headerAndInterface + Raw.simplePacket(data: [1], originalLength: .max),
            .packetPastBlock
        ),
        Fault(
            "with options",
            Raw.headerAndInterface + Raw.block(BlockType.simplePacket, Raw.u32(0) + Raw.endOfOptions()),
            .bytesAfterPacket
        ),
        Fault(
            "over the limit",
            Raw.headerAndInterface
                + Raw.simplePacket(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 12)),
            .blockTooLarge
        ),
    ]

    @Test(arguments: faults)
    func `a simple packet that breaks a rule is refused`(_ fault: Fault) {
        #expect(readAll(fault.bytes).error == fault.error)
    }

    /// Packet blocks of each kind whose framing is right and whose body is too short or too long for its lengths.
    static let misfits: [Fault] = [
        Fault("simple, too short", Raw.simplePacket(data: [1, 2, 3, 4], originalLength: 5), .packetPastBlock),
        Fault("simple, too long", Raw.simplePacket(data: [1, 2, 3, 4, 5], originalLength: 4), .bytesAfterPacket),
        Fault("enhanced, too short", Raw.packet(data: [1, 2, 3, 4], capturedLength: 5), .packetPastBlock),
        Fault(
            "enhanced, too long",
            Raw.packet(data: [1, 2, 3, 4], options: [0xFF, 0xFF, 0xFF, 0xFF]),
            .optionOverrunsBlock
        ),
        Fault("obsolete, too short", Raw.obsoletePacket(data: [1, 2, 3, 4], capturedLength: 5), .packetPastBlock),
        Fault(
            "obsolete, too long",
            Raw.obsoletePacket(data: [1, 2, 3, 4], options: [0xFF, 0xFF, 0xFF, 0xFF]),
            .optionOverrunsBlock
        ),
    ]

    @Test(arguments: misfits)
    func `a packet block of any kind whose body does not fit its lengths ends the reading`(_ fault: Fault) {
        let good = Raw.packet(data: [9])
        let read = readAll(Raw.headerAndInterface + good + fault.bytes + good)
        #expect(read.error == fault.error)
        #expect(read.blocks == readAll(Raw.headerAndInterface + good).blocks)
        #expect(read.report.stop?.offset == Raw.headerAndInterface.count + good.count)
    }

    @Test func `padding after a simple packet is not part of it`() throws {
        let file = Raw.headerAndInterface + Raw.block(BlockType.simplePacket, Raw.u32(1) + [5, 9, 9, 9])
        #expect(try readPackets(file).first?.data == [5])
    }

    @Test func `a packet with no time that a simple packet block cannot hold is refused`() throws {
        let plain = PcapngPacket(interfaceID: 0, timestamp: nil, originalLength: 9, data: [1, 2, 3, 4])
        var changed: [PcapngPacket] = []
        func change(_ edit: (inout PcapngPacket) -> Void) {
            var packet = plain
            edit(&packet)
            changed.append(packet)
        }
        change { $0.interfaceID = 1 }
        change { $0.data = [1, 2, 3] }
        change { $0.data = [1, 2, 3, 4, 5] }
        change { $0.originalLength = 3 }
        change { $0.flags = PcapngPacketFlags(direction: .inbound) }
        change { $0.hashes = [.init(algorithm: 0, value: [1])] }
        change { $0.dropCount = 0 }
        change { $0.packetID = 0 }
        change { $0.queue = 0 }
        change { $0.verdicts = [.init(type: 0, value: [1])] }
        change { $0.processes = [.init(processID: 1, threadID: 0)] }
        change { $0.comments = [Fixture.text("a comment")] }
        change { $0.custom = [.init(enterpriseNumber: 32473, isCopyable: true, value: .binary([1]))] }
        change { $0.others = [.init(code: 0x8001, value: [])] }

        var writer = PcapngWriter()
        var output: [UInt8] = []
        try writer.write(.section(PcapngSection(byteOrder: .littleEndian)), into: &output)
        #expect(throws: PcapngWriteError.unknownInterface) { try writer.write(.packet(plain), into: &output) }
        for _ in 0 ..< 2 {
            try writer.write(.interface(PcapngInterface(linkType: .raw, snapLength: 4)), into: &output)
        }
        let before = output
        for packet in changed {
            #expect(throws: PcapngWriteError.notSimplePacket) { try writer.write(.packet(packet), into: &output) }
        }
        #expect(output == before)
        try writer.write(.packet(plain), into: &output)
        #expect(output == before + Raw.simplePacket(data: [1, 2, 3, 4], originalLength: 9))
    }

    @Test func `the first interface is the section's own`() throws {
        func interface(_ snapLength: UInt32) -> PcapngBlock {
            .interface(PcapngInterface(linkType: .raw, snapLength: snapLength))
        }
        let packet = PcapngBlock.packet(PcapngPacket(
            interfaceID: 0,
            timestamp: nil,
            originalLength: 9,
            data: [1, 2, 3, 4]
        ))
        let section = PcapngBlock.section(PcapngSection(byteOrder: .bigEndian))
        // The second section's first interface keeps four bytes; its second and the first section's keep more.
        let blocks = [section, interface(8), section, interface(4), interface(8), packet]
        #expect(try readAll(PcapngWriter.bytes(of: blocks)).blocks == blocks)
    }
}

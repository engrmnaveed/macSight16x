// SPDX-License-Identifier: Apache-2.0

import Foundation
import S3Shared
@testable import S3Tally
import SightCapture
import Testing

/// The options of the lab's packets are told by code, length and count, and a number in one is tried as the position of
/// a block. Every block and option of a tool's own is invented here.
struct PacketOptionTests {
    private static let all = World.ofLab + World.ofOthers

    private func record(_ blocks: [PcapngBlock], _ order: PcapngByteOrder = .littleEndian) -> LabOptionsRecord {
        World.report(Capture.bytes(blocks, order)).report.labOptions
    }

    /// The row of the option that refers to a block.
    private func reference(_ record: LabOptionsRecord) throws -> LabOptionRecord {
        try #require(record.options.first { $0.code == UInt64(Capture.localReference) })
    }

    /// The one way of counting blocks by which each option leads to a block with its packet's own process, if there is
    /// one.
    private func fitting(_ row: LabOptionRecord) -> [LabPositionRecord] {
        row.positions.filter { $0.ofOwner == row.count }
    }

    private func isSame(_ found: LabPositionRecord?, _ numbering: World.Numbering) -> Bool {
        found?.counting == numbering.counting && found?.firstIs == UInt64(numbering.firstIs)
    }

    /// One packet sent on the lab's page connection, with these options.
    private func packet(_ options: [PcapngOption], local: UInt16 = World.labEnd.port) -> PcapngBlock {
        let end = Frames.End(address: Frames.here, port: local)
        return Capture.packet(
            Frames.ethernet(Frames.tcp(end, World.page, sequence: 1)), sent: true, options: options
        )
    }

    private func option(_ code: UInt16, _ bytes: Int) -> PcapngOption {
        PcapngOption(code: code, value: PcapngBytes([UInt8](repeating: 0xEE, count: bytes)))
    }

    @Test func `the options of the lab's packets are told by code, length and count, and no one else's`() {
        let (report, _) = World.report(World.capture(Self.all, .localBlocks))
        let found = report.labOptions
        // Nine of the thirteen packets are the lab's. The draft's flags are there too, and are not tried as a position.
        #expect(found.options.map(\.code) == [2, UInt64(Capture.localOption), UInt64(Capture.localReference)])
        #expect(found.options.map(\.bytes) == [4, 17, 4] && found.options.map(\.count) == [9, 9, 9])
        #expect(found.options.map(\.positions.count) == [0, 0, 4])
        #expect(found.notHeld == 0 && found.pastLimit == 0)

        let others = World.report(World.capture(World.ofOthers, .localBlocks)).report.labOptions
        #expect(others.options.isEmpty && others.notHeld == 0)
    }

    @Test(arguments: World.Numbering.allCases)
    func `the way a tool numbers its blocks is the one that fits every packet`(numbering: World.Numbering) throws {
        for order in [PcapngByteOrder.littleEndian, .bigEndian] {
            let row = try reference(record(World.blocks(Self.all, .localBlocks, numbering, order), order))
            #expect(row.count == 9 && row.numbersNotTried == 0)
            #expect(fitting(row).count == 1 && isSame(fitting(row).first, numbering))
            #expect(row.positions.allSatisfy { $0.ofOwner <= $0.ofLab && $0.ofLab <= row.count })
            // The positions are not taken for process numbers.
            #expect(row.ofLab == 0 && row.ofOwner == 0)
        }
    }

    @Test(arguments: [PcapngByteOrder.littleEndian, .bigEndian])
    func `a tool that writes the process number in the option itself is seen, with no block`(
        order: PcapngByteOrder
    ) throws {
        let packets = Self.all.map { one in
            Capture.packet(
                one.isLoopback ? Frames.null(one.packet) : Frames.ethernet(one.packet), on: one.isLoopback ? 1 : 0,
                sent: one.sent, options: [Capture.reference(one.program?.process ?? 0, order)]
            )
        }
        let row = try reference(record([Capture.interface(.ethernet), Capture.interface(.null)] + packets, order))
        #expect(row.count == 9 && row.ofLab == 9 && row.ofOwner == 9 && row.numbersNotTried == 0)
        #expect(row.positions.allSatisfy { $0.ofLab == 0 && $0.ofOwner == 0 })
    }

    @Test func `a process number of another process of the lab's, or of none, is counted as that`() throws {
        let packets = [World.lab, World.child, World.stranger].map { packet([Capture.reference($0.process)]) }
        let row = try reference(record([Capture.interface(.ethernet)] + packets))
        #expect(row.count == 3 && row.ofLab == 2 && row.ofOwner == 1)
        // An option the draft defines is not one to try, whatever is in it.
        let data = Frames.ethernet(Frames.tcp(World.labEnd, World.page, sequence: 1))
        let queue = record([Capture.interface(.ethernet), .packet(PcapngPacket(
            interfaceID: 0, timestamp: 0, originalLength: UInt32(data.count), data: PcapngBytes(data),
            flags: PcapngPacketFlags(direction: .outbound), queue: World.lab.process
        ))])
        #expect(queue.options.map(\.code) == [2, 6] && queue.options.allSatisfy { $0.ofLab == 0 && $0.ofOwner == 0 })
    }

    @Test func `a number that leads to a block there was no room for leads to none, and the report shows why`() throws {
        // Blocks of another program fill the room; the lab's comes after them, and its packet refers to it.
        let filler = Capture.localBlock(World.stranger.process, bodyBytes: LocalBlocks.headBytes)
        let most = LocalBlocks.heldLimit / (LocalBlocks.headBytes + LocalBlocks.overheadBytes)
        for (count, isHeld) in [(most - 1, true), (most, false)] {
            let blocks = [Capture.interface(.ethernet)] + [PcapngBlock](repeating: filler, count: count)
                + [Capture.localBlock(World.lab.process, bodyBytes: LocalBlocks.headBytes)]
            let (report, _) = World.report(Capture.bytes(blocks + [packet([Capture.reference(UInt32(count))])]))
            #expect(report.localBlocks.blocksNotHeld == (isHeld ? 0 : 1) && report.labOptions.notHeld == 0)
            #expect(try fitting(reference(report.labOptions)).count == (isHeld ? 1 : 0))
        }
    }

    @Test func `a position is one in the packet's own section`() throws {
        let numbering = World.Numbering(counting: .amongItsType, firstIs: 1)
        let header = PcapngBlock.section(PcapngSection(byteOrder: .littleEndian))
        let first = [header] + World.blocks(World.ofOthers, .localBlocks, numbering)
        let second = [header] + World.blocks(World.ofLab, .localBlocks, numbering)
        for sections in [first + second, second + first] {
            let row = try reference(World.report(PcapngWriter.bytes(of: sections)).report.labOptions)
            #expect(row.count == 9 && fitting(row).count == 1 && isSame(fitting(row).first, numbering))
        }
    }

    @Test func `a number that leads to another process's block, or to none, is counted as that`() throws {
        let blocks = [Capture.interface(.ethernet), Capture.localBlock(World.child.process)]
            + [Capture.localBlock(World.stranger.process)]
        // From 0 among blocks of the type: the child's block, the stranger's, and none. From 1, the first is none.
        let row = try reference(record(blocks + [0, 1, .max].map { packet([Capture.reference($0)]) }))
        let ofType = row.positions.filter { $0.counting == .amongItsType }
        #expect(ofType.map(\.firstIs) == [0, 1] && ofType.map(\.ofLab) == [1, 1])
        #expect(row.count == 3 && row.positions.allSatisfy { $0.ofOwner == 0 })
    }

    @Test func `every option the draft defines is told by its code and length`() throws {
        let text = try PcapngText(.init("abc"))
        let packet = PcapngPacket(
            interfaceID: 0, timestamp: 0, originalLength: 0, data: PcapngBytes([]),
            flags: PcapngPacketFlags(direction: .inbound),
            hashes: [PcapngPacket.Hash(algorithm: 2, value: PcapngBytes([1, 2, 3, 4]))], dropCount: 1, packetID: 2,
            queue: 3, verdicts: [PcapngPacket.Verdict(type: 0, value: PcapngBytes([1, 2]))],
            processes: [PcapngPacket.ProcessThread(processID: 1, threadID: 0)], comments: [text],
            custom: [PcapngCustomOption(enterpriseNumber: 1, isCopyable: true, value: .binary(PcapngBytes([1])))],
            others: [option(Capture.localOption, 6), Capture.reference(7)]
        )
        let options = PacketOptions.options(of: packet, .littleEndian)
        #expect(options.map(\.code) == [1, 2, 3, 4, 5, 6, 7, 8, 2989, Capture.localOption, Capture.localReference])
        #expect(options.map(\.bytes) == [3, 4, 5, 8, 8, 4, 3, 8, 5, 6, 4])
        // Only a number the draft does not define is one to try.
        #expect(options.map(\.number) == [UInt32?](repeating: nil, count: 10) + [7])
    }

    @Test func `options past the limits are counted and not held`() throws {
        // Five different numbers in one flow: the fifth is not tried.
        let start = [Capture.interface(.ethernet), Capture.localBlock(World.lab.process)]
        let numbers = (0 ..< 5).map { packet([Capture.reference(UInt32($0))]) }
        let row = try reference(record(start + numbers + numbers))
        #expect(row.count == 10 && row.numbersNotTried == 2)

        let codes = (0 ..< UInt16(PacketOptions.rowLimit + 3)).map { option(0x8000 + $0, 1) }
        let rows = record(start + [packet(codes)])
        // The packet's flags are a row too.
        #expect(rows.options.count == PacketOptions.rowLimit && rows.pastLimit == 4 && rows.notHeld == 0)

        // Flows of another program that fill the table first.
        let each = 400
        let flows = PacketOptions.limit / each + 1
        let strangers = (0 ..< flows).map { flow in
            packet((0 ..< UInt16(each)).map { option(0x8000 + $0, 0) }, local: 1000 + UInt16(flow))
        }
        let past = record(start + strangers + [packet([Capture.reference(0)])])
        #expect(past.options.isEmpty && past.notHeld == UInt64(flows * (each + 1) + 2 - PacketOptions.limit))
    }

    @Test func `blocks of more types than are followed are counted and not held`() {
        let blocks = (0 ..< UInt32(LocalBlocks.typeLimit + 2)).map { type in
            PcapngBlock.other(PcapngOtherBlock(blockType: 0x8000_0000 + type, body: PcapngBytes([1, 2, 3, 4])))
        }
        let (report, _) = World.report(Capture.bytes(blocks))
        #expect(report.localBlocks.blocks == UInt64(LocalBlocks.typeLimit + 2) && report.localBlocks.blocksNotHeld == 2)
    }

    @Test func `the number in an option is not in the report`() throws {
        for value in [3_141_592_653, World.lab.process] {
            let (report, _) = World.report(Capture.bytes([
                Capture.interface(.ethernet), Capture.localBlock(World.lab.process), packet([Capture.reference(value)]),
            ]))
            #expect(try reference(report.labOptions).count == 1)
            let json = try #require(ReportJSON.encode(report))
            let text = try #require(String(bytes: json, encoding: .utf8))
            #expect(!text.contains(String(value)) && !text.contains(String(value.byteSwapped)))
        }
    }
}

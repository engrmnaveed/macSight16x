// SPDX-License-Identifier: Apache-2.0

import Foundation
import S3Shared
@testable import S3Tally
import SightCapture
import Testing

/// What goes to disk: the lab's packets and nothing of any other program's.
struct SampleWritingTests {
    private func sample(_ seen: [World.Seen], _ labeling: World.Labeling) -> (record: SampleRecord, bytes: [UInt8]?) {
        sample(World.capture(seen, labeling))
    }

    private func sample(_ capture: [UInt8]) -> (record: SampleRecord, bytes: [UInt8]?) {
        var tally = Tally(holdsPackets: true)
        tally.take(capture[...])
        return tally.held!.sample(TruthIndex(World.truth))
    }

    private func blocks(_ bytes: [UInt8]) throws -> [PcapngBlock] {
        var reader = PcapngReader(bytes: bytes)
        var blocks: [PcapngBlock] = []
        while let block = try reader.next() {
            blocks.append(block)
        }
        return blocks
    }

    private func holds(_ text: String, _ bytes: [UInt8]) -> Bool {
        Data(bytes).range(of: Data(text.utf8)) != nil
    }

    private func packets(_ blocks: [PcapngBlock]) -> [[UInt8]] {
        blocks.compactMap { block in
            guard case let .packet(packet) = block else {
                return nil
            }
            return packet.data.untrusted
        }
    }

    @Test(arguments: World.Labeling.allCases)
    func `only the lab's packets are written, whole and in order`(labeling: World.Labeling) throws {
        // Another program's packets come first, between and last.
        let others = World.ofOthers
        let mixed = [others[0]] + World.ofLab.flatMap { [$0, others[1]] } + others
        let (record, bytes) = sample(mixed, labeling)
        #expect(record.outcome == .written && record.packets == 9 && record.notOfLab == 14)
        let written = try packets(blocks(#require(bytes)))
        let expected = try packets(blocks(World.capture(World.ofLab, labeling)))
        #expect(written == expected)
        #expect(try UInt64(#require(bytes?.count)) == record.bytes)
    }

    @Test func `the capture tool's own blocks and options are not written, the lab's no more than others'`() throws {
        let capture = World.capture(World.ofOthers + World.ofLab, .localBlocks)
        #expect(holds("nobody reads this", capture))
        let file = try #require(sample(capture).bytes)
        #expect(!holds("nobody reads this", file))
        for block in try blocks(file) {
            switch block {
            case let .packet(packet): #expect(packet.others.isEmpty)
            case .other: Issue.record("a block of another kind")
            case .section, .interface: break
            }
        }
    }

    @Test func `a packet on the lab's connection that another program is named for is left out`() throws {
        var seen = World.ofLab
        seen[2].program = World.stranger
        seen[4].effective = World.stranger
        let (record, bytes) = sample(seen, .tapOne)
        #expect(record.namedOtherwise == 2 && record.packets == 7)
        #expect(try !holds("stranger", #require(bytes)))
        #expect(sample(seen, .standardOption).record.namedOtherwise == 1)
    }

    /// The reader takes as many of these options as a block may have, and every one of them would go into the file.
    @Test func `of a packet's many process options one is held and written`() throws {
        let lab = PcapngPacket.ProcessThread(processID: World.lab.process, threadID: 0)
        // One option of the packet is its flags.
        let more = PcapngLimits.optionsPerBlock - 2
        let many = [lab] + [PcapngPacket.ProcessThread](repeating: .init(processID: 2002, threadID: 0), count: more)
        let data = Frames.ethernet(World.ofLab[0].packet)
        let packet = PcapngBlock.packet(PcapngPacket(
            interfaceID: 0, timestamp: 1, originalLength: UInt32(data.count), data: PcapngBytes(data),
            flags: PcapngPacketFlags(direction: .outbound), processes: many
        ))
        let capture = Capture.bytes([Capture.interface(.ethernet)] + [PcapngBlock](repeating: packet, count: 500))
        var tally = Tally(holdsPackets: true)
        tally.take(capture[...])
        var held = try #require(tally.held)
        #expect(held.notHeld == 0 && held.bytes == 500 * (data.count + HeldPackets.overheadBytes))
        let (record, bytes) = held.sample(TruthIndex(World.truth))
        let file = try #require(bytes)
        #expect(record.packets == 500 && file.count <= HeldPackets.fileRoom(holding: held.bytes))
        for case let .packet(written) in try blocks(file) {
            #expect(written.processes == [lab])
        }
        // A file that would pass its limit is not made at all.
        held.fileLimit = file.count
        #expect(held.sample(TruthIndex(World.truth)).record.outcome == .written)
        held.fileLimit = file.count - 1
        let refused = held.sample(TruthIndex(World.truth))
        #expect(refused.record.outcome == .refused && refused.bytes == nil && refused.record.packets == 0)
    }

    @Test func `with none of the lab's packets there is no file`() {
        let (record, bytes) = sample(World.ofOthers, .tapOne)
        #expect(record.outcome == .nothingToWrite && bytes == nil)
    }

    @Test func `the interface's name, addresses and hardware, and comments, are not written`() throws {
        let interface = try PcapngInterface(
            linkType: .ethernet, name: PcapngText(.init("en0")), macAddress: [2, 0, 0, 0, 0, 9],
            hardware: PcapngText(.init("hardware text"))
        )
        let packet = try PcapngPacket(
            interfaceID: 0, timestamp: 1, originalLength: 60,
            data: PcapngBytes(Frames.ethernet(World.ofLab[0].packet)), flags: PcapngPacketFlags(direction: .outbound),
            comments: [PcapngText(.init("comment text"))]
        )
        let section = try PcapngSection(byteOrder: .bigEndian, hardware: PcapngText(.init("section text")))
        let capture = try PcapngWriter.bytes(of: [.section(section), .interface(interface), .packet(packet)])
        var tally = Tally(holdsPackets: true)
        tally.take(capture[...])
        #expect(tally.stream.packetsWithComments == 1)
        let bytes = try #require(tally.held?.sample(TruthIndex(World.truth)).bytes)
        #expect(try blocks(bytes) == [
            .section(PcapngSection(byteOrder: .bigEndian)), .interface(PcapngInterface(linkType: .ethernet)),
            .packet(PcapngPacket(
                interfaceID: 0, timestamp: 1, originalLength: 60, data: packet.data, flags: packet.flags
            )),
        ])
    }

    @Test func `packets past the room for them, or of a later section, are counted and not held`() throws {
        let one = World.Seen(
            packet: Frames.tcp(World.labEnd, World.page, sequence: 1, payload: 60000), sent: true, program: World.lab
        )
        var tally = Tally(holdsPackets: true)
        let capture = World.capture([World.Seen](repeating: one, count: 10), .tapOne)
        tally.take(capture[...])
        #expect(tally.held?.notHeld == 0)
        tally.take(capture[...])
        #expect(tally.held?.notHeld == 10, "the second section's")

        var full = Tally(holdsPackets: true)
        full.take(World.capture([World.Seen](repeating: one, count: 150), .tapOne)[...])
        let held = try #require(full.held)
        #expect(held.bytes <= HeldPackets.heldLimit && held.notHeld == 14)
        let (record, bytes) = held.sample(TruthIndex(World.truth))
        #expect(record.packets == 136 && record.notHeld == 14)
        #expect(try #require(bytes?.count) <= HeldPackets.mostFileBytes)
    }
}

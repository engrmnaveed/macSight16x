// SPDX-License-Identifier: Apache-2.0

import S3Shared
@testable import S3Tally
import SightCapture
import Testing

/// The tally's limits, added up.
struct LimitTests {
    /// What the tally keeps by its own limits, everything at its largest at once: the framer's bytes, the reader's,
    /// the interfaces, the flows, the packets' options, and the capture tool's own blocks and where they stand. With
    /// `--sample` also the held packets and the file made of them.
    ///
    /// The bound of 32 MiB for the whole process is for a run without `--sample`, which sees every program's packets:
    /// with every limit full its footprint was measured at 15.9 MiB. With `--sample` what is held is under 32 MiB too,
    /// but the process is not: up to 35.6 MiB was measured, on a stream made for it.
    @Test func `what is held at once is under 16 MiB by its limits, and under 32 MiB with a sample file`() {
        // A dictionary keeps at most three quarters of its places filled, and a power of two of them.
        let places = 16384
        #expect(FlowTable.limit * 4 <= places * 3)
        let flows = places * (MemoryLayout<FlowKey>.stride + MemoryLayout<Flow>.stride)
        let framer = PcapngLimits.blockBytes + 3 * TallyRun.readBytes
        let run = PcapngLimits.blockBytes + 2 * BlockFramer.runBytes + PcapngLimits.readerBufferBytes
        // The list of a run's block types, 4 bytes for at least 12 of the run, and the set of those for local use.
        let types = 8 * (BlockFramer.runBytes / 12 + 1) * MemoryLayout<UInt32>.stride
        // A growing list may have room for twice what is in it; a table of the same is kept with the held packets.
        let interfaces = 4 * PcapngLimits.interfacesPerSection * MemoryLayout<PcapngInterface>.stride
        let counted = flows + framer + run + types + interfaces + LocalBlocks.heldLimit + options()
        #expect(counted < 16 * 1_048_576, "\(counted) bytes")
        let sample = HeldPackets.heldLimit + HeldPackets.fileRoom(holding: HeldPackets.heldLimit)
        #expect(counted + sample < 32 * 1_048_576, "\(counted + sample) bytes")
    }

    /// The packets' options, and what is made at the end to look their numbers up: the owner of each flow, and the
    /// positions of the blocks, two for each, with a list of process numbers in each.
    private func options() -> Int {
        let places = 16384
        #expect(PacketOptions.limit * 4 <= places * 3)
        let blocks = LocalBlocks.heldLimit / LocalBlocks.overheadBytes
        #expect(2 * blocks * 4 <= places * 3)
        let owners = FlowTable.limit * MemoryLayout<(flow: FlowKey, owner: TruthIndex.Owner)?>.stride
        // A growing table's old copy is half as large as its new one. A list has 32 bytes before what is in it.
        let position = MemoryLayout<LocalBlocks.Position>.stride + MemoryLayout<[UInt32]>.stride
        let lists = 2 * blocks * (32 + LocalBlocks.numbersPerPosition * MemoryLayout<UInt32>.stride)
        return places * PacketOptions.entryBytes + owners + places * position * 3 / 2 + lists
    }

    /// The bytes counted for keeping one packet, or one block, cover its record, the lists it holds (32 bytes each
    /// before what is in them), and a growing list's old copy and new one, which may have room for twice as many.
    @Test func `what is counted for keeping a packet or a block is enough`() {
        // Its bytes, its one process option and its labels; and its place in the list of those to write.
        let lists = 3 * 32 + MemoryLayout<PcapngPacket.ProcessThread>.stride + 3 * MemoryLayout<UInt32>.stride
        let place = 3 * MemoryLayout<Int>.stride
        #expect(3 * HeldPackets.entryBytes + lists + place <= HeldPackets.overheadBytes)
        #expect(3 * LocalBlocks.entryBytes + 32 <= LocalBlocks.overheadBytes)
    }
}

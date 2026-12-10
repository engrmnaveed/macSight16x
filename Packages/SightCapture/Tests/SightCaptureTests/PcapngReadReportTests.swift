// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Nothing is skipped silently: the reader counts what it passes over, by kind, and says where and why it stopped.
struct PcapngReadReportTests {
    @Test(arguments: PcapngByteOrder.allCases)
    func `every skipped block is counted by its kind, and unreadable sections by their bytes`(
        _ order: PcapngByteOrder
    ) {
        let bytes = BaseFile.mixed(order)
        let read = readAll(bytes)
        let skipped = read.report.skipped

        #expect(read.error == nil)
        #expect(read.report.stop == nil)
        #expect(skipped.simplePackets == 1)
        #expect(skipped.obsoletePackets == 0)
        #expect(skipped.nameResolution == 1)
        #expect(skipped.interfaceStatistics == 1)
        #expect(skipped.decryptionSecrets == 2)
        #expect(skipped.custom == 2)
        #expect(skipped.localUse == 1)
        #expect(skipped.other == 0)
        #expect(skipped.total == 8)
        #expect(read.report.unreadableSections == 2)
        // The walked section's header and its two blocks, and the skipped one's header and stated length.
        #expect(read.report.unreadableSectionBytes == 2 * (28 + BaseFile.inner(order).count))
    }

    @Test func `obsolete packet blocks and other types are counted on their own lines, and kept blocks not at all`() {
        let bytes = Raw.header + Raw.block(BlockType.obsoletePacket, [0, 0, 0, 0]) + Raw.block(0x99, [])
            + Raw.block(0x8000_0002, []) + Raw.block(BlockType.customCopyable, [0, 0, 0, 0])
        let skipped = readAll(bytes).report.skipped
        #expect(skipped.obsoletePackets == 1)
        #expect(skipped.other == 1)
        #expect(skipped.localUse == 1)
        #expect(skipped.custom == 1)
        let kept = readAll(bytes, keeping: [BlockType.customCopyable, BlockType.obsoletePacket]).report.skipped
        #expect(kept.custom == 0)
        // The writer may not write an obsolete packet block, so the reader never keeps one.
        #expect(kept.obsoletePackets == 1)
    }

    @Test func `where and why reading stopped is the start of the block that could not be read`() {
        let packet = Raw.packet(data: [1, 2, 3, 4])
        let bytes = Raw.headerAndInterface + packet + Raw.packet(interface: 7)
        let read = readAll(bytes)
        let start = Raw.headerAndInterface.count + packet.count

        #expect(read.error == .unknownInterface)
        #expect(read.report.stop == PcapngReadReport.Stop(offset: start, reason: .unknownInterface))
        #expect(readAll([]).report.stop == PcapngReadReport.Stop(offset: 0, reason: .truncated))
        // A section whose stated length is not its length is found out at the end of the file.
        let stated = Raw.sectionHeader(sectionLength: 4) + []
        #expect(readAll(stated).report.stop == PcapngReadReport.Stop(
            offset: stated.count,
            reason: .sectionLengthDisagrees
        ))
    }

    @Test func `the report holds numbers and fixed reasons only`() {
        let report = readAll(Raw.headerAndInterface + Raw.packet(interface: 7)).report
        var dumped = ""
        dump(report, to: &dumped)
        #expect(!dumped.contains("\""))
    }
}

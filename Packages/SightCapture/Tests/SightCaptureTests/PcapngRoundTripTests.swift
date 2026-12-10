// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// What the writer writes, the reader reads back as it was: every block, every option, in either byte order.
struct PcapngRoundTripTests {
    @Test(arguments: PcapngByteOrder.allCases)
    func `write then read gives the same blocks and options`(_ order: PcapngByteOrder) throws {
        let blocks = Fixture.blocks(order)
        let bytes = try PcapngWriter.bytes(of: blocks)

        let kept = readAll(bytes, keeping: [0x0000_0BAD])
        #expect(kept.error == nil)
        #expect(kept.blocks == blocks)
        #expect(kept.offset == bytes.count)

        let skipped = readAll(bytes)
        #expect(skipped.error == nil)
        #expect(skipped.blocks == Fixture.skipped(blocks))
    }

    @Test func `sections in different byte orders follow one another in one file`() throws {
        let blocks = Fixture.blocks(.bigEndian) + Fixture.blocks(.littleEndian) + Fixture.blocks(.bigEndian)
        let bytes = try PcapngWriter.bytes(of: blocks)

        let read = readAll(bytes, keeping: [0x0000_0BAD])
        #expect(read.error == nil)
        #expect(read.blocks == blocks)
    }

    @Test func `the two byte orders give files of one length that differ in their numbers`() throws {
        let little = try PcapngWriter.bytes(of: Fixture.blocks(.littleEndian))
        let big = try PcapngWriter.bytes(of: Fixture.blocks(.bigEndian))

        #expect(little.count == big.count)
        #expect(little != big)
        // The section header's type reads the same either way.
        #expect(little.prefix(4) == [0x0A, 0x0D, 0x0D, 0x0A])
        #expect(big.prefix(4) == [0x0A, 0x0D, 0x0D, 0x0A])
        #expect(little[8 ..< 12] == [0x4D, 0x3C, 0x2B, 0x1A])
        #expect(big[8 ..< 12] == [0x1A, 0x2B, 0x3C, 0x4D])
    }

    @Test func `every resolution round-trips its timestamps exactly`() throws {
        var blocks: [PcapngBlock] = [.section(PcapngSection(byteOrder: .littleEndian))]
        let resolutions: [PcapngTimestampResolution?] = [nil] + (0 ... 255)
            .map { PcapngTimestampResolution(rawValue: UInt8($0)) }
        for resolution in resolutions {
            blocks.append(.interface(PcapngInterface(linkType: .raw, timestampResolution: resolution)))
        }
        for (index, timestamp) in [0, 1, 999_999, 1 << 32, 1_796_000_000_000_000, UInt64.max].enumerated() {
            blocks.append(.packet(Fixture.plainPacket(
                interfaceID: UInt32(index * 37 % resolutions.count),
                data: [1],
                timestamp: timestamp
            )))
        }
        let bytes = try PcapngWriter.bytes(of: blocks)

        #expect(readAll(bytes).blocks == blocks)
    }

    @Test func `a 1.2 section is read as 1.0, as the specification asks`() {
        let bytes = Raw.sectionHeader(minor: 2) + Raw.interface() + Raw.packet(data: [1, 2, 3])
        let read = readAll(bytes)

        #expect(read.error == nil)
        #expect(read.blocks.count == 3)
        #expect(read.blocks.first == .section(PcapngSection(byteOrder: .littleEndian)))
    }

    @Test func `text keeps its text, ends at a zero byte, is mended where not UTF-8 and is cut at the limit`() throws {
        let long = String(repeating: "é", count: 3000)
        let options = Raw.option(2, Array("en0\u{0}hidden".utf8)) + Raw.option(3, [0x61, 0xFF, 0x62])
            + Raw.option(4, Array(long.utf8)) + Raw.endOfOptions()
        let read = readAll(Raw.sectionHeader(options: options))

        let section = try #require(read.blocks.first)
        guard case let .section(header) = section else {
            Issue.record("not a section")
            return
        }
        #expect(header.hardware?.untrusted == "en0")
        #expect(header.operatingSystem?.untrusted == "a\u{FFFD}b")
        #expect(header.application?.isTruncated == true)
        #expect(header.application?.untrusted.utf8.count == ObservedString.byteLimit)
    }

    @Test func `the context of a packet turns its timestamp into a time`() throws {
        let interface = PcapngInterface(
            linkType: .ethernet,
            snapLength: 128,
            timestampResolution: .nanoseconds,
            timestampOffset: 10
        )
        let blocks: [PcapngBlock] = [
            .section(PcapngSection(byteOrder: .bigEndian)),
            .interface(interface),
            .packet(Fixture.plainPacket(data: [1], timestamp: 1_500_000_000)),
        ]
        var reader = try PcapngReader(bytes: PcapngWriter.bytes(of: blocks))
        _ = try reader.next()
        _ = try reader.next()
        guard case let .packet(packet) = try reader.next() else {
            Issue.record("not a packet")
            return
        }

        let context = try #require(reader.context(of: packet))
        #expect(context == PcapngPacketContext(interface: interface))
        #expect(context.linkType == .ethernet)
        #expect(context.snapLength == 128)
        #expect(context.time(of: packet) == .seconds(11) + .milliseconds(500))
        #expect(context.timestamp(for: .seconds(11) + .milliseconds(500)) == 1_500_000_000)
        #expect(reader.context(of: PcapngPacket(interfaceID: 1, timestamp: 0, originalLength: 0, data: [])) == nil)
    }
}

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

        let kept = readAll(bytes, keeping: Fixture.keptTypes)
        #expect(kept.error == nil)
        #expect(kept.blocks == Fixture.asRead(blocks))
        #expect(kept.offset == bytes.count)

        let skipped = readAll(bytes)
        #expect(skipped.error == nil)
        #expect(skipped.blocks == Fixture.asRead(blocks, keeping: []))
        #expect(skipped.report.skipped.custom == 2)
    }

    @Test(arguments: PcapngByteOrder.allCases)
    func `read, write and read again gives the same, less what says not to copy it`(_ order: PcapngByteOrder) throws {
        let first = try readAll(PcapngWriter.bytes(of: Fixture.blocks(order)), keeping: Fixture.keptTypes)
        let rewritten = try PcapngWriter.bytes(of: first.blocks)
        let second = readAll(rewritten, keeping: Fixture.keptTypes)

        #expect(second.error == nil)
        #expect(second.blocks == Fixture.rewritable(first.blocks))
        // Written again, a file read back from a rewrite is the same file, byte for byte.
        #expect(try PcapngWriter.bytes(of: second.blocks) == rewritten)
    }

    @Test func `sections in different byte orders follow one another in one file`() throws {
        let blocks = Fixture.blocks(.bigEndian) + Fixture.blocks(.littleEndian) + Fixture.blocks(.bigEndian)
        let bytes = try PcapngWriter.bytes(of: blocks)

        let read = readAll(bytes, keeping: Fixture.keptTypes)
        #expect(read.error == nil)
        #expect(read.blocks == Fixture.asRead(blocks))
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

    @Test func `text keeps its bytes, and shows them up to a zero byte, mended where not UTF-8 and cut at the limit`(
    ) throws {
        let long = Array(String(repeating: "é", count: 3000).utf8)
        let values: [[UInt8]] = [Array("en0\u{0}hidden".utf8), [0x61, 0xFF, 0x62], long]
        let options = Raw.option(2, values[0]) + Raw.option(3, values[1]) + Raw.option(4, values[2]) + Raw
            .endOfOptions()
        let file = Raw.sectionHeader(options: options)
        let read = readAll(file)

        guard case let .section(header) = try #require(read.blocks.first) else {
            Issue.record("not a section")
            return
        }
        let hardware = try #require(header.hardware)
        let system = try #require(header.operatingSystem)
        let application = try #require(header.application)
        #expect([hardware.bytes, system.bytes, application.bytes] == values.map(PcapngBytes.init))
        #expect(hardware.text.untrusted == "en0")
        #expect(hardware.hasBytesNotShown && !hardware.isCut && !hardware.isMended)
        #expect(system.text.untrusted == "a\u{FFFD}b")
        #expect(system.isMended && !system.hasBytesNotShown)
        #expect(application.text.untrusted == String(repeating: "é", count: 2048))
        #expect(application.isCut && application.hasBytesNotShown && !application.text.isTruncated)
        // Written back, the bytes are the file's own.
        #expect(try PcapngWriter.bytes(of: read.blocks) == file)
    }

    @Test func `zeros after a zero byte are not bytes the text leaves out`() {
        let text = PcapngText(bytes: PcapngBytes(Array("abc".utf8) + [0, 0, 0]))
        #expect(text.text.untrusted == "abc")
        #expect(!text.hasBytesNotShown)
        #expect(PcapngText(bytes: PcapngBytes([0x61, 0, 0, 0x62])).hasBytesNotShown)
        #expect(PcapngText(bytes: []).text.untrusted.isEmpty)
    }

    @Test func `text is made from at most the first 4,096 bytes, however long the value`() {
        let value = PcapngBytes([UInt8](repeating: 0xFF, count: 65000))
        let text = PcapngText(bytes: value)
        // Each byte that is not UTF-8 shows as a three-byte replacement character, so 1,365 fit in the text.
        #expect(text.shown.count == 1365)
        #expect(text.isCut && !text.text.isTruncated)
        #expect(text.text.untrusted.utf8.count <= ObservedString.byteLimit)
        #expect(PcapngText(bytes: PcapngBytes([UInt8](repeating: 0x61, count: 5000))).shown.count == 4096)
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
        #expect(context.time(of: packet) == .known(.seconds(11) + .milliseconds(500)))
        #expect(context.timestamp(for: .seconds(11) + .milliseconds(500)) == 1_500_000_000)
        #expect(reader.context(of: PcapngPacket(interfaceID: 1, timestamp: 0, originalLength: 0, data: [])) == nil)
    }
}

// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// Blocks as large as the limit allows: every one the reader accepts, the writer can write back.
struct PcapngFullBlockTests {
    /// A kind of block that holds options: the file before it, its size without options, and how to build it.
    struct Kind: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let before: [UInt8]
        let bareBytes: Int
        let block: @Sendable (_ options: [UInt8]) -> [UInt8]
    }

    static let kinds = [
        Kind(testDescription: "section header", before: [], bareBytes: 28) { Raw.sectionHeader(options: $0) },
        Kind(testDescription: "interface", before: Raw.header, bareBytes: 20) { Raw.interface(options: $0) },
        Kind(testDescription: "enhanced packet", before: Raw.headerAndInterface, bareBytes: 36) {
            Raw.packet(data: [1, 2, 3, 4], options: $0)
        },
    ]

    /// Comments that take exactly `count` bytes, a multiple of four, with no end-of-options marker.
    static func comments(_ count: Int) -> [UInt8] {
        stride(from: 0, to: count, by: 65536).flatMap { start in
            Raw.option(1, [UInt8](repeating: 0x61, count: min(count - start, 65536) - 4))
        }
    }

    /// The file with its last block, which has comments and perhaps a marker, `size` bytes long.
    static func file(_ kind: Kind, size: Int, marker: Bool) -> [UInt8] {
        let end = marker ? Raw.endOfOptions() : []
        return kind.before + kind.block(comments(size - kind.bareBytes - end.count) + end)
    }

    @Test(arguments: kinds)
    func `a block with no marker is read if it has room for one, and is written back with it`(_ kind: Kind) throws {
        let file = Self.file(kind, size: PcapngLimits.blockBytes - 4, marker: false)
        let read = readAll(file)
        #expect(read.error == nil)
        let written = try PcapngWriter.bytes(of: read.blocks)
        #expect(written == Self.file(kind, size: PcapngLimits.blockBytes, marker: true))
        #expect(readAll(written).blocks == read.blocks)
    }

    @Test(arguments: kinds)
    func `a block of the largest size with a marker is read and written back the same`(_ kind: Kind) throws {
        let file = Self.file(kind, size: PcapngLimits.blockBytes, marker: true)
        let read = readAll(file)
        #expect(read.error == nil)
        #expect(try PcapngWriter.bytes(of: read.blocks) == file)
    }

    @Test(arguments: kinds)
    func `a block of the largest size whose options have no marker is refused, and those before it are kept`(
        _ kind: Kind
    ) {
        let read = readAll(Self.file(kind, size: PcapngLimits.blockBytes, marker: false))
        #expect(read.error == .blockTooLarge)
        #expect(read.blocks == readAll(kind.before).blocks)
        #expect(read.report.stop?.reason == .blockTooLarge)
    }

    @Test func `a packet of the largest size with no options needs no room for a marker`() throws {
        let data = [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 32)
        let file = Raw.headerAndInterface + Raw.packet(data: data)
        let read = readAll(file)
        #expect(read.error == nil)
        #expect(try PcapngWriter.bytes(of: read.blocks) == file)
    }
}

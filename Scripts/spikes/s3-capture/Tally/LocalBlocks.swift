// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The blocks a capture tool adds of its own: those of the types the pcapng draft leaves for local use.
///
/// No source this spike may use says what is in them, so nothing here reads them, and no packet is tied to a program
/// by them. They are only searched: the lab knows its own process numbers, and where one of those stands in a block
/// is a fact observed on the Mac itself. The report gives such places as an offset, the body's length and how often,
/// and never a value.
struct LocalBlocks {
    private struct Block {
        var type: UInt32
        var bodyBytes: Int
        var order: PcapngByteOrder
        /// The body's first bytes, `headBytes` at most.
        var head: [UInt8]
    }

    /// One place in the blocks of one type and length.
    private struct Place: Hashable {
        var type: UInt32
        var bodyBytes: Int
        var offset: Int
        var isInSectionOrder: Bool
    }

    /// The types for local use are those with the highest bit set.
    static func isLocal(_ type: UInt32) -> Bool {
        type & 0x8000_0000 != 0
    }

    /// How much of a body is kept and searched.
    static let headBytes = 512
    /// The most held, counting each block's kept bytes and `overheadBytes` for keeping it.
    static let heldLimit = 1_048_576
    static let overheadBytes = 128
    /// What one block's own record takes. A growing list may have room for twice as many.
    static let entryBytes = MemoryLayout<Block>.stride
    /// The most places reported.
    static let placeLimit = 64

    private var blocks: [Block] = []
    private(set) var bytes = 0
    private var notHeld: UInt64 = 0
    private var cut: UInt64 = 0

    mutating func add(_ type: UInt32, _ body: PcapngBytes, _ order: PcapngByteOrder) {
        let size = min(body.count, Self.headBytes) + Self.overheadBytes
        guard bytes + size <= Self.heldLimit else {
            notHeld += 1
            return
        }
        bytes += size
        cut += body.count > Self.headBytes ? 1 : 0
        blocks.append(Block(
            type: type, bodyBytes: body.count, order: order, head: Array(body.untrusted.prefix(Self.headBytes))
        ))
    }

    /// The report's record, with the places where a process number of the lab's stands when the truth is known.
    func record(_ truth: TruthIndex?) -> LocalBlocksRecord {
        var record = LocalBlocksRecord()
        record.blocks = UInt64(blocks.count) + notHeld
        record.blocksNotHeld = notHeld
        record.blocksCut = cut
        guard let truth else {
            return record
        }
        record.labNumbers = UInt64(truth.processCount)
        var found: [Place: (count: UInt64, different: Set<UInt32>)] = [:]
        for block in blocks {
            record.blocksSearched += 1
            for (place, process) in Self.places(in: block, truth) {
                guard found[place] != nil || found.count < Self.placeLimit else {
                    record.matchesPastLimit += 1
                    continue
                }
                found[place, default: (0, [])].count += 1
                found[place]?.different.insert(process)
            }
        }
        record.places = found.map { place, matches in
            LocalPlaceRecord(
                blockType: UInt64(place.type), bodyBytes: UInt64(place.bodyBytes), offset: UInt64(place.offset),
                isInSectionOrder: place.isInSectionOrder, count: matches.count,
                differentNumbers: UInt64(matches.different.count)
            )
        }.sorted(by: Self.comesFirst)
        return record
    }

    /// The most frequent place first; places as frequent by type, length, offset and byte order.
    private static func comesFirst(_ one: LocalPlaceRecord, _ two: LocalPlaceRecord) -> Bool {
        guard one.count == two.count else {
            return one.count > two.count
        }
        func key(_ place: LocalPlaceRecord) -> [UInt64] {
            [place.blockType, place.bodyBytes, place.offset, place.isInSectionOrder ? 0 : 1]
        }
        return key(one).lexicographicallyPrecedes(key(two))
    }

    /// Every place in the block's kept bytes where 32 bits, read in either byte order, are a process number of the
    /// lab's.
    private static func places(in block: Block, _ truth: TruthIndex) -> [(Place, UInt32)] {
        let window = ByteWindow(block.head)
        var places: [(Place, UInt32)] = []
        for offset in 0 ..< max(0, block.head.count - 3) {
            guard let little = window.little(offset, 4), let big = window.big(offset, 4) else {
                break
            }
            for (value, order) in [(little, PcapngByteOrder.littleEndian), (big, .bigEndian)] {
                let process = UInt32(truncatingIfNeeded: value)
                if truth.isOfLab(process) {
                    places.append((Place(
                        type: block.type, bodyBytes: block.bodyBytes, offset: offset,
                        isInSectionOrder: order == block.order
                    ), process))
                }
            }
        }
        return places
    }
}

// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The blocks a capture tool adds of its own: those of the types the pcapng draft leaves for local use.
///
/// No source this spike may use says what is in them, so here they are not read, and no packet is tied to a program by
/// them. They are only searched for what the lab knows of itself, its process numbers and its program name: where one
/// of those stands in a block is a fact observed on the Mac itself. The report gives such places as an offset, the
/// body's length and how often, and never a value. What sitting 1 observed so is what `OwnPrograms` reads; this search
/// goes on beside it, to show whether a run still bears it out.
struct LocalBlocks {
    private struct Block {
        var type: UInt32
        var section: UInt32
        /// The block's places in its section, as `BlockCounting` counts them.
        var placeInType: UInt32
        var placeInSection: UInt32
        var order: PcapngByteOrder
        var bodyBytes: Int
        /// The body's first bytes, `headBytes` at most.
        var head: [UInt8]
    }

    /// A block's place in its section, the first block having place 0.
    struct Position: Hashable {
        var section: UInt32
        var counting: BlockCounting
        var place: UInt32
    }

    /// Something of the lab's found in one block: a process number, or the program's name.
    private struct Find {
        var offset: Int
        var form: LocalPlaceForm
        var process: UInt32?
    }

    /// One place in the blocks of one type and length.
    private struct Place: Hashable {
        var type: UInt32
        var bodyBytes: Int
        var offset: Int
        var form: LocalPlaceForm
    }

    /// The types for local use are those with the highest bit set.
    static func isLocal(_ type: UInt32) -> Bool {
        type & 0x8000_0000 != 0
    }

    /// How much of a body is kept and searched.
    static let headBytes = 512
    /// The most held, counting each block's kept bytes and `overheadBytes` for keeping it: room for more than two
    /// thousand of the blocks sitting 1 met, which in no run were more than 92.
    static let heldLimit = 524_288
    static let overheadBytes = 192
    /// What one block's own record takes. A growing list may have room for twice as many.
    static let entryBytes = MemoryLayout<Block>.stride
    /// The most types held in one section.
    static let typeLimit = 64
    /// The most places reported.
    static let placeLimit = 64
    /// The most different process numbers kept for one position.
    static let numbersPerPosition = 4

    private var blocks: [Block] = []
    private(set) var bytes = 0
    private var notHeld: UInt64 = 0
    private var cut: UInt64 = 0
    private(set) var section: UInt32 = 0
    /// The blocks of the section so far, its header not counted, and those of each type for local use.
    private var passed: UInt32 = 0
    private var passedByType: [UInt32: UInt32] = [:]

    /// Counts from the start again, as a section header was read.
    mutating func startSection() {
        section &+= 1
        passed = 0
        passedByType.removeAll(keepingCapacity: true)
    }

    /// Counts a block of any type after the section's header.
    mutating func pass() {
        passed &+= 1
    }

    /// Holds the block that was counted last, if there is room.
    mutating func add(_ type: UInt32, _ body: PcapngBytes, _ order: PcapngByteOrder) {
        guard passedByType.count < Self.typeLimit || passedByType[type] != nil else {
            notHeld += 1
            return
        }
        let placeInType = passedByType[type] ?? 0
        passedByType[type] = placeInType &+ 1
        let size = min(body.count, Self.headBytes) + Self.overheadBytes
        guard bytes + size <= Self.heldLimit else {
            notHeld += 1
            return
        }
        bytes += size
        cut += body.count > Self.headBytes ? 1 : 0
        blocks.append(Block(
            type: type, section: section, placeInType: placeInType, placeInSection: passed &- 1, order: order,
            bodyBytes: body.count, head: Array(body.untrusted.prefix(Self.headBytes))
        ))
    }

    /// The report's record, with the places where a process number or the name of the lab's stands when the truth is
    /// known.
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
            for find in Self.finds(in: block, truth) {
                let place = Place(type: block.type, bodyBytes: block.bodyBytes, offset: find.offset, form: find.form)
                guard found[place] != nil || found.count < Self.placeLimit else {
                    record.matchesPastLimit += 1
                    continue
                }
                found[place, default: (0, [])].count += 1
                if let process = find.process {
                    found[place]?.different.insert(process)
                }
            }
        }
        record.places = found.map { place, matches in
            LocalPlaceRecord(
                blockType: UInt64(place.type), bodyBytes: UInt64(place.bodyBytes), offset: UInt64(place.offset),
                form: place.form, count: matches.count, differentNumbers: UInt64(matches.different.count)
            )
        }.sorted(by: Self.comesFirst)
        return record
    }

    /// The process numbers of the lab's in the blocks that hold any, by the blocks' positions. Blocks of two types
    /// may have one position; it then has the numbers of both.
    func labPositions(_ truth: TruthIndex) -> [Position: [UInt32]] {
        var positions: [Position: [UInt32]] = [:]
        for block in blocks {
            let places: [(BlockCounting, UInt32)] = [
                (.amongItsType, block.placeInType), (.amongAll, block.placeInSection),
            ]
            for process in Self.finds(in: block, truth).compactMap(\.process) {
                for (counting, place) in places {
                    let position = Position(section: block.section, counting: counting, place: place)
                    let known = positions[position] ?? []
                    if known.count < Self.numbersPerPosition, !known.contains(process) {
                        positions[position] = known + [process]
                    }
                }
            }
        }
        return positions
    }

    /// The most frequent place first; places as frequent by type, length, offset and form.
    private static func comesFirst(_ one: LocalPlaceRecord, _ two: LocalPlaceRecord) -> Bool {
        guard one.count == two.count else {
            return one.count > two.count
        }
        func key(_ place: LocalPlaceRecord) -> [UInt64] {
            let form = LocalPlaceForm.allCases.firstIndex(of: place.form) ?? 0
            return [place.blockType, place.bodyBytes, place.offset, UInt64(form)]
        }
        return key(one).lexicographicallyPrecedes(key(two))
    }

    /// Every offset in the block's kept bytes where 32 bits, read in either byte order, are a process number of the
    /// lab's, and every one where the lab's program name starts.
    private static func finds(in block: Block, _ truth: TruthIndex) -> [Find] {
        let window = ByteWindow(block.head)
        let name = Array(Fixed.labName.utf8)
        var finds: [Find] = []
        for offset in block.head.indices {
            for order in [block.order, block.order == .littleEndian ? .bigEndian : .littleEndian] {
                guard let value = window.number(offset, 4, order) else {
                    break
                }
                let process = UInt32(truncatingIfNeeded: value)
                if truth.isOfLab(process) {
                    let form: LocalPlaceForm = order == block.order ? .numberInSectionOrder : .numberInOtherOrder
                    finds.append(Find(offset: offset, form: form, process: process))
                }
            }
            if block.head[offset...].starts(with: name) {
                finds.append(Find(offset: offset, form: .labName))
            }
        }
        return finds
    }
}

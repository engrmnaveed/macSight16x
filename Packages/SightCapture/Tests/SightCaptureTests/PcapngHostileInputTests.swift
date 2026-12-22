// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// A valid file, and where each of its blocks and length fields is, found by walking its bytes.
struct MappedFile {
    /// A block: where it starts, its length, its type, and its fixed-fields minimum.
    struct Block {
        var start: Int
        var length: Int
        var type: UInt32
        var minimum: Int
    }

    let order: PcapngByteOrder
    let blocks: [PcapngBlock]
    let bytes: [UInt8]
    private(set) var spans: [Block] = []
    /// The offsets of every option's length field, and whether that option is the end-of-options marker.
    private(set) var optionLengths: [(offset: Int, isEnd: Bool)] = []
    /// The offsets of every packet's captured length field.
    private(set) var capturedLengths: [Int] = []

    /// The fixture's blocks, as the writer writes them.
    init(_ order: PcapngByteOrder) throws {
        let blocks = Fixture.blocks(order)
        try self.init(bytes: PcapngWriter.bytes(of: blocks), order: order, blocks: blocks)
    }

    /// A valid file of one byte order, mapped by walking its blocks.
    init(bytes: [UInt8], order: PcapngByteOrder, blocks: [PcapngBlock] = []) {
        self.order = order
        self.bytes = bytes
        self.blocks = blocks
        var start = 0
        while start + 8 <= bytes.count {
            let type = UInt32(order.load(bytes, at: start, width: 4))
            let length = Int(order.load(bytes, at: start + 4, width: 4))
            guard length >= 12, start + length <= bytes.count else { break }
            let minimum = switch type {
            case BlockType.sectionHeader: BlockType.sectionMinimumBytes
            case BlockType.interfaceDescription: BlockType.interfaceMinimumBytes
            case BlockType.enhancedPacket, BlockType.obsoletePacket: BlockType.packetMinimumBytes
            case BlockType.simplePacket: BlockType.simplePacketMinimumBytes
            default: BlockType.minimumBytes
            }
            spans.append(Block(start: start, length: length, type: type, minimum: minimum))
            start += length
        }
        for span in spans {
            mapOptions(of: span)
        }
    }

    /// The block boundaries: a cut at one of these leaves whole blocks only.
    var boundaries: [Int] {
        spans.map(\.start) + [bytes.count]
    }

    private mutating func mapOptions(of span: Block) {
        var offset: Int
        switch span.type {
        case BlockType.sectionHeader:
            offset = span.start + 24
        case BlockType.interfaceDescription:
            offset = span.start + 16
        case BlockType.enhancedPacket, BlockType.obsoletePacket:
            capturedLengths.append(span.start + 20)
            let captured = Int(order.load(bytes, at: span.start + 20, width: 4))
            offset = span.start + 28 + (captured + 3) / 4 * 4
        default:
            return
        }
        let end = span.start + span.length - 4
        while offset < end {
            let code = order.load(bytes, at: offset, width: 2)
            let length = Int(order.load(bytes, at: offset + 2, width: 2))
            optionLengths.append((offset + 2, code == 0))
            offset += 4 + (length + 3) / 4 * 4
        }
    }

    /// The file with the number at `offset` replaced.
    func replacing(_ offset: Int, width: Int, with value: UInt64) -> [UInt8] {
        var copy = bytes
        var number: [UInt8] = []
        order.append(value, width: width, to: &number)
        copy.replaceSubrange(offset ..< offset + width, with: number)
        return copy
    }
}

/// Lengths that point past the end, disagree, are zero or are as large as they can be: each is refused for that
/// reason, and the blocks before it are still read.
@Suite("Hostile lengths")
struct HostileLengthTests {
    static let files = PcapngByteOrder.allCases.compactMap { try? MappedFile($0) }

    @Test func `each fixture maps every block and length`() {
        #expect(Self.files.count == 2)
        for file in Self.files {
            #expect(file.spans.count == file.blocks.count)
            #expect(file.capturedLengths.count == 6)
            #expect(file.optionLengths.count > 40)
            #expect(readAll(file.bytes, keeping: Fixture.keptTypes).blocks == Fixture.asRead(file.blocks))
        }
    }

    @Test(arguments: files)
    func `every block length set to zero, all ones, the largest, or four more or less is refused`(_ file: MappedFile) {
        for (index, span) in file.spans.enumerated() {
            let before = Array(Fixture.asRead(file.blocks, keeping: []).prefix(index))
            let cases: [(UInt64, PcapngReadError)] = [
                (0, .blockTooShort),
                (0xFFFF_FFFF, .lengthNotMultipleOfFour),
                (0xFFFF_FFFC, .lengthPastEnd),
                (UInt64(span.length + 4), index == file.spans.count - 1 ? .lengthPastEnd : .lengthsDisagree),
                (UInt64(span.length - 4), span.length - 4 < span.minimum ? .blockTooShort : .lengthsDisagree),
            ]
            for (value, error) in cases {
                let read = readAll(file.replacing(span.start + 4, width: 4, with: value))
                #expect(read.error == error, "block \(index) of \(file.order), length \(value)")
                #expect(read.blocks == before, "block \(index) of \(file.order), length \(value)")
            }
        }
    }

    @Test(arguments: files)
    func `every closing length that disagrees is refused`(_ file: MappedFile) {
        for (index, span) in file.spans.enumerated() {
            for value: UInt64 in [0, UInt64(span.length + 4), UInt64(span.length - 4), 0xFFFF_FFFF] {
                let read = readAll(file.replacing(span.start + span.length - 4, width: 4, with: value))
                #expect(read.error == .lengthsDisagree, "block \(index) of \(file.order), closing length \(value)")
                #expect(read.blocks.count == index, "block \(index) of \(file.order), closing length \(value)")
            }
        }
    }

    @Test(arguments: files)
    func `every captured length past its block is refused`(_ file: MappedFile) {
        for offset in file.capturedLengths {
            for value: UInt64 in [0xFFFF_FFFF, 0xFFFF_FFFC, UInt64(file.bytes.count)] {
                let read = readAll(file.replacing(offset, width: 4, with: value))
                #expect(read.error == .packetPastBlock, "captured length at \(offset) of \(file.order), \(value)")
            }
        }
    }

    @Test(arguments: files)
    func `every option length of the largest value is refused`(_ file: MappedFile) {
        for (offset, isEnd) in file.optionLengths {
            let read = readAll(file.replacing(offset, width: 2, with: 0xFFFF))
            let expected: PcapngReadError = isEnd ? .badOptionLength : .optionOverrunsBlock
            #expect(read.error == expected, "option length at \(offset) of \(file.order)")
        }
    }

    @Test(arguments: files)
    func `a file cut at every offset gives its whole blocks, then refuses the rest as cut`(_ file: MappedFile) {
        let expected = Fixture.asRead(file.blocks, keeping: [])
        for length in 0 ... file.bytes.count {
            let read = readAll(Array(file.bytes.prefix(length)))
            let whole = file.boundaries.lastIndex { $0 <= length } ?? 0
            let context = "\(file.order) cut at \(length)"
            if length > 0, file.boundaries.contains(length) {
                #expect(read.error == nil, "\(context)")
            } else {
                #expect(
                    read.error == .truncated || read.error == .lengthPastEnd,
                    "\(context): \(String(describing: read.error))"
                )
            }
            #expect(read.blocks == Array(expected.prefix(whole)), "\(context)")
            #expect(read.offset <= length, "\(context)")
        }
    }

    @Test(arguments: files)
    func `a cut file whose section states its length is refused at the end`(_ file: MappedFile) {
        let sectionLength = UInt64(file.bytes.count - file.spans[0].length)
        let stated = file.replacing(16, width: 8, with: sectionLength)
        #expect(readAll(stated).error == nil)
        for boundary in file.boundaries.dropFirst().dropLast() {
            #expect(readAll(Array(stated.prefix(boundary))).error == .sectionLengthDisagrees, "cut at \(boundary)")
        }
    }
}

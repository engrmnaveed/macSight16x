// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// How long reading one small input may take in a debug build before the test calls it slow.
private let readingBudget = Duration.milliseconds(250)

/// A valid file, and where each of its blocks and length fields is, found by walking the bytes the writer made.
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

    init(_ order: PcapngByteOrder) throws {
        self.order = order
        blocks = Fixture.blocks(order)
        var writer = PcapngWriter()
        var output: [UInt8] = []
        for block in blocks {
            let start = output.count
            try writer.write(block, into: &output)
            let type = UInt32(order.load(output, at: start, width: 4))
            let minimum = switch type {
            case BlockType.sectionHeader: BlockType.sectionMinimumBytes
            case BlockType.interfaceDescription: BlockType.interfaceMinimumBytes
            case BlockType.enhancedPacket: BlockType.packetMinimumBytes
            default: BlockType.minimumBytes
            }
            spans.append(Block(start: start, length: output.count - start, type: type, minimum: minimum))
        }
        bytes = output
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
        case BlockType.enhancedPacket:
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
            #expect(readAll(file.bytes, keeping: [0x0000_0BAD]).blocks == file.blocks)
        }
    }

    @Test(arguments: files)
    func `every block length set to zero, all ones, the largest, or four more or less is refused`(_ file: MappedFile) {
        for (index, span) in file.spans.enumerated() {
            let before = Array(Fixture.skipped(file.blocks).prefix(index))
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
        let expected = Fixture.skipped(file.blocks)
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

/// The seeded random test of the reader: changed, cut, repeated, random and huge-length inputs.
@Suite("Random hostile input")
struct RandomHostileInputTests {
    static let seeds: Range<UInt64> = 0 ..< 10000
    static let files = PcapngByteOrder.allCases.compactMap { try? MappedFile($0) }

    /// Numbers a length field is likely to be broken into.
    static let lengths: [UInt64] = [
        0,
        1,
        3,
        4,
        8,
        11,
        12,
        16,
        20,
        28,
        32,
        0xFFFF,
        0x10000,
        0x100000,
        0x100004,
        0x7FFF_FFFF,
        0xFFFF_FFF8,
        0xFFFF_FFFC,
        0xFFFF_FFFF,
    ]

    static func input(seed: UInt64) -> [UInt8] {
        var random = SeededGenerator(state: seed)
        let file = files[random.below(files.count)]
        switch random.below(7) {
        case 0: return changed(file.bytes, using: &random)
        case 1: return changed(Array(file.bytes.prefix(random.below(file.bytes.count))), using: &random, upTo: 2)
        case 2: return brokenLength(file, using: &random)
        case 3: return repeated(file.bytes, using: &random)
        case 4: return removed(file.bytes, using: &random)
        case 5: return afterHeader(file, using: &random) { random in UInt64(truncatingIfNeeded: random.next()) }
        default:
            // Words that are mostly small numbers, so that random lengths often fit.
            return afterHeader(file, using: &random) { random in
                random.chance(60) ? UInt64(random.below(64)) : random.next()
            }
        }
    }

    /// A few bytes changed to anything.
    static func changed(_ bytes: [UInt8], using random: inout SeededGenerator, upTo most: Int = 5) -> [UInt8] {
        var bytes = bytes
        for _ in 0 ..< 1 + random.below(most + 1) where !bytes.isEmpty {
            bytes[random.below(bytes.count)] = UInt8(truncatingIfNeeded: random.next())
        }
        return bytes
    }

    /// A block, option or captured length set to a likely or a random value.
    static func brokenLength(_ file: MappedFile, using random: inout SeededGenerator) -> [UInt8] {
        let value = random.chance(70) ? lengths[random.below(lengths.count)] : random.next()
        switch random.below(3) {
        case 0:
            let span = file.spans[random.below(file.spans.count)]
            let offset = random.chance(50) ? span.start + 4 : span.start + span.length - 4
            return file.replacing(offset, width: 4, with: value)
        case 1:
            let offset = file.optionLengths[random.below(file.optionLengths.count)].offset
            return file.replacing(offset, width: 2, with: value & 0xFFFF)
        default:
            let offset = file.capturedLengths[random.below(file.capturedLengths.count)]
            return file.replacing(offset, width: 4, with: value)
        }
    }

    /// A stretch repeated in place.
    static func repeated(_ bytes: [UInt8], using random: inout SeededGenerator) -> [UInt8] {
        var bytes = bytes
        let start = random.below(bytes.count)
        let stretch = bytes[start ..< min(bytes.count, start + 1 + random.below(64))]
        for _ in 0 ..< 1 + random.below(8) {
            bytes.insert(contentsOf: stretch, at: start)
        }
        return bytes
    }

    /// A stretch removed.
    static func removed(_ bytes: [UInt8], using random: inout SeededGenerator) -> [UInt8] {
        var bytes = bytes
        let start = random.below(bytes.count)
        bytes.removeSubrange(start ..< min(bytes.count, start + 1 + random.below(64)))
        return bytes
    }

    /// The file's section header, then up to 1,024 random four-byte words in its byte order.
    static func afterHeader(
        _ file: MappedFile,
        using random: inout SeededGenerator,
        word: (inout SeededGenerator) -> UInt64
    ) -> [UInt8] {
        var bytes = Array(file.bytes.prefix(file.spans[0].length))
        for _ in 0 ..< random.below(1024) {
            file.order.append(word(&random), width: 4, to: &bytes)
        }
        return bytes
    }

    /// What reading one input gave, and what was wrong, if anything.
    struct Trial {
        var outcome: String
        var problem: String?
    }

    static func trial(seed: UInt64) -> Trial {
        let bytes = input(seed: seed)
        var read = ReadOutcome()
        let took = ContinuousClock().measure {
            read = readAll(bytes, keeping: [0x0000_0BAD])
        }
        var problems: [String] = []
        if took > readingBudget {
            problems.append("took \(took)")
        }
        if read.offset > bytes.count {
            problems.append("offset \(read.offset) past the end")
        }
        if read.error == nil {
            // Whatever the reader accepts, the writer refuses, or writes back to read as the same blocks.
            if let rewritten = try? PcapngWriter.bytes(of: read.blocks) {
                let again = readAll(rewritten, keeping: [0x0000_0BAD])
                if again.error != nil || again.blocks != read.blocks {
                    problems.append("read differently once written again")
                }
            }
        }
        let problem = problems.isEmpty ? nil : "seed \(seed): " + problems.joined(separator: ", ")
        return Trial(outcome: read.error.map { "\($0)" } ?? "read", problem: problem)
    }

    @Test func `every input is refused or read, quickly, and what is read writes back the same`() {
        let trials = Self.seeds.map(Self.trial)
        let problems = trials.compactMap(\.problem)
        let outcomes = Dictionary(trials.map { ($0.outcome, 1) }, uniquingKeysWith: +)
        print("Random hostile input: \(Self.seeds.count) inputs, seeds \(Self.seeds)")
        print("Outcomes: \(outcomes.sorted { $0.key < $1.key })")

        #expect(problems.isEmpty, "\(problems.prefix(5))")
        // The inputs reach the reader's refusals and the files it accepts.
        let reached: [String] = [
            "read", "truncated", "blockTooShort", "lengthNotMultipleOfFour", "lengthPastEnd",
            "lengthsDisagree", "packetPastBlock", "optionOverrunsBlock", "badOptionLength", "unknownInterface",
        ]
        for expected in reached {
            #expect(outcomes[expected, default: 0] > 0, "no input was \(expected)")
        }
    }
}

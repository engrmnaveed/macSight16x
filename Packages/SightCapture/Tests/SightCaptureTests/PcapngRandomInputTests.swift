// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// How much processor time reading one small input may take in a debug build before the test calls it slow. It bounds
/// processor time, not the wall clock: a busy machine makes a read wait, and waiting is not the reader's cost (M0-23).
private let readingBudget = Duration.milliseconds(250)

/// Valid files for the seeded test to change, each mapped by its blocks and length fields.
enum BaseFile {
    /// Every base file: the fixture, text at and around the limit, and a file of every kind of block the reader
    /// skips, with secrets, values not to copy and unreadable sections, each in both byte orders.
    static let all: [MappedFile] = PcapngByteOrder.allCases.flatMap { order in
        [
            (try? MappedFile(order)) ?? MappedFile(bytes: [], order: order),
            MappedFile(bytes: text(order), order: order),
            MappedFile(bytes: mixed(order), order: order),
        ]
    }

    /// A text value of `count` bytes of one of five kinds: ASCII, UTF-8, not UTF-8, a zero inside, zeros at the end.
    static func text(_ count: Int, kind: Int) -> [UInt8] {
        switch kind % 5 {
        case 0: [UInt8](repeating: 0x61, count: count)
        case 1: Array(String(repeating: "é", count: count / 2).utf8) + [UInt8](repeating: 0x62, count: count % 2)
        case 2: [UInt8](repeating: 0xFF, count: count)
        case 3: [UInt8](repeating: 0x63, count: count / 2) + [0] + [UInt8](
                repeating: 0x64,
                count: max(count - count / 2 - 1, 0)
            )
        default: [UInt8](repeating: 0x65, count: max(count - 3, 0)) + [0, 0, 0].prefix(count)
        }
    }

    /// Text options of every kind at and around the 4,096-byte limit, in a section, an interface and packets.
    static func text(_ order: PcapngByteOrder) -> [UInt8] {
        let lengths = [0, 1, 4095, 4096, 4097, 5000]
        let comments = lengths.enumerated().flatMap { index, length in
            Raw.option(1, text(length, kind: index), order)
        }
        let custom = Raw.option(2988, Raw.u32(32473, order) + text(4096, kind: 2), order)
            + Raw.option(19372, Raw.u32(32473, order) + text(4097, kind: 3), order)
        let names = Raw.option(2, text(4097, kind: 3), order) + Raw.option(3, text(4095, kind: 2), order)
        return Raw.sectionHeader(order, options: comments + Raw.endOfOptions(order))
            + Raw.interface(order, options: names + custom)
            + Raw.packet(order, data: [1, 2, 3], options: comments)
            + Raw.packet(order, timestamp: 1, data: [], options: custom + Raw.endOfOptions(order))
    }

    /// A packet with data and a process.
    static func packet(_ order: PcapngByteOrder) -> [UInt8] {
        Raw.packet(order, data: [0x45, 0, 0, 20], options: Raw.option(8, Raw.u32(42, order) + Raw.u32(0, order), order))
    }

    /// What a section of another version holds in the mixed file: an interface and a packet.
    static func inner(_ order: PcapngByteOrder) -> [UInt8] {
        Raw.interface(order) + packet(order)
    }

    /// Flags, a hash, and an option that only an enhanced packet has.
    static func obsoleteOptions(_ order: PcapngByteOrder) -> [UInt8] {
        Raw.option(2, Raw.u32(1, order), order) + Raw.option(3, [0, 7], order) + Raw.option(5, [1, 2, 3], order)
    }

    /// Every kind of packet block and of block the reader skips or keeps, secrets among packets, values not to copy,
    /// and sections of another version with and without a stated length.
    static func mixed(_ order: PcapngByteOrder) -> [UInt8] {
        let secrets = Raw.block(
            BlockType.decryptionSecrets,
            Array("TLSK not a real key, for tests only".utf8) + [0],
            order
        )
        return Raw.sectionHeader(order) + Raw.interface(order) + packet(order) + secrets
            + Raw.simplePacket(order, data: [1, 2, 3, 4])
            + Raw.obsoletePacket(order, drops: 2, data: [1, 2, 3], options: obsoleteOptions(order))
            + Raw.block(BlockType.nameResolution, [0, 0, 0, 0], order)
            + Raw.block(BlockType.interfaceStatistics, Raw.u32(0, order) + Raw.u64(0, order), order)
            + Raw.block(0x8000_0001, [1, 2, 3, 4], order)
            + Raw.block(BlockType.customCopyable, Raw.u32(32473, order), order)
            + Raw.block(BlockType.customNotCopyable, Raw.u32(32473, order) + [5, 6, 7, 8], order)
            + packet(order)
            + Raw.sectionHeader(order, major: 2) + inner(order)
            + Raw.sectionHeader(order, minor: 1, sectionLength: UInt64(inner(order).count)) + inner(order)
            + Raw.sectionHeader(order) + Raw.interface(order) + packet(order) + secrets + packet(order)
    }
}

extension RandomHostileInputTests {
    /// A new file of simple and obsolete packets on an interface of a random snapshot length: mostly as long as the
    /// interface keeps, some a few bytes off, and some with bits flipped.
    static func olderPackets(using random: inout SeededGenerator) -> [UInt8] {
        let order = PcapngByteOrder.allCases[random.below(2)]
        let snapLength = random.below(20)
        var bytes = Raw.sectionHeader(order) + Raw.interface(order, snapLength: UInt32(snapLength))
        for _ in 0 ..< 1 + random.below(5) {
            let original = random.below(30)
            let kept = snapLength == 0 ? original : min(original, snapLength)
            let count = random.chance(90) ? kept : max(kept + random.below(9) - 4, 0)
            let data = [UInt8](repeating: 0x45, count: count)
            if random.chance(50) {
                bytes += Raw.simplePacket(order, data: data, originalLength: UInt32(original))
            } else {
                let codes: [UInt16] = [1, 3, 4, 5, 8, 9, 0x8001, 19372]
                let options = (0 ..< random.below(3)).flatMap { _ in
                    Raw.option(codes[random.below(codes.count)], [0, 0, 0x7E, 0xD9, 5], order)
                }
                bytes += Raw.obsoletePacket(
                    order,
                    drops: random.chance(30) ? .max : UInt16(random.below(9)),
                    data: data,
                    originalLength: UInt32(original),
                    options: options
                )
            }
        }
        return random.chance(20) ? flipped(bytes, using: &random) : bytes
    }
}

/// The seeded random test of the reader and the writer together, on changed valid files.
@Suite("Random hostile input")
struct RandomHostileInputTests {
    static let seeds: Range<UInt64> = 0 ..< 10000

    /// Numbers a length field is likely to be broken into.
    static let lengths: [UInt64] = [
        0, 1, 3, 4, 8, 11, 12, 16, 20, 28, 32, 0xFFFF, 0x10000, 0x100000, 0x100004, 0x7FFF_FFFF, 0xFFFF_FFF8,
        0xFFFF_FFFC, 0xFFFF_FFFF,
    ]

    /// The shares of inputs the test must reach, as a fraction of all of them: a packet read, and a rewrite compared.
    /// Seeds 0 to 9,999 reach 0.81 and 0.95; the floors leave room for a change of inputs, not for a test that has
    /// stopped reaching past the first block.
    static let reachedPacketFloor = 0.7
    static let comparedFloor = 0.85

    static func input(seed: UInt64) -> [UInt8] {
        var random = SeededGenerator(state: seed)
        let file = BaseFile.all[random.below(BaseFile.all.count)]
        switch random.below(9) {
        case 0: return brokenLength(file, using: &random)
        case 1: return flipped(file.bytes, using: &random)
        case 2: return cut(file, using: &random)
        case 3: return spliced(file, using: &random)
        case 4: return textFile(using: &random)
        case 5: return notToCopy(using: &random)
        case 6: return withSecrets(file, using: &random)
        case 7: return olderPackets(using: &random)
        default: return file.bytes
        }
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

    /// One to eight bits flipped anywhere.
    static func flipped(_ bytes: [UInt8], using random: inout SeededGenerator) -> [UInt8] {
        var bytes = bytes
        for _ in 0 ..< 1 + random.below(8) {
            bytes[random.below(bytes.count)] ^= 1 << UInt8(random.below(8))
        }
        return bytes
    }

    /// The file cut anywhere, or at a block boundary, or a few bytes either side of one.
    static func cut(_ file: MappedFile, using random: inout SeededGenerator) -> [UInt8] {
        guard random.chance(50) else { return Array(file.bytes.prefix(random.below(file.bytes.count))) }
        let boundary = file.boundaries[random.below(file.boundaries.count)] + random.below(9) - 4
        return Array(file.bytes.prefix(max(boundary, 0)))
    }

    /// A block of another file of the same byte order put in at a boundary, or a block repeated or taken out.
    static func spliced(_ file: MappedFile, using random: inout SeededGenerator) -> [UInt8] {
        var bytes = file.bytes
        let boundary = file.boundaries[1 + random.below(file.boundaries.count - 1)]
        switch random.below(3) {
        case 0:
            let others = BaseFile.all.filter { $0.order == file.order }
            let donor = others[random.below(others.count)]
            let span = donor.spans[random.below(donor.spans.count)]
            bytes.insert(contentsOf: donor.bytes[span.start ..< span.start + span.length], at: boundary)
        case 1:
            let span = file.spans[random.below(file.spans.count)]
            bytes.insert(contentsOf: file.bytes[span.start ..< span.start + span.length], at: boundary)
        default:
            let span = file.spans[1 + random.below(file.spans.count - 1)]
            bytes.removeSubrange(span.start ..< span.start + span.length)
        }
        return bytes
    }

    /// A new file of packets whose comments and names are text at and around the 4,096-byte limit.
    static func textFile(using random: inout SeededGenerator) -> [UInt8] {
        let order = PcapngByteOrder.allCases[random.below(2)]
        func value(_ random: inout SeededGenerator) -> [UInt8] {
            BaseFile.text(4090 + random.below(11), kind: random.below(5))
        }
        var bytes = Raw.sectionHeader(order, options: Raw.option(4, value(&random), order))
            + Raw.interface(order, options: Raw.option(2, value(&random), order))
        for index in 0 ..< 1 + random.below(3) {
            let comments = (0 ..< 1 + random.below(4)).flatMap { _ in Raw.option(1, value(&random), order) }
            bytes += Raw.packet(order, timestamp: UInt64(index), data: [UInt8(index)], options: comments)
        }
        return random.chance(20) ? flipped(bytes, using: &random) : bytes
    }

    /// A new file of custom options and blocks, some of which say not to copy them.
    static func notToCopy(using random: inout SeededGenerator) -> [UInt8] {
        let order = PcapngByteOrder.allCases[random.below(2)]
        let codes: [UInt16] = [2988, 2989, 19372, 19373]
        func options(_ random: inout SeededGenerator) -> [UInt8] {
            (0 ..< random.below(4)).flatMap { _ in
                Raw.option(
                    codes[random.below(4)],
                    Raw.u32(32473, order) + [UInt8](repeating: 0x41, count: random.below(9)),
                    order
                )
            }
        }
        var bytes = Raw.sectionHeader(order, options: options(&random)) + Raw.interface(
            order,
            options: options(&random)
        )
        for _ in 0 ..< 1 + random.below(4) {
            if random.chance(40) {
                let type = random.chance(50) ? BlockType.customCopyable : BlockType.customNotCopyable
                bytes += Raw.block(
                    type,
                    Raw.u32(32473, order) + [UInt8](repeating: 0x42, count: 4 * random.below(3)),
                    order
                )
            } else {
                bytes += Raw.packet(order, data: [1, 2], options: options(&random))
            }
        }
        return bytes
    }

    /// The file with secrets blocks put in at boundaries.
    static func withSecrets(_ file: MappedFile, using random: inout SeededGenerator) -> [UInt8] {
        var bytes = file.bytes
        for _ in 0 ..< 1 + random.below(3) {
            let body = (0 ..< 4 * random.below(200)).map { _ in UInt8(truncatingIfNeeded: random.next()) }
            let boundary = file.boundaries[1 + random.below(file.boundaries.count - 1)]
            bytes.insert(
                contentsOf: Raw.block(BlockType.decryptionSecrets, body, file.order),
                at: min(boundary, bytes.count)
            )
        }
        return bytes
    }

    /// What reading one input gave, and what was wrong, if anything.
    struct Trial {
        var outcome: String
        var problem: String?
        var reachedPacket = false
        var compared = false
    }

    static func trial(seed: UInt64) -> Trial {
        let bytes = input(seed: seed)
        var read = ReadOutcome()
        let took = processorTime {
            read = readAll(bytes, keeping: Fixture.keptTypes.union([BlockType.decryptionSecrets, 0x8000_0001]))
        }
        var problems: [String] = []
        if took > readingBudget {
            problems.append("took \(took)")
        }
        if read.offset > bytes.count || (read.report.stop?.offset ?? 0) > bytes.count {
            problems.append("an offset past the end")
        }
        if read.report.stop?.reason != read.error {
            problems.append("the report does not say why reading stopped")
        }
        if read.blocks.contains(where: Self.isKeptReserved) {
            problems.append("a block the writer may not write was kept")
        }
        if Self.report(of: read.blocks) != Self.counts(of: read.report) {
            problems.append("the report's counts are not the blocks returned")
        }
        // Whatever the reader accepted, the writer writes back, and it reads back the same, less what a rewrite
        // leaves out.
        let rewritable = Fixture.rewritable(read.blocks)
        var compared = false
        if !rewritable.isEmpty {
            do {
                let again = try readAll(
                    PcapngWriter.bytes(of: rewritable),
                    keeping: Fixture.keptTypes.union([0x8000_0001])
                )
                compared = true
                if again.error != nil || again.blocks != rewritable {
                    problems.append("read differently once written again")
                }
            } catch {
                problems.append("the writer refused what the reader accepted: \(error)")
            }
        }
        let reachedPacket = read.blocks.contains {
            if case .packet = $0 {
                true
            } else {
                false
            }
        }
        return Trial(
            outcome: read.error.map { "\($0)" } ?? "read",
            problem: problems.isEmpty ? nil : "seed \(seed): " + problems.joined(separator: ", "),
            reachedPacket: reachedPacket,
            compared: compared
        )
    }

    /// The report's counts, without where it stopped.
    static func counts(of report: PcapngReadReport) -> PcapngReadReport {
        var counts = PcapngReadReport()
        counts.skipped = report.skipped
        counts.unreadableSections = report.unreadableSections
        counts.unreadableSectionBytes = report.unreadableSectionBytes
        return counts
    }

    /// The counts a report should hold for these returned blocks: each skipped block by its kind, each section header
    /// of another version, and the bytes of every block returned from such a section.
    static func report(of blocks: [PcapngBlock]) -> PcapngReadReport {
        var report = PcapngReadReport()
        for case let .other(other) in blocks {
            switch other.content {
            case .skipped:
                report.skipped.count(other.blockType)
            case let .inUnreadableSection(bodyLength):
                report.unreadableSectionBytes += bodyLength + BlockType.minimumBytes
                if other.blockType == BlockType.sectionHeader {
                    report.unreadableSections += 1
                }
            case .kept:
                break
            }
        }
        return report
    }

    static func isKeptReserved(_ block: PcapngBlock) -> Bool {
        guard case let .other(other) = block, case .kept = other.content else { return false }
        return BlockType.isReservedForWriting(other.blockType)
    }

    @Test func `every input is refused or read quickly, reaches deep, and what is read writes back the same`() {
        let trials = Self.seeds.map(Self.trial)
        let problems = trials.compactMap(\.problem)
        let outcomes = Dictionary(trials.map { ($0.outcome, 1) }, uniquingKeysWith: +)
        let reachedPacket = Double(trials.count { $0.reachedPacket }) / Double(trials.count)
        let compared = Double(trials.count { $0.compared }) / Double(trials.count)
        print("Random hostile input: \(trials.count) inputs, seeds \(Self.seeds)")
        print("Reached a packet: \(reachedPacket); compared after a rewrite: \(compared)")
        print("Outcomes: \(outcomes.sorted { $0.key < $1.key })")

        #expect(problems.isEmpty, "\(problems.prefix(5))")
        #expect(reachedPacket >= Self.reachedPacketFloor, "too few inputs reached a packet")
        #expect(compared >= Self.comparedFloor, "too few inputs were compared after a rewrite")
        // The inputs reach the reader's refusals and the files it accepts.
        let reached: [String] = [
            "read", "truncated", "blockTooShort", "lengthNotMultipleOfFour", "lengthPastEnd", "lengthsDisagree",
            "packetPastBlock", "optionOverrunsBlock", "badOptionLength", "unknownInterface", "unreadableSection",
            "bytesAfterPacket",
        ]
        for expected in reached {
            #expect(outcomes[expected, default: 0] > 0, "no input was \(expected)")
        }
    }
}

// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The blocks in which the capture tool describes programs, read where sitting 1 found the lab's process numbers and
/// name in them. This and `OwnLabels` are the tally's second way of naming a packet's program.
///
/// Observed in sitting 1, on one Mac with macOS 27.2.1, and not published anywhere this spike may use:
///
/// - the blocks are of type 0x80000001, and a body starts with the process number, in the section's byte order;
/// - the lab's name starts at offset 8.
///
/// Supposed, and counted here so that a run can bear it out or not (**Verify**): every program's name starts there, as
/// what follows the number is an option list as the pcapng draft lays one out, with the name as its first value. That
/// fits the lengths sitting 1 counted. For names of 4, 6 and 14 letters the bodies were 16, 20 and 28 bytes long, and
/// 20 bytes longer in a second block. Where a body does not read so, the name is taken to end at its first zero byte.
///
/// The bytes are untrusted. A name is compared with four fixed ones and counted, and is in no report.
struct OwnPrograms {
    /// A block's program, as far as it is needed.
    struct Described: Equatable {
        /// 0 when the block names no program here: it has no number, a negative one, or 0, the system's own process.
        var process: UInt32
        var program: KnownProgram
        var bodyBytes: UInt32

        /// The program as the comparison takes it; nil without a number.
        var label: TapHeader.Program? {
            process == 0 ? nil : TapHeader.Program(process: process, isLabName: program == .lab)
        }
    }

    /// What a number in a packet's option leads to.
    enum Lookup: Equatable {
        case block(Described)
        /// The block has come, and there was no room for it.
        case notHeld
        /// No such block has come in this section.
        case past
    }

    /// The type of the blocks, and the codes of the two options that lead to them (`OwnLabels`), as sitting 1 counted
    /// them.
    static let blockType: UInt32 = 0x8000_0001
    static let firstOption: UInt16 = 0x8001
    static let secondOption: UInt16 = 0x8003

    /// The most blocks held of one section. No run of sitting 1 had more than 92.
    static let limit = 4096
    /// The most different numbers and names counted, and how much of a name is looked at.
    static let numberLimit = 4096
    static let spellingLimit = 512
    static let nameBytes = 64
    /// The most options of a body followed.
    static let bodyOptionLimit = 16

    private static let numberBytes = 4
    private static let nameOffset = 8

    private var described: [Described] = []
    /// The blocks of the section so far, held or not: the number the next one has.
    private(set) var passed: UInt64 = 0
    private var record = OwnBlocksRecord()
    private var programs: [KnownProgram: UInt64] = [:]
    private var numbers: Set<UInt32> = []
    private var spellings: Set<ArraySlice<UInt8>> = []

    /// Counts from the start again, as a section header was read.
    mutating func startSection() {
        described.removeAll(keepingCapacity: true)
        passed = 0
    }

    /// Reads the next block of the type.
    mutating func add(_ body: PcapngBytes, _ order: PcapngByteOrder) {
        passed += 1
        record.blocks += 1
        guard described.count < Self.limit else {
            record.notHeld += 1
            return
        }
        // At most so much of a body is looked at: a name, and options for which there is no reason to be longer.
        let window = ByteWindow(body.untrusted.prefix(LocalBlocks.headBytes))
        let program = readName(window, order, isWhole: body.count <= LocalBlocks.headBytes)
        programs[program, default: 0] += 1
        var process: UInt32 = 0
        if let number = window.number(0, Self.numberBytes, order).map(UInt32.init(truncatingIfNeeded:)) {
            // 0 is the system's own process, never one of the lab's, and here it stands for none. No process has a
            // negative number.
            process = Int32(bitPattern: number) > 0 ? number : 0
            record.noNumber += process == 0 ? 1 : 0
        } else {
            record.tooShort += 1
        }
        if process != 0, numbers.count < Self.numberLimit {
            numbers.insert(process)
        }
        described.append(Described(process: process, program: program, bodyBytes: UInt32(clamping: body.count)))
    }

    /// The block with this number, the section's first having 0. The number is untrusted: it is compared with how many
    /// blocks there are before it is used.
    func lookUp(_ number: UInt32) -> Lookup {
        guard UInt64(number) < passed else {
            return .past
        }
        let index = Int(number)
        return described.indices.contains(index) ? .block(described[index]) : .notHeld
    }

    /// The report's record.
    var counted: OwnBlocksRecord {
        var record = record
        record.differentNumbers = UInt64(numbers.count)
        record.spellings = UInt64(spellings.count)
        record.programs = KnownProgram.allCases.compactMap { program in
            programs[program].map { OwnProgramRecord(program: program, blocks: $0) }
        }
        return record
    }

    /// Which of the known names the block has, counting its options and its name on the way.
    private mutating func readName(_ body: ByteWindow, _ order: PcapngByteOrder, isWhole: Bool) -> KnownProgram {
        var name = body.bytes(from: Self.nameOffset, length: Self.nameBytes)
        if isWhole, let options = Self.options(in: body, order), let first = options.first {
            record.listed += 1
            for option in options {
                CodeTable.count(UInt64(option.code), length: option.length, in: &record.bodyOptions)
            }
            name = name.prefix(first.length)
        }
        name = name.prefix { $0 != 0 }
        if !name.isEmpty, spellings.count < Self.spellingLimit {
            spellings.insert(ArraySlice(Array(name)))
        }
        return KnownProgram(name)
    }

    /// The codes and lengths of the list after the number, when all of the body reads as one: each option's code and
    /// length, its value filled up to four bytes, and at the end a code and a length of 0 or nothing.
    private static func options(in body: ByteWindow, _ order: PcapngByteOrder) -> [(code: UInt16, length: Int)]? {
        var options: [(code: UInt16, length: Int)] = []
        var offset = numberBytes
        while offset < body.count {
            guard let code = body.number(offset, 2, order), let length = body.number(offset + 2, 2, order) else {
                return nil
            }
            offset += 4
            guard code != 0 else {
                return length == 0 && offset == body.count ? options : nil
            }
            guard options.count < bodyOptionLimit else {
                return nil
            }
            // At most 65,535, so nothing here can overflow.
            offset += (Int(length) + 3) / 4 * 4
            guard offset <= body.count else {
                return nil
            }
            options.append((UInt16(truncatingIfNeeded: code), Int(length)))
        }
        return options
    }
}

/// The programs a report may tell apart: the four the sittings' notes may name, and any other.
enum KnownProgram: String, ReportEnum {
    /// The lab, and its copies.
    case lab
    case curl, networkQuality
    /// The system's resolver.
    case nameService
    case another
    /// The block has no name.
    case notNamed

    private static let names: [(String, KnownProgram)] = [
        (Fixed.labName, .lab), ("curl", .curl), ("networkQuality", .networkQuality), ("mDNSResponder", .nameService),
    ]

    init(_ name: ArraySlice<UInt8>) {
        self = name.isEmpty ? .notNamed : Self.names.first { name.elementsEqual($0.0.utf8) }?.1 ?? .another
    }
}

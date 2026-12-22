// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The options in the packets' blocks, held by flow until the truth says which flows are the lab's.
///
/// A capture tool that names programs in a way of its own has to say in each packet which program it means. No source
/// this spike may use says how, so it is observed. An option of four bytes that the pcapng draft does not define is
/// tried as two things:
///
/// - the process number itself;
/// - the position of a block that describes the program. That is how the draft has a packet name its interface: by a
///   32-bit number, the position of the interface's block among those of its kind in the section, the first being 0.
///   Here a position is counted in each of the ways of `BlockCounting`, from 0 and from 1.
///
/// The report says how often each led to a process number of the lab's, and never a value.
struct PacketOptions {
    /// One option of a packet: its code, its length, and its four bytes as a number if it is one to try.
    struct Option: Equatable {
        var code: UInt16
        var bytes: UInt16
        var number: UInt32?
    }

    private struct Key: Hashable {
        /// The flow's number in the flow table, and the section, whose blocks are counted on their own.
        var flow: UInt32
        var section: UInt32
        var code: UInt16
        var bytes: UInt16
    }

    /// A number an option had, and how often; none yet when that is 0. A run counts at most `TallyOptions.mostPackets`
    /// packets, each with at most `PcapngLimits.optionsPerBlock` options: 32 bits are enough.
    private struct Number {
        var value: UInt32 = 0
        var times: UInt32 = 0
    }

    /// How often an option came in one flow, and with which numbers. The packets of one end of a connection should
    /// all name one program, so four different numbers are kept, and options with others are counted.
    private struct Counts {
        var total: UInt64 = 0
        var numbers = InlineArray<4, Number>(repeating: Number())
        var others: UInt64 = 0

        mutating func count(_ option: Option) {
            total += 1
            guard let value = option.number else {
                return
            }
            for index in numbers.indices where numbers[index].times == 0 || numbers[index].value == value {
                numbers[index].value = value
                numbers[index].times &+= 1
                return
            }
            others += 1
        }
    }

    /// The most entries held: one for each option of each flow.
    static let limit = 12288
    static let entryBytes = MemoryLayout<Key>.stride + MemoryLayout<Counts>.stride
    /// The most rows reported.
    static let rowLimit = 64

    private var entries: [Key: Counts] = [:]
    private var notHeld: UInt64 = 0

    init() {
        // Made at its full size, so that it never grows by holding an old and a new copy at once.
        entries.reserveCapacity(Self.limit)
    }

    mutating func add(_ packet: PcapngPacket, _ order: PcapngByteOrder, flow: UInt32, section: UInt32) {
        for option in Self.options(of: packet, order) {
            let key = Key(flow: flow, section: section, code: option.code, bytes: option.bytes)
            guard entries.count < Self.limit || entries[key] != nil else {
                notHeld += 1
                continue
            }
            entries[key, default: Counts()].count(option)
        }
    }

    /// The options of a packet's block. The codes of those the draft defines are in its sections 3.5 and 4.3.
    static func options(of packet: PcapngPacket, _ order: PcapngByteOrder) -> [Option] {
        func option(_ code: UInt16, _ bytes: Int) -> Option {
            Option(code: code, bytes: UInt16(clamping: bytes))
        }
        var options = packet.comments.map { option(1, $0.bytes.count) }
        options += packet.flags == nil ? [] : [option(2, 4)]
        options += packet.hashes.map { option(3, 1 + $0.value.count) }
        options += packet.dropCount == nil ? [] : [option(4, 8)]
        options += packet.packetID == nil ? [] : [option(5, 8)]
        options += packet.queue == nil ? [] : [option(6, 4)]
        options += packet.verdicts.map { option(7, 1 + $0.value.count) }
        options += packet.processes.map { _ in option(8, 8) }
        options += packet.custom.map { custom in
            switch custom.value {
            case let .text(text): option(custom.isCopyable ? 2988 : 19372, 4 + text.bytes.count)
            case let .binary(bytes): option(custom.isCopyable ? 2989 : 19373, 4 + bytes.count)
            }
        }
        options += packet.others.map { other in
            var found = option(other.code, other.value.count)
            if other.value.count == 4, let number = ByteWindow(other.value.untrusted).number(0, 4, order) {
                found.number = UInt32(truncatingIfNeeded: number)
            }
            return found
        }
        return options
    }

    /// The report's record: the options of the packets on the connections the truth lists.
    func record(_ truth: TruthIndex, _ table: FlowTable, _ blocks: LocalBlocks) -> LabOptionsRecord {
        var owned = [(flow: FlowKey, owner: TruthIndex.Owner)?](repeating: nil, count: table.flows.count)
        for (flow, facts) in table.flows where owned.indices.contains(Int(facts.number)) {
            owned[Int(facts.number)] = truth.owner(of: flow).map { (flow, $0.owner) }
        }
        let positions = blocks.labPositions(truth)
        var record = LabOptionsRecord(notHeld: notHeld)
        for (key, counts) in entries {
            guard owned.indices.contains(Int(key.flow)), let (flow, owner) = owned[Int(key.flow)] else {
                continue
            }
            guard let row = record.row(for: key.code, key.bytes) else {
                record.pastLimit += counts.total
                continue
            }
            record.options[row].count += counts.total
            record.options[row].numbersNotTried += counts.others
            for index in counts.numbers.indices where counts.numbers[index].times > 0 {
                let number = counts.numbers[index]
                record.options[row].ofLab += truth.isOfLab(number.value) ? UInt64(number.times) : 0
                record.options[row].ofOwner += truth.isRight(number.value, for: flow, owner: owner)
                    ? UInt64(number.times) : 0
                record.options[row].tryPositions { counting, first in
                    guard number.value >= first else {
                        return (0, 0)
                    }
                    let place = LocalBlocks.Position(
                        section: key.section, counting: counting, place: number.value - first
                    )
                    let processes = positions[place] ?? []
                    let isRight = processes.contains { truth.isRight($0, for: flow, owner: owner) }
                    return (processes.isEmpty ? 0 : UInt64(number.times), isRight ? UInt64(number.times) : 0)
                }
            }
        }
        record.options.sort { ($0.count, $1.code, $1.bytes) > ($1.count, $0.code, $0.bytes) }
        return record
    }
}

private extension LabOptionsRecord {
    /// The row of an option's code and length, made if there is room for it.
    mutating func row(for code: UInt16, _ bytes: UInt16) -> Int? {
        if let row = options.firstIndex(where: { $0.code == UInt64(code) && $0.bytes == UInt64(bytes) }) {
            return row
        }
        guard options.count < PacketOptions.rowLimit else {
            return nil
        }
        options.append(LabOptionRecord(code: UInt64(code), bytes: UInt64(bytes)))
        return options.count - 1
    }
}

private extension LabOptionRecord {
    /// Adds to each way of counting blocks what `find` gives for it: how often it led to a block of the lab's, and to
    /// one of the packet's own process.
    mutating func tryPositions(_ find: (BlockCounting, UInt32) -> (ofLab: UInt64, ofOwner: UInt64)) {
        if positions.isEmpty {
            positions = BlockCounting.allCases.flatMap { counting in
                [0, 1].map { LabPositionRecord(counting: counting, firstIs: $0) }
            }
        }
        for index in positions.indices {
            let found = find(positions[index].counting, UInt32(clamping: positions[index].firstIs))
            positions[index].ofLab += found.ofLab
            positions[index].ofOwner += found.ofOwner
        }
    }
}

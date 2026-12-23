// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// The tally's second way of naming a packet's program: an option of the packet's has the number of a block that
/// describes the program (`OwnPrograms`).
///
/// Observed in sitting 1, on one Mac with macOS 27.2.1: the option of code 0x8001 has four bytes, the place of a block
/// among those of its type in the section, counted from 0, and that block had the process number of the packet's own
/// program for all but 6 or 7 of the lab's packets that had the option. On as many packets an option of code 0x8003 led
/// to the lab's program in the same way. Why a packet has the second one is not known.
///
/// A number is followed only to a block that has come before the packet, as a recorder would have to. All of it is
/// counted apart from the first way, the published descriptions (`LabelSource.published`), whose figures it leaves as
/// they are.
struct OwnLabels {
    /// What one packet's options led to.
    struct Reading {
        var first: OwnPrograms.Described?
        var second: OwnPrograms.Described?

        /// The program each of the sources names.
        var programs: [(source: LabelSource, program: TapHeader.Program)] {
            let together = second?.label ?? first?.label
            return [(LabelSource.ownFirst, first?.label), (.ownSecond, second?.label), (.ownTogether, together)]
                .compactMap { source, program in program.map { (source, $0) } }
        }
    }

    private struct Awaited: Hashable {
        var option: OwnOption
        var number: UInt64
    }

    /// The most lengths of blocks told apart, and the most numbers of blocks not yet there that are remembered.
    static let leadLimit = 24
    static let awaitedLimit = 64

    private(set) var programs = OwnPrograms()
    private var options = OwnOption.allCases.map { OwnOptionRecord(option: $0) }
    private var awaited: [Awaited: UInt64] = [:]
    private var ways = WaysRecord()
    private var same: UInt64 = 0
    private var differing: UInt64 = 0

    /// Forgets the section's blocks, as a new one starts.
    mutating func startSection() {
        programs.startSection()
        awaited.removeAll(keepingCapacity: true)
    }

    /// Takes a block of the capture tool's own, if it is of the type that describes a program.
    mutating func add(_ type: UInt32, _ body: PcapngBytes, _ order: PcapngByteOrder) {
        guard type == OwnPrograms.blockType else {
            return
        }
        for index in options.indices {
            let one = Awaited(option: options[index].option, number: programs.passed)
            options[index].foundLater += awaited.removeValue(forKey: one) ?? 0
        }
        programs.add(body, order)
    }

    /// Reads a packet's two options and counts what they lead to.
    mutating func read(_ packet: PcapngPacket, _ order: PcapngByteOrder) -> Reading {
        let reading = Reading(
            first: follow(.first, of: packet, order), second: follow(.second, of: packet, order)
        )
        if let first = reading.first?.label, let second = reading.second?.label {
            same += first.process == second.process ? 1 : 0
            differing += first.process == second.process ? 0 : 1
        }
        return reading
    }

    /// Counts whether the first option's program is the one the first way names, `published`.
    mutating func compare(_ reading: Reading, with published: PacketLabels) {
        let published = published.entries.first { $0.source != .tapEffective }?.program.process
        switch (published, reading.first?.label?.process) {
        case let (one?, two?):
            ways.agree += one == two ? 1 : 0
            ways.disagree += one == two ? 0 : 1
        case (.some, nil): ways.publishedOnly += 1
        case (nil, .some): ways.ownOnly += 1
        case (nil, nil): ways.neither += 1
        }
    }

    /// The report's record, without what comes of comparing it with the truth.
    var counted: OwnLabelsRecord {
        OwnLabelsRecord(
            blocks: programs.counted, options: options, ways: ways, bothOptionsSame: same, bothOptionsDiffer: differing
        )
    }

    /// The block the packet's option leads to; nil when it has none, or when it leads to no block with a number.
    private mutating func follow(
        _ option: OwnOption, of packet: PcapngPacket, _ order: PcapngByteOrder
    ) -> OwnPrograms.Described? {
        let found = packet.others.lazy.filter { $0.code == option.code }
        guard let value = found.first?.value, let index = options.firstIndex(where: { $0.option == option }) else {
            return nil
        }
        options[index].carried += 1
        options[index].repeated += UInt64(found.count - 1)
        guard value.count == 4, let number = ByteWindow(value.untrusted).number(0, 4, order) else {
            options[index].badLength += 1
            return nil
        }
        switch programs.lookUp(UInt32(truncatingIfNeeded: number)) {
        case .past:
            options[index].past += 1
            let one = Awaited(option: option, number: number)
            if awaited.count < Self.awaitedLimit || awaited[one] != nil {
                awaited[one, default: 0] += 1
            }
            return nil
        case .notHeld:
            options[index].notHeld += 1
            return nil
        case let .block(described):
            guard described.process != 0 else {
                options[index].noNumber += 1
                return nil
            }
            options[index].named += 1
            options[index].countLead(to: described.bodyBytes)
            return described
        }
    }
}

/// The two options of a packet that lead to a program's block.
enum OwnOption: String, ReportEnum {
    /// Code 0x8001, on nearly every packet of the lab's connections in sitting 1, and code 0x8003, on few.
    case first, second

    var code: UInt16 {
        self == .first ? OwnPrograms.firstOption : OwnPrograms.secondOption
    }
}

private extension OwnOptionRecord {
    /// Counts a packet that led to a block with a body of so many bytes.
    mutating func countLead(to bodyBytes: UInt32) {
        if let index = leads.firstIndex(where: { $0.bodyBytes == UInt64(bodyBytes) }) {
            leads[index].packets += 1
        } else if leads.count < OwnLabels.leadLimit {
            leads.append(OwnLeadRecord(bodyBytes: UInt64(bodyBytes), packets: 1))
        } else {
            leadsPastLimit += 1
        }
    }
}

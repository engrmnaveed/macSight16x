// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// Where a packet's program was read from, in two ways that a report keeps apart.
enum LabelSource: String, ReportEnum {
    /// The tap header's process, and the process it calls effective: the one the traffic is carried for.
    case tapProgram, tapEffective
    /// The pcapng draft's own option for a process and thread (`epb_processid_threadid`).
    case standardOption
    /// The capture tool's own blocks, by the first of the two options that lead to them, by the second, and by the
    /// second where it names a program and otherwise the first (`OwnLabels`).
    case ownFirst, ownSecond, ownTogether

    /// The first way: the sources that have a published description (README, "Sources").
    static let published: [LabelSource] = [.tapProgram, .tapEffective, .standardOption]
    /// The second way: what sitting 1 observed.
    static let own: [LabelSource] = [.ownFirst, .ownSecond, .ownTogether]

    /// The source's place in a flow's list of counts.
    var column: Int {
        switch self {
        case .tapProgram: 0
        case .tapEffective: 1
        case .standardOption: 2
        case .ownFirst: 3
        case .ownSecond: 4
        case .ownTogether: 5
        }
    }
}

/// What one packet says about its program, one entry for each source that names one.
struct PacketLabels {
    private(set) var entries: [(source: LabelSource, program: TapHeader.Program)] = []

    mutating func add(_ source: LabelSource, _ program: TapHeader.Program) {
        // Process 0 is "not known", and so is a negative number, which no process has.
        guard Int32(bitPattern: program.process) > 0 else {
            return
        }
        entries.append((source, program))
    }
}

/// How often each program was named by one source in one flow. The first two different programs are told apart, which
/// is one more than a right label needs; packets that name a third are counted together. A run counts at most
/// `TallyOptions.mostPackets`, so 32 bits are enough for each count.
struct LabelCounts {
    private var first: UInt32 = 0
    private var second: UInt32 = 0
    private var firstCount: UInt32 = 0
    private var secondCount: UInt32 = 0
    private var otherCount: UInt32 = 0
    private(set) var labNamed: UInt32 = 0

    mutating func count(_ program: TapHeader.Program) {
        if first == 0 || first == program.process {
            first = program.process
            firstCount &+= 1
        } else if second == 0 || second == program.process {
            second = program.process
            secondCount &+= 1
        } else {
            otherCount &+= 1
        }
        labNamed &+= program.isLabName ? 1 : 0
    }

    var total: UInt64 {
        UInt64(firstCount) + UInt64(secondCount) + UInt64(otherCount)
    }

    /// The packets that named one of `processes`.
    func naming(_ isWanted: (UInt32) -> Bool) -> UInt64 {
        (firstCount > 0 && isWanted(first) ? UInt64(firstCount) : 0)
            + (secondCount > 0 && isWanted(second) ? UInt64(secondCount) : 0)
    }
}

// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// What the second way of naming a packet's program gave (`OwnLabels`), with what is needed to judge it. Nothing here
/// is added to the figures of the first way.
struct OwnLabelsRecord: ReportRecord {
    var blocks = OwnBlocksRecord()
    /// One for each of the two options, over every packet of the run.
    var options: [OwnOptionRecord] = []
    var ways = WaysRecord()
    /// Packets on which both options name a program: the same one, or two.
    var bothOptionsSame: UInt64 = 0
    var bothOptionsDiffer: UInt64 = 0
    /// The groups whose connections the truth lists, against the truth.
    var groups: [OwnGroupRecord] = []
    /// `networkQuality`'s connections, which only their label tells, one row for each direction.
    var load: [OwnFlowsRecord] = []
    var others = OwnOthersRecord()
}

/// The blocks that describe programs.
struct OwnBlocksRecord: ReportRecord {
    var blocks: UInt64 = 0
    /// Blocks past `OwnPrograms.limit` in their section. They are counted and not looked into.
    var notHeld: UInt64 = 0
    /// Blocks with no room for a process number, and those whose number is negative or 0. As 0 is the system's own
    /// process, `noNumber` may be above 0 with nothing wrong.
    var tooShort: UInt64 = 0
    var noNumber: UInt64 = 0
    /// Blocks that hold, after the number, one option list and nothing else: the form that is supposed.
    var listed: UInt64 = 0
    /// Different process numbers, and different names, up to `OwnPrograms.numberLimit` and `spellingLimit`.
    var differentNumbers: UInt64 = 0
    var spellings: UInt64 = 0
    var programs: [OwnProgramRecord] = []
    /// The codes and lengths in those lists. The codes past the list's limit are not told.
    var bodyOptions: [CodeRecord] = []
}

/// How many of the blocks have one of the known names.
struct OwnProgramRecord: ReportRecord {
    var program: KnownProgram
    var blocks: UInt64
}

/// What one of the two options led to. `carried` is the sum of `badLength`, `past`, `notHeld`, `noNumber` and `named`.
struct OwnOptionRecord: ReportRecord {
    var option: OwnOption
    /// Packets with the option, and those further options of its code that were not read.
    var carried: UInt64 = 0
    var repeated: UInt64 = 0
    /// It is not four bytes long.
    var badLength: UInt64 = 0
    /// Its number is that of no block that had come. Of these, those whose block came later in the section: as long as
    /// `past` is not more than a few different numbers (`OwnLabels.awaitedLimit`), all of them.
    var past: UInt64 = 0
    var foundLater: UInt64 = 0
    /// Its block was not held, or is one of `OwnBlocksRecord`'s `tooShort` and `noNumber`.
    var notHeld: UInt64 = 0
    var noNumber: UInt64 = 0
    /// It names a program.
    var named: UInt64 = 0
    /// The lengths of the blocks it led to, for the packets it names a program for.
    var leads: [OwnLeadRecord] = []
    var leadsPastLimit: UInt64 = 0
}

struct OwnLeadRecord: ReportRecord {
    var bodyBytes: UInt64
    var packets: UInt64
}

/// Whether the two ways name one program for a packet: for the first way the tap header's process, or without one the
/// draft's option; for the second the first option's. Every packet counts once, but one with a malformed tap header.
struct WaysRecord: ReportRecord {
    var agree: UInt64 = 0
    var disagree: UInt64 = 0
    var publishedOnly: UInt64 = 0
    var ownOnly: UInt64 = 0
    var neither: UInt64 = 0
}

/// One group of the lab's traffic by the second way.
struct OwnGroupRecord: ReportRecord {
    var group: TrafficGroup
    /// Packets that open a TCP connection, or answer the opening, for which the first option names no program.
    var openingsNotNamed: UInt64 = 0
    /// As a group's `labels` in the first way, with the sources of `LabelSource.own`.
    var labels: [GroupLabelRecord] = []
}

/// The flows of one direction that the second way gives to `networkQuality`. That label is what finds them, so it
/// cannot be checked.
struct OwnFlowsRecord: ReportRecord {
    var direction: Direction
    var packets: UInt64 = 0
    var bytes: UInt64 = 0
    /// TCP only, as in `GroupRecord`.
    var flows: UInt64 = 0
    var flowsWithMissingBytes: UInt64 = 0
    var missingBytes: UInt64 = 0
    var holesOpened: UInt64 = 0
}

/// The packets on connections the truth does not list that the second way ties to the lab, `load`'s left out.
struct OwnOthersRecord: ReportRecord {
    /// The first option names a process of the lab's.
    var labOnUnlisted: UInt64 = 0
    /// The second option names one: what a system service carries for the lab. Those to or from port 53 are counted
    /// again on their own.
    var carriedForLab: UInt64 = 0
    var carriedForLabNameLookups: UInt64 = 0
    /// The first option names a program with the lab's name whose number is none of the lab's: another copy of it.
    var labNamedOtherNumber: UInt64 = 0
}

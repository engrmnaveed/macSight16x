// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// What the tally prints: counts of what a capture held, and how they compare with what the lab did. Numbers and
/// fixed cases only. The numbers of link types, block types and option codes are the file format's, not anyone's.
struct TallyReport: ReportRecord {
    /// The version of this format. A reader refuses a report of another version. Version 2 added `ownLabels`; what
    /// version 1 had, sitting 1's reports, means the same in it.
    static let formatVersion: Int64 = 2

    var format = TallyReport.formatVersion
    var system = OSVersionRecord.current()
    var started = ClockReading()
    var ended = ClockReading()
    var ending = TallyEnding.streamEnded
    var truth = TruthOutcome.missing
    var usage = UsageRecord()
    var stream = StreamRecord()
    var links: [LinkRecord] = []
    var tap = TapRecord()
    var sources: [SourceRecord] = []
    var directions: [DirectionRecord] = []
    var localBlocks = LocalBlocksRecord()
    var labOptions = LabOptionsRecord()
    /// The second way of naming a packet's program. Every other field is of the first, or of neither.
    var ownLabels = OwnLabelsRecord()
    var groups: [GroupRecord] = []
    var others = OthersRecord()
    var sample: SampleRecord?
}

/// Why the tally stopped reading.
enum TallyEnding: String, ReportEnum {
    /// The capture ended and closed its end of the pipe.
    case streamEnded
    /// The lab's truth file appeared, and the few seconds given to the last packets passed.
    case labFinished
    case timeLimit, packetLimit
    /// The stream is not pcapng, or broke its rules (`StreamRecord` says how).
    case streamRefused
    case readFailed
}

enum TruthOutcome: String, ReportEnum {
    case read, missing, refused
}

/// What the stream was made of.
struct StreamRecord: ReportRecord {
    var bytes: UInt64 = 0
    var sections: UInt64 = 0
    var interfaces: UInt64 = 0
    var packets: UInt64 = 0
    var packetBytes: UInt64 = 0
    /// Packets the capture kept only a part of.
    var cutPackets: UInt64 = 0
    /// The most bytes any packet came with: with a snapshot length set, it shows whether that counts the tap header.
    var largestCapturedBytes: UInt64 = 0
    var packetsWithComments: UInt64 = 0
    var secretsDropped: UInt64 = 0
    /// Bytes read last that make no whole block: the stream stopped inside one, or reading stopped before its end.
    /// A capture that ended cleanly leaves 0.
    var bytesLeftOver: UInt64 = 0
    /// Every type of block met, up to the limit, and how many blocks were of types past it. Their lengths are given
    /// for the types for local use only (`LocalBlocksRecord`).
    var blockTypes: [CodeRecord] = []
    var blocksOfOtherTypes: UInt64 = 0
    /// Options the pcapng code does not read, by the kind of block they were in.
    var packetOptions: [CodeRecord] = []
    var interfaceOptions: [CodeRecord] = []
    var framingRefusal: BlockFramer.Refusal?
    /// The place of `PcapngReadError` in its list, counted from 1, when the reader refused a block.
    var readerRefusal: UInt64?
}

/// How often a block type or an option code of the file format came, and how long it was.
struct CodeRecord: ReportRecord {
    var code: UInt64
    var count: UInt64 = 0
    var smallestBytes: UInt64 = 0
    var largestBytes: UInt64 = 0
}

/// The packets of one kind of interface with one kind of link-layer header.
struct LinkRecord: ReportRecord {
    var interface: InterfaceKind
    /// The link type the file states, and the one inside the tap header when there is one.
    var linkType: UInt64
    var innerLinkType: UInt64?
    var packets: UInt64 = 0
    var bytes: UInt64 = 0
    var shapes: [ShapeRecord] = []
}

struct ShapeRecord: ReportRecord {
    var shape: PacketShape
    var packets: UInt64
}

/// The tap headers met.
struct TapRecord: ReportRecord {
    var versionOne: UInt64 = 0
    var versionTwo: UInt64 = 0
    var malformed: UInt64 = 0
    var smallestHeaderBytes: UInt64 = 0
    var largestHeaderBytes: UInt64 = 0
}

/// One source of labels of the first way (`LabelSource.published`), over every packet of the run.
struct SourceRecord: ReportRecord {
    var source: LabelSource
    /// Packets it named a program for.
    var labeled: UInt64 = 0
}

/// The capture tool's own blocks: those of the types the pcapng draft leaves for local use (`LocalBlocks`).
///
/// What is in them has no published description this spike may use, so the tally cannot say which program such a block
/// describes, or which packets it goes with. It says only where in them one of the lab's own process numbers, or its
/// program name, stands. A place that comes about as often as the lab has processes, and with as many different
/// numbers, is where the tool writes the process number. One that comes once is likely chance.
struct LocalBlocksRecord: ReportRecord {
    var blocks: UInt64 = 0
    /// Blocks there was no room to hold, and held blocks of which only the first `LocalBlocks.headBytes` were.
    var blocksNotHeld: UInt64 = 0
    var blocksCut: UInt64 = 0
    /// Blocks searched, and how many different numbers were looked for: none without a truth file.
    var blocksSearched: UInt64 = 0
    var labNumbers: UInt64 = 0
    var places: [LocalPlaceRecord] = []
    /// Finds at places past `LocalBlocks.placeLimit`.
    var matchesPastLimit: UInt64 = 0
}

/// One place at which a process number of the lab's, or its program name, stood in blocks of one type and length.
struct LocalPlaceRecord: ReportRecord {
    var blockType: UInt64
    /// How long the body is, without the block's type and lengths, and how far into it the number or name starts.
    var bodyBytes: UInt64
    var offset: UInt64
    var form: LocalPlaceForm
    /// How often one stood there, and how many different numbers did: 0 for the name.
    var count: UInt64
    var differentNumbers: UInt64
}

enum LocalPlaceForm: String, ReportEnum {
    /// A process number in the byte order of the capture's section, or in the other one.
    case numberInSectionOrder, numberInOtherOrder
    /// The lab's program name (`Fixed.labName`), whatever follows it.
    case labName
}

/// The options in the packets' blocks on the connections the truth lists, the draft's own among them
/// (`PacketOptions`).
struct LabOptionsRecord: ReportRecord {
    var options: [LabOptionRecord] = []
    /// Options of any followed flow for which there was no room, and options of the lab's packets with a code and
    /// length past `PacketOptions.rowLimit`.
    var notHeld: UInt64 = 0
    var pastLimit: UInt64 = 0
}

/// The options of one code and length.
struct LabOptionRecord: ReportRecord {
    var code: UInt64
    var bytes: UInt64
    var count: UInt64 = 0
    /// For an option of four bytes that the draft does not define: how often its number is itself a process number of
    /// the lab's, and how often the one that had this packet's end of the connection. With `ofOwner` near `count`, the
    /// tool writes the process number in the option.
    var ofLab: UInt64 = 0
    var ofOwner: UInt64 = 0
    /// For the same options: what the number leads to when it is read as the position of a block. The way of counting
    /// for which `ofOwner` is near `count` is the one the tool uses.
    var positions: [LabPositionRecord] = []
    /// Options not tried so: their flow had four other numbers already.
    var numbersNotTried: UInt64 = 0
}

/// One way of reading a number as the position of a block in its section.
struct LabPositionRecord: ReportRecord {
    var counting: BlockCounting
    /// The number the first block has: 0 or 1.
    var firstIs: UInt64
    /// How often the block at that position is for local use and holds a process number of the lab's, and how often
    /// it holds the one that had this packet's end of the connection.
    var ofLab: UInt64 = 0
    var ofOwner: UInt64 = 0
}

enum BlockCounting: String, ReportEnum {
    /// Among the section's blocks of the same type.
    case amongItsType
    /// Among all blocks of the section after its header. Blocks of decryption secrets are not counted: they are
    /// dropped before.
    case amongAll
}

/// Every TCP and UDP packet of the run that went one way, and how many of them any source of the first way named a
/// program for.
struct DirectionRecord: ReportRecord {
    var direction: Direction
    var transport: TransportName
    var packets: UInt64 = 0
    var labeled: UInt64 = 0
}

enum TransportName: String, ReportEnum {
    case tcp, udp

    init(_ transport: Transport) {
        self = transport == .tcp ? .tcp : .udp
    }
}

/// One group of the lab's traffic, against the truth.
struct GroupRecord: ReportRecord {
    var group: TrafficGroup
    /// Ends of connections the truth lists, those with a packet in the capture, and, for TCP, those whose opening
    /// packet is in it. All 0 for a group known by its process number only.
    var ends: UInt64 = 0
    var endsSeen: UInt64 = 0
    var openingsSeen: UInt64 = 0
    var packets: UInt64 = 0
    var bytes: UInt64 = 0
    /// TCP only.
    var flows: UInt64 = 0
    var flowsWithMissingBytes: UInt64 = 0
    var missingBytes: UInt64 = 0
    var holesOpened: UInt64 = 0
    var repeats: UInt64 = 0
    var restarts: UInt64 = 0
    var labels: [GroupLabelRecord] = []
}

/// What one source said of a group's packets that went one way.
struct GroupLabelRecord: ReportRecord {
    var source: LabelSource
    var direction: Direction
    var packets: UInt64 = 0
    /// Named the program the truth says, or another one. The rest were not named.
    var right: UInt64 = 0
    var wrong: UInt64 = 0
    /// Named with the lab's program name.
    var labNamed: UInt64 = 0
    /// Packets of connections in which some packet, either way, was named right and none wrong: these can be tied to
    /// their program through their connection.
    var tied: UInt64 = 0
}

/// The traffic the truth does not list. It is not looked into further.
struct OthersRecord: ReportRecord {
    var flows: UInt64 = 0
    var packets: UInt64 = 0
    /// The TCP among them: `networkQuality`'s connections are here when no label names it, with every other program's.
    var tcpFlows: UInt64 = 0
    var tcpBytes: UInt64 = 0
    var missingBytes: UInt64 = 0
    /// Packets one source ties to a process of the lab and another to another program: what a system service carries
    /// for the lab. Those packets to or from port 53 are counted again on their own.
    var carriedForLab: UInt64 = 0
    var carriedForLabNameLookups: UInt64 = 0
    /// Packets that the sources tie to a process of the lab only, on a connection the truth does not list.
    var namedLabOnly: UInt64 = 0
    /// Packets of flows past the table's limit, not compared with the truth.
    var packetsNotFollowed: UInt64 = 0
}

/// What happened to the sample file. The capture tool's own blocks and options are in none: all that they say, and
/// about which programs, is not known.
struct SampleRecord: ReportRecord {
    var outcome: SampleOutcome
    var packets: UInt64 = 0
    var bytes: UInt64 = 0
    /// Packets left out: not on a connection of the lab, or on one but named as another program's by the first way.
    var notOfLab: UInt64 = 0
    var namedOtherwise: UInt64 = 0
    /// Packets that did not fit in what is held in memory, or came after the first section.
    var notHeld: UInt64 = 0
}

enum SampleOutcome: String, ReportEnum {
    case written
    /// No packet was sure to be the lab's, so there is no file.
    case nothingToWrite
    /// Something was at the path already, or the file could not be made.
    case notWritten
    /// The writer refused a block, or the file would be over the limit: there is no file.
    case refused
}

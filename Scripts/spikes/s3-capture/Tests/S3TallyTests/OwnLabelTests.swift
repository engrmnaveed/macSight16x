// SPDX-License-Identifier: Apache-2.0

import S3Shared
@testable import S3Tally
import SightCapture
import Testing

/// What the tests of the second way share. Every byte is made up by the tests.
enum Own {
    static func report(_ blocks: [PcapngBlock], _ order: PcapngByteOrder = .littleEndian) -> TallyReport {
        World.report(Capture.bytes(blocks, order)).report
    }

    static func option(_ report: TallyReport, _ option: OwnOption) throws -> OwnOptionRecord {
        try #require(report.ownLabels.options.first { $0.option == option })
    }

    static func group(_ report: TallyReport, _ group: TrafficGroup) throws -> OwnGroupRecord {
        try #require(report.ownLabels.groups.first { $0.group == group })
    }

    /// A group's rows from one source, both directions added.
    static func labels(_ record: OwnGroupRecord, _ source: LabelSource) -> GroupLabelRecord {
        record.labels.filter { $0.source == source }
            .reduce(into: GroupLabelRecord(source: source, direction: .notStated)) {
                $0.packets += $1.packets
                $0.right += $1.right
                $0.wrong += $1.wrong
                $0.labNamed += $1.labNamed
                $0.tied += $1.tied
            }
    }

    /// One packet sent on the lab's page connection, with these options.
    static func packet(_ options: PcapngOption...) -> PcapngBlock {
        Capture.packet(
            Frames.ethernet(Frames.tcp(World.labEnd, World.page, sequence: 1)), sent: true, options: options
        )
    }

    /// The two options, with the number of a block.
    static func first(_ value: UInt32) -> PcapngOption {
        Capture.own(OwnPrograms.firstOption, value)
    }

    static func second(_ value: UInt32) -> PcapngOption {
        Capture.own(OwnPrograms.secondOption, value)
    }

    /// Another program with the lab's name.
    static let twin = Frames.Program(process: 1500, name: "s3-lab")

    /// The start of a capture with three blocks: 0 is the lab's, 1 a stranger's, 2 the twin's.
    static let start = [
        Capture.interface(.ethernet), Capture.ownBlock(World.lab), Capture.ownBlock(World.stranger),
        Capture.ownBlock(twin),
    ]
}

/// The second way of naming a packet's program, against the truth: the capture tool's own blocks and options, read
/// where sitting 1 found them.
struct OwnLabelTests {
    private static let all = World.ofLab + World.ofOthers

    @Test(arguments: [PcapngByteOrder.littleEndian, .bigEndian])
    func `every packet is named by the option and the block it leads to`(order: PcapngByteOrder) throws {
        let blocks = World.blocks(Self.all, .own, World.Numbering(counting: .amongItsType, firstIs: 0), order)
        let report = Own.report(blocks, order)
        let one = try Own.option(report, .first)
        #expect(one.carried == 13 && one.named == 13 && one.past == 0 && one.foundLater == 0)
        #expect(one.leads.map(\.packets).reduce(0, +) == 13 && one.leads.allSatisfy { $0.packets > 0 })

        let page = try Own.labels(Own.group(report, .pageSocket), .ownFirst)
        #expect(page.packets == 5 && page.right == 5 && page.wrong == 0 && page.tied == 5 && page.labNamed == 5)
        let child = try Own.labels(Own.group(report, .shortChild), .ownFirst)
        #expect(child.packets == 4 && child.right == 4 && child.wrong == 0 && child.tied == 4)
        #expect(try Own.group(report, .shortChild).openingsNotNamed == 0)

        // What a system service carries for the lab: the first option names the service, the second the lab.
        let two = try Own.option(report, .second)
        #expect(two.carried == 1 && two.named == 1)
        #expect(report.ownLabels.bothOptionsDiffer == 1 && report.ownLabels.bothOptionsSame == 0)
        #expect(report.ownLabels.others == OwnOthersRecord(carriedForLab: 1, carriedForLabNameLookups: 1))
    }

    @Test func `the second way is reported apart, and changes nothing of the first`() {
        let (plain, _) = World.report(World.capture(Self.all, .localBlocks))
        let (report, tally) = World.report(World.capture(Self.all, .own))
        #expect(report.sources.map(\.source) == LabelSource.published && report.sources.allSatisfy { $0.labeled == 0 })
        #expect(report.directions == plain.directions && report.others == plain.others)
        #expect(report.groups == plain.groups)
        #expect(report.groups.allSatisfy { $0.labels.allSatisfy { LabelSource.published.contains($0.source) } })
        #expect(report.ownLabels.groups.map(\.group) == [.pageSocket, .shortChild])
        #expect(report.ownLabels.groups.allSatisfy { $0.labels.allSatisfy { LabelSource.own.contains($0.source) } })
        #expect(tally.held?.sample(TruthIndex(World.truth)).record.packets == 9)
        // And without such blocks and options the second way has nothing to say.
        let own = plain.ownLabels
        #expect(own.blocks.blocks == 0 && own.options.allSatisfy { $0.carried == 0 } && own.ways.ownOnly == 0)
        #expect(own.groups.allSatisfy { $0.labels.allSatisfy { $0.right == 0 && $0.wrong == 0 && $0.tied == 0 } })
    }

    @Test func `each source has a place of its own in a flow's counts`() {
        #expect(LabelSource.published + LabelSource.own == LabelSource.allCases)
        let columns = LabelSource.allCases.map(\.column)
        #expect(columns == Array(columns.indices) && columns.count == Flow(number: 0).labels.count)
    }

    /// The case that 6 packets of sitting 1 look like: the first option leads to another program, the second to the
    /// lab, and the packets sent have neither.
    @Test func `where the two options differ, each is judged alone, and the second before the first`() throws {
        var seen = World.ofLab
        for index in 0 ..< 5 {
            seen[index].program = seen[index].sent ? nil : World.resolver
            seen[index].effective = seen[index].sent ? nil : World.lab
        }
        let (report, tally) = World.report(World.capture(seen, .own))
        let page = try Own.group(report, .pageSocket)
        #expect(Own.labels(page, .ownFirst).wrong == 2 && Own.labels(page, .ownFirst).right == 0)
        #expect(Own.labels(page, .ownFirst).tied == 0)
        #expect(Own.labels(page, .ownSecond).right == 2 && Own.labels(page, .ownSecond).wrong == 0)
        #expect(Own.labels(page, .ownSecond).tied == 5)
        #expect(Own.labels(page, .ownTogether).right == 2 && Own.labels(page, .ownTogether).wrong == 0)
        // The opening that was sent has no option; the answer to it has two.
        #expect(page.openingsNotNamed == 1)
        // Where there is only the first, it stands.
        let child = try Own.labels(Own.group(report, .shortChild), .ownTogether)
        #expect(child.right == 4 && child.wrong == 0)
        #expect(report.ownLabels.bothOptionsDiffer == 2)
        // The lab's own packets stay in the sample, whatever the second way names.
        #expect(tally.held?.sample(TruthIndex(World.truth)).record.namedOtherwise == 0)
    }

    @Test func `a program beside the lab with the lab's name is told apart by its number`() throws {
        let twin = Own.twin
        let ofTwin = World.Seen(
            packet: Frames.tcp(World.strangerEnd, World.page, sequence: 3), sent: true, program: twin
        )
        let odd = World.Seen(
            packet: Frames.tcp(World.strangerEnd, World.dns, sequence: 1), sent: true, program: World.lab
        )
        let (report, _) = World.report(World.capture(World.ofLab + [ofTwin, ofTwin, odd], .own))
        #expect(report.ownLabels.others == OwnOthersRecord(labOnUnlisted: 1, labNamedOtherNumber: 2))
        #expect(try Own.labels(Own.group(report, .pageSocket), .ownFirst).wrong == 0)

        // The twin's number on the lab's own connection is wrong, whatever its name.
        var mixed = World.ofLab
        mixed[2].program = twin
        let second = World.report(World.capture(mixed, .own)).report
        let page = try Own.labels(Own.group(second, .pageSocket), .ownFirst)
        #expect(page.right == 4 && page.wrong == 1 && page.labNamed == 5 && page.tied == 0)

        // Nor are the lab and its twin one program when one packet's two options name them.
        let own = Own.report(Own.start + [Own.packet(Own.first(0), Own.second(2))]).ownLabels
        #expect(own.bothOptionsDiffer == 1 && own.bothOptionsSame == 0)
    }

    @Test func `the speed test's connections are found by their label, each way apart`() throws {
        let sent = [5, 105, 305].map { sequence in
            World.Seen(
                packet: Frames.tcp(World.loadEnd, World.page, sequence: sequence, payload: 100), sent: true,
                program: World.load
            )
        }
        let received = World.Seen(
            packet: Frames.tcp(World.page, World.loadEnd, sequence: 1, payload: 40), sent: false, program: World.load
        )
        let (report, _) = World.report(World.capture(World.ofLab + sent + [received], .own))
        let load = report.ownLabels.load
        let upward = try #require(load.first { $0.direction == .sent })
        let downward = try #require(load.first { $0.direction == .received })
        // The bytes from 205 to 305 were never seen.
        #expect(upward.packets == 3 && upward.flows == 1 && upward.flowsWithMissingBytes == 1)
        #expect(upward.missingBytes == 100 && upward.holesOpened == 1)
        #expect(downward.packets == 1 && downward.flows == 1)
        #expect(downward.missingBytes == 0 && downward.flowsWithMissingBytes == 0)
        #expect(load.count == 2 && report.ownLabels.others == OwnOthersRecord())
        // The first way has no label for them, so there they are still among the others.
        #expect(!report.groups.contains { $0.group == .load && $0.packets > 0 } && report.others.missingBytes == 100)
    }

    /// The program a packet is for counts before the one that carries it.
    @Test func `what a service carries for the speed test is the speed test's, and an answer counts as its question`() {
        let load = World.Seen(
            packet: Frames.tcp(World.loadEnd, World.page, sequence: 1, payload: 10), sent: true,
            program: World.resolver, effective: World.load
        )
        #expect(World.report(World.capture([load], .own)).report.ownLabels.load.map(\.packets) == [1])
        // A name lookup's answer comes from the port its question went to.
        let answer = World.Seen(
            packet: Frames.udp(World.dns, World.resolverEnd, payload: 30), sent: false, program: World.resolver,
            effective: World.lab
        )
        let others = World.report(World.capture([answer], .own)).report.ownLabels.others
        #expect(others == OwnOthersRecord(carriedForLab: 1, carriedForLabNameLookups: 1))
    }

    @Test func `an opening that only the second option names is one the first does not name`() throws {
        let opening = Frames.ethernet(Frames.tcp(World.labEnd, World.page, sequence: 1, flags: Frames.Flag.syn))
        let report = Own.report(Own.start + [Capture.packet(opening, sent: true, options: [Own.second(0)])])
        #expect(try Own.group(report, .pageSocket).openingsNotNamed == 1)
        #expect(try Own.labels(Own.group(report, .pageSocket), .ownTogether).right == 1)
    }

    @Test func `how far the two ways agree is counted for each packet`() {
        func seen(
            _ tap: Frames.Program?, _ own: Frames.Program?, carriedFor effective: Frames.Program? = nil
        ) -> PcapngBlock {
            let frame = Frames.ethernet(Frames.tcp(World.labEnd, World.page, sequence: 1))
            let none = Frames.Program(process: 0, name: "")
            let numbers: [UInt32: UInt32] = [World.lab.process: 0, World.stranger.process: 1]
            return Capture.packet(
                Frames.tapOne(frame, link: 1, interface: "en0", sent: true, tap ?? none, effective: effective),
                options: own.flatMap { numbers[$0.process] }.map { [Own.first($0)] } ?? []
            )
        }
        let blocks = [Capture.interface(.pktap), Capture.ownBlock(World.lab), Capture.ownBlock(World.stranger)]
        let report = Own.report(blocks + [
            seen(World.lab, World.lab), seen(World.lab, World.lab), seen(World.lab, World.lab),
            seen(World.lab, World.stranger), seen(World.stranger, World.lab), seen(World.lab, nil),
            seen(nil, World.lab), seen(nil, World.stranger), seen(nil, World.lab), seen(nil, nil),
            // The program a packet is carried for is not what is compared.
            seen(World.stranger, World.stranger, carriedFor: World.lab),
            seen(World.stranger, World.lab, carriedFor: World.lab), seen(nil, nil, carriedFor: World.lab),
        ])
        #expect(report.ownLabels.ways
            == WaysRecord(agree: 4, disagree: 3, publishedOnly: 1, ownOnly: 3, neither: 2))
        #expect(report.stream.packets == 13)
    }

    @Test func `the draft's own option is the first way too, where there is no tap header`() {
        let blocks = [Capture.interface(.ethernet), Capture.ownBlock(World.lab)]
        let frame = Frames.ethernet(Frames.tcp(World.labEnd, World.page, sequence: 1))
        let report = Own.report(blocks + [World.lab.process, World.child.process].map { process in
            Capture.packet(frame, sent: true, process: process, options: [Own.first(0)])
        })
        #expect(report.ownLabels.ways == WaysRecord(agree: 1, disagree: 1))
        // It is compared with the first of the two options, whatever the second one names.
        let both = Capture.packet(
            frame, sent: true, process: World.stranger.process, options: [Own.first(1), Own.second(0)]
        )
        #expect(Own.report(Own.start + [both]).ownLabels.ways == WaysRecord(agree: 1))
    }
}

/// The numbers in the packets' options, which are untrusted: where each leads, and that none leads past the blocks.
struct OwnNumberTests {
    @Test func `a number at or past the last block is counted and never followed`() throws {
        let start = [Capture.interface(.ethernet), Capture.ownBlock(World.stranger), Capture.ownBlock(World.lab)]
        let numbers: [UInt32] = [0, 1, 2, 3, 0x7FFF_FFFF, 0x8000_0000, .max]
        let report = Own.report(start + numbers.map { Own.packet(Own.first($0)) })
        let one = try Own.option(report, .first)
        #expect(one.carried == 7 && one.named == 2 && one.past == 5 && one.foundLater == 0)
        let page = try Own.labels(Own.group(report, .pageSocket), .ownFirst)
        #expect(page.right == 1 && page.wrong == 1 && page.packets == 7)
    }

    @Test func `a block that comes after the packet that points at it names nothing, and is told`() throws {
        let numbers: [UInt32] = [0, 1, 1, 2]
        let blocks = [Capture.interface(.ethernet)] + numbers.map { Own.packet(Own.first($0)) }
            + [Capture.ownBlock(World.lab), Capture.ownBlock(World.lab), Own.packet(Own.first(1))]
        let one = try Own.option(Own.report(blocks), .first)
        // Numbers 0 and 1 had a block in the end; 2 never did.
        #expect(one.past == 4 && one.foundLater == 3 && one.named == 1 && one.carried == 5)
    }

    @Test func `no more than so many numbers are waited for`() throws {
        let count = OwnLabels.awaitedLimit + 5
        let early = (0 ..< UInt32(count)).map { Own.packet(Own.first($0)) }
        let blocks = [PcapngBlock](repeating: Capture.ownBlock(World.lab), count: count)
        let one = try Own.option(Own.report([Capture.interface(.ethernet)] + early + blocks), .first)
        #expect(one.past == UInt64(count) && one.foundLater == UInt64(OwnLabels.awaitedLimit))
    }

    @Test func `a block past the limit keeps its place and names nothing`() throws {
        let most = OwnPrograms.limit
        let filler = [PcapngBlock](repeating: Capture.ownBlock(World.stranger), count: most - 1)
        let ofLab = [PcapngBlock](repeating: Capture.ownBlock(World.lab), count: 3)
        let packets = (most - 1 ... most + 2).map { Own.packet(Own.first(UInt32($0))) }
        let report = Own.report([Capture.interface(.ethernet)] + filler + ofLab + packets)
        let one = try Own.option(report, .first)
        #expect(report.ownLabels.blocks.blocks == UInt64(most + 2) && report.ownLabels.blocks.notHeld == 2)
        #expect(one.named == 1 && one.notHeld == 2 && one.past == 1 && one.carried == 4)
        #expect(try Own.labels(Own.group(report, .pageSocket), .ownFirst).right == 1)
    }

    @Test func `a number is a place in the packet's own section`() throws {
        let header = PcapngBlock.section(PcapngSection(byteOrder: .littleEndian))
        let sections = [
            header, Capture.interface(.ethernet), Capture.ownBlock(World.stranger),
            Own.packet(Own.first(0), Own.second(1)),
            header, Capture.interface(.ethernet), Own.packet(Own.first(0)), Capture.ownBlock(World.lab),
            Own.packet(Own.first(0)), Own.packet(Own.first(1)), Capture.ownBlock(World.lab),
        ]
        let report = try World.report(PcapngWriter.bytes(of: sections)).report
        let one = try Own.option(report, .first)
        #expect(one.carried == 4 && one.named == 2 && one.past == 2 && one.foundLater == 2)
        // What the first section waited for does not come with the second one's blocks.
        #expect(try Own.option(report, .second).past == 1 && Own.option(report, .second).foundLater == 0)
        let page = try Own.labels(Own.group(report, .pageSocket), .ownFirst)
        #expect(page.right == 1 && page.wrong == 1)
    }

    @Test func `an option of another length, and one after the first, are counted and not read`() throws {
        let odd = [0, 1, 3, 5, 8, 300].map { length in
            let value = PcapngBytes([UInt8](repeating: 0, count: length))
            return Own.packet(PcapngOption(code: OwnPrograms.firstOption, value: value))
        }
        let blocks = [Capture.interface(.ethernet), Capture.ownBlock(World.lab), Capture.ownBlock(World.stranger)]
        let twice = Own.packet(Own.first(0), Own.first(1), Own.first(1))
        let one = try Own.option(Own.report(blocks + odd + [twice]), .first)
        #expect(one.carried == 7 && one.badLength == 6 && one.named == 1 && one.repeated == 2)
        // The one that is read is the first, which leads to the lab.
        let page = try Own.group(Own.report(blocks + [twice]), .pageSocket)
        #expect(Own.labels(page, .ownFirst).right == 1 && Own.labels(page, .ownFirst).wrong == 0)
    }

    @Test func `a block without a number, or with 0 or a negative one, names nothing and still has its place`() throws {
        // A block's body is a multiple of four bytes long, so the only one too short for a number is empty.
        let bodies: [[UInt8]] = [
            [], [], Capture.ownBody(0, "s3-lab"), Capture.ownBody(0x8000_0000, "s3-lab"),
            Capture.ownBody(.max, "s3-lab"), Array(Capture.ownBody(World.lab.process, "").prefix(4)),
        ]
        let packets = bodies.indices.map { Own.packet(Own.first(UInt32($0))) }
        let report = Own.report([Capture.interface(.ethernet)] + bodies.map(Capture.ownBlock) + packets)
        let one = try Own.option(report, .first)
        #expect(one.carried == 6 && one.noNumber == 5 && one.named == 1 && one.past == 0)
        let blocks = report.ownLabels.blocks
        #expect(blocks.blocks == 6 && blocks.tooShort == 2 && blocks.noNumber == 3 && blocks.differentNumbers == 1)
        #expect(try Own.labels(Own.group(report, .pageSocket), .ownFirst).right == 1)
    }

    @Test func `the lengths of the blocks led to are told, up to a limit`() throws {
        let lengths = (1 ... OwnLabels.leadLimit + 2).map { 4 * $0 }
        let blocks = lengths.map { length in
            Capture.ownBlock(Frames.little(1001, 4) + [UInt8](repeating: 0, count: length - 4))
        }
        let packets = lengths.indices.map { Own.packet(Own.first(UInt32($0))) }
        let one = try Own.option(Own.report([Capture.interface(.ethernet)] + blocks + packets + [packets[0]]), .first)
        #expect(one.leads.map(\.bodyBytes) == lengths.prefix(OwnLabels.leadLimit).map(UInt64.init))
        #expect(one.leads.map(\.packets) == [2] + [UInt64](repeating: 1, count: OwnLabels.leadLimit - 1))
        #expect(one.leadsPastLimit == 2)
    }
}

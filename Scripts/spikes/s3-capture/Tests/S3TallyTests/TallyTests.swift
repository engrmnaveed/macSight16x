// SPDX-License-Identifier: Apache-2.0

import S3Shared
@testable import S3Tally
import S3TestSupport
import SightCapture
import Testing

struct TallyTests {
    private static let all = World.ofLab + World.ofOthers

    private func group(_ report: TallyReport, _ group: TrafficGroup) throws -> GroupRecord {
        try #require(report.groups.first { $0.group == group })
    }

    /// The labels of a group from the source that names its program, both directions added.
    private func labels(_ record: GroupRecord, _ source: LabelSource) -> GroupLabelRecord {
        record.labels.filter { $0.source == source }
            .reduce(into: GroupLabelRecord(source: source, direction: .notStated)) {
                $0.packets += $1.packets
                $0.right += $1.right
                $0.wrong += $1.wrong
                $0.labNamed += $1.labNamed
                $0.tied += $1.tied
            }
    }

    @Test(arguments: World.Labeling.read)
    func `every way of naming a program gives the same comparison`(labeling: World.Labeling) throws {
        let (report, _) = World.report(World.capture(Self.all, labeling))
        #expect(report.stream.packets == 13)
        let source: LabelSource = labeling == .standardOption ? .standardOption : .tapProgram
        let page = try group(report, .pageSocket)
        #expect(page.ends == 1 && page.endsSeen == 1 && page.openingsSeen == 1 && page.packets == 5)
        #expect(page.flows == 2 && page.missingBytes == 0 && page.holesOpened == 0)
        let named = labels(page, source)
        #expect(named.packets == 5 && named.right == 5 && named.wrong == 0 && named.tied == 5)
        #expect(named.labNamed == (labeling == .standardOption ? 0 : 5))

        // On loopback a packet is seen sent by one process and received by the other: each has its own right answer.
        let child = try group(report, .shortChild)
        #expect(child.ends == 2 && child.endsSeen == 2 && child.packets == 4)
        #expect(labels(child, source).right == 4 && labels(child, source).wrong == 0)

        #expect(try group(report, .load).packets == 1 && group(report, .load).flows == 1)
        #expect(report.sources.first { $0.source == source }?.labeled == 13)
    }

    @Test func `the capture tool's own blocks and options name no packet's program`() throws {
        let (report, _) = World.report(World.capture(Self.all, .localBlocks))
        #expect(report.sources.allSatisfy { $0.labeled == 0 })
        let page = try group(report, .pageSocket)
        #expect(page.packets == 5 && page.endsSeen == 1)
        #expect(page.labels.allSatisfy { $0.right == 0 && $0.wrong == 0 && $0.tied == 0 })
        // The group known by its label alone is then among the others, whose missing bytes are counted too.
        #expect(!report.groups.contains { $0.group == .load && $0.packets > 0 })
        #expect(report.others.flows == 4 && report.others.tcpFlows == 3 && report.others.missingBytes == 0)
        // The option is counted by its code and length, and not read.
        #expect(report.stream.packetOptions == [
            CodeRecord(code: UInt64(Capture.localOption), count: 13, smallestBytes: 17, largestBytes: 17),
        ])
    }

    @Test(arguments: [World.Labeling.tapOne, .tapTwo])
    func `what a system service carries for the lab is counted apart from the lab's own`(labeling: World.Labeling) {
        let (report, _) = World.report(World.capture(Self.all, labeling))
        #expect(report.others.carriedForLab == 1 && report.others.carriedForLabNameLookups == 1)
        #expect(report.others.flows == 3 && report.others.packets == 3 && report.others.namedLabOnly == 0)
        #expect(report.others.tcpFlows == 2 && report.others.tcpBytes > 1997)
    }

    @Test func `a wrong label counts as wrong, and unties its connection`() throws {
        var seen = World.ofLab
        seen[3].program = World.stranger
        seen[5].program = nil
        let (report, _) = World.report(World.capture(seen, .tapOne))
        let page = try labels(group(report, .pageSocket), .tapProgram)
        #expect(page.right == 4 && page.wrong == 1 && page.tied == 0)
        // A packet with no label is neither, and its connection still says whose it is.
        let child = try labels(group(report, .shortChild), .tapProgram)
        #expect(child.right == 3 && child.wrong == 0 && child.packets == 4)
        #expect(child.tied == 4)
    }

    @Test(arguments: [UInt32.max, 0x8000_0000, 0])
    func `a number no process has is no label`(process: UInt32) throws {
        var seen = World.ofLab
        for index in seen.indices {
            seen[index].effective = Frames.Program(process: process, name: "")
        }
        let (report, tally) = World.report(World.capture(seen, .tapOne))
        let effective = try labels(group(report, .pageSocket), .tapEffective)
        #expect(effective.packets == 5 && effective.right == 0 && effective.wrong == 0)
        // Nor does it keep the lab's packets out of the sample.
        let sample = tally.held?.sample(TruthIndex(World.truth))
        #expect(sample?.record.packets == 9 && sample?.record.namedOtherwise == 0)
    }

    @Test func `packets the lab is named for on a connection it does not list are not taken for its own`() {
        let odd = World.Seen(
            packet: Frames.tcp(World.strangerEnd, World.dns, sequence: 1), sent: true, program: World.lab
        )
        let (report, _) = World.report(World.capture(World.ofLab + [odd], .tapOne))
        #expect(report.others.namedLabOnly == 1 && report.others.carriedForLab == 0)
    }

    @Test func `a lost packet shows as missing bytes`() throws {
        var seen = World.ofLab
        seen.remove(at: 2)
        let page = try group(World.report(World.capture(seen, .tapOne)).report, .pageSocket)
        #expect(page.missingBytes == 50 && page.flowsWithMissingBytes == 1 && page.holesOpened == 1)
    }

    @Test func `the kinds of link are counted by interface and header`() {
        let (report, _) = World.report(World.capture(Self.all, .tapOne))
        #expect(report.links.map(\.interface) == [.ethernetOrWiFi, .loopback])
        #expect(report.links.map(\.linkType) == [258, 258] && report.links.map(\.innerLinkType) == [1, 0])
        #expect(report.links.map(\.packets) == [9, 4])
        #expect(report.links[0].shapes == [
            ShapeRecord(shape: .tcp, packets: 8), ShapeRecord(shape: .udp, packets: 1),
        ])
        #expect(report.tap.versionOne == 13 && report.tap.smallestHeaderBytes == 156)
        // The stranger's packet: tap header, Ethernet, IPv4, TCP and its payload.
        #expect(report.stream.largestCapturedBytes == 156 + 14 + 20 + 20 + 999 && report.stream.cutPackets == 0)
        let sent = report.directions.first { $0.direction == .sent && $0.transport == .tcp }
        #expect(sent?.packets == 7 && sent?.labeled == 7)
    }

    @Test func `flows and links past their limits are counted, not kept`() throws {
        var table = FlowTable()
        let here = Frames.End(address: Frames.here, port: 1)
        for index in 0 ..< FlowTable.limit + 10 {
            let there = Frames.End(address: [10, 0, UInt8(index >> 8), UInt8(index & 0xFF)], port: 9)
            let packet = Frames.udp(here, there)
            let ends = try #require(PacketHeaders(ByteWindow(packet), link: .raw, wireLength: packet.count).ends)
            table.count(FlowKey(ends, .sent), ends, wireLength: packet.count, labels: PacketLabels())
        }
        #expect(table.flows.count == FlowTable.limit && table.packetsNotFollowed == 10)

        let blocks = (0 ..< 100).map { Capture.interface(PcapngLinkType(rawValue: 1000 + $0)) }
            + (0 ..< 100).map { Capture.packet([1], on: $0) }
        let (report, _) = World.report(Capture.bytes(blocks))
        #expect(report.links.count == Tally.linkLimit)
        #expect(report.links.reduce(0) { $0 + $1.packets } == 100)
    }

    /// What the tally keeps by its own limits, everything at its largest at once: the framer's bytes, the reader's, the
    /// interfaces, the flows, the capture tool's own blocks, the held packets and the sample file made of them.
    @Test func `what is held at once is under 32 MiB by its limits`() {
        // A dictionary keeps at most three quarters of its places filled, and a power of two of them.
        let places = 16384
        #expect(FlowTable.limit * 4 <= places * 3)
        let flows = places * (MemoryLayout<FlowKey>.stride + MemoryLayout<Flow>.stride)
        let framer = PcapngLimits.blockBytes + 3 * TallyRun.readBytes
        let run = PcapngLimits.blockBytes + 2 * BlockFramer.runBytes + PcapngLimits.readerBufferBytes
        // The list of a run's block types, 4 bytes for at least 12 of the run, and the set of those for local use.
        let types = 8 * (BlockFramer.runBytes / 12 + 1) * MemoryLayout<UInt32>.stride
        // A growing list may have room for twice what is in it; a table of the same is kept with the held packets.
        let interfaces = 4 * PcapngLimits.interfacesPerSection * MemoryLayout<PcapngInterface>.stride
        let file = HeldPackets.fileRoom(holding: HeldPackets.heldLimit)
        let held = HeldPackets.heldLimit + LocalBlocks.heldLimit
        let sum = flows + framer + run + types + interfaces + held + file
        #expect(sum < 32 * 1_048_576, "\(sum) bytes")
    }

    /// The bytes counted for keeping one packet, or one block, cover its record, the lists it holds (32 bytes each
    /// before what is in them), and a growing list's old copy and new one, which may have room for twice as many.
    @Test func `what is counted for keeping a packet or a block is enough`() {
        // Its bytes, its one process option and its labels; and its place in the list of those to write.
        let lists = 3 * 32 + MemoryLayout<PcapngPacket.ProcessThread>.stride + 3 * MemoryLayout<UInt32>.stride
        let place = 3 * MemoryLayout<Int>.stride
        #expect(3 * HeldPackets.entryBytes + lists + place <= HeldPackets.overheadBytes)
        #expect(3 * LocalBlocks.entryBytes + 32 <= LocalBlocks.overheadBytes)
    }
}

/// The capture tool's own blocks are searched for the lab's process numbers, and only the places are told.
struct LocalBlockTests {
    private func record(_ blocks: [PcapngBlock], _ order: PcapngByteOrder = .littleEndian) -> LocalBlocksRecord {
        World.report(Capture.bytes(blocks, order)).report.localBlocks
    }

    private func place(
        bodyBytes: Int = Capture.localBodyBytes, offset: Int = Capture.numberOffset, isInSectionOrder: Bool = true,
        count: UInt64, different: UInt64
    ) -> LocalPlaceRecord {
        LocalPlaceRecord(
            blockType: UInt64(Capture.localType), bodyBytes: UInt64(bodyBytes), offset: UInt64(offset),
            isInSectionOrder: isInSectionOrder, count: count, differentNumbers: different
        )
    }

    @Test func `where the lab's process numbers stand is told by offset, length and count`() {
        let (report, tally) = World.report(World.capture(World.ofLab + World.ofOthers, .localBlocks))
        // Five programs have a block, and three of them are the lab's.
        let found = report.localBlocks
        #expect(found.blocks == 5 && found.blocksSearched == 5 && found.labNumbers == 3)
        #expect(found.places == [place(count: 3, different: 3)])
        #expect(found.blocksNotHeld == 0 && found.blocksCut == 0 && found.matchesPastLimit == 0)
        #expect(report.stream.blockTypes.first { $0.code == UInt64(Capture.localType) } == CodeRecord(
            code: UInt64(Capture.localType), count: 5, smallestBytes: 36, largestBytes: 36
        ))
        // Without the truth there is nothing to look for.
        var alone = TallyReport()
        tally.fill(&alone)
        #expect(alone.localBlocks.blocks == 5 && alone.localBlocks.blocksSearched == 0)
        #expect(alone.localBlocks.places.isEmpty)
    }

    @Test func `places are told apart by length, offset and byte order, the most frequent first`() {
        let lab = World.lab.process
        let child = World.child.process
        let blocks = [
            Capture.localBlock(lab), Capture.localBlock(lab, at: 0), Capture.localBlock(child, at: 0),
            Capture.localBlock(lab, at: 0, bodyBytes: 40), Capture.localBlock(lab, at: 32),
            Capture.localBlock(child, at: 0, bigEndian: true), Capture.localBlock(World.stranger.process, at: 8),
        ]
        #expect(record(blocks).places == [
            place(offset: 0, count: 2, different: 2), place(offset: 0, isInSectionOrder: false, count: 1, different: 1),
            place(offset: 21, count: 1, different: 1), place(offset: 32, count: 1, different: 1),
            place(bodyBytes: 40, offset: 0, count: 1, different: 1),
        ])
        #expect(record([Capture.localBlock(lab, bigEndian: true)], .bigEndian).places == [
            place(count: 1, different: 1),
        ])
        // The same number again is no second number.
        #expect(record([Capture.localBlock(lab), Capture.localBlock(lab)]).places == [place(count: 2, different: 1)])
    }

    @Test func `a body too short for a number is searched without a find`() {
        let short = PcapngBlock.other(PcapngOtherBlock(blockType: Capture.localType, body: PcapngBytes([])))
        #expect(record([short]).blocksSearched == 1 && record([short]).places.isEmpty)
    }

    @Test func `blocks past the limits are counted and not held`() {
        let long = LocalBlocks.headBytes + 8
        let last = LocalBlocks.headBytes - 4
        let cut = record([last, last + 1].map { Capture.localBlock(1001, at: $0, bodyBytes: long) })
        #expect(cut.blocks == 2 && cut.blocksCut == 2)
        #expect(cut.places == [place(bodyBytes: long, offset: last, count: 1, different: 1)])

        let each = LocalBlocks.headBytes + LocalBlocks.overheadBytes
        let most = LocalBlocks.heldLimit / each
        let many = record([PcapngBlock](repeating: Capture.localBlock(1001, bodyBytes: long), count: most + 7))
        #expect(many.blocks == UInt64(most + 7) && many.blocksNotHeld == 7 && many.blocksSearched == UInt64(most))

        let places = (0 ..< LocalBlocks.placeLimit + 5).map { Capture.localBlock(1001, at: $0, bodyBytes: 200) }
        let past = record(places)
        #expect(past.places.count == LocalBlocks.placeLimit && past.matchesPastLimit == 5)
    }

    @Test func `the types for local use are those the draft leaves for it`() {
        #expect(LocalBlocks.isLocal(0x8000_0000) && LocalBlocks.isLocal(.max))
        #expect(!LocalBlocks.isLocal(0x7FFF_FFFF) && !LocalBlocks.isLocal(6))
        let known = PcapngBlock.other(PcapngOtherBlock(blockType: 0xBAD, body: PcapngBytes([1, 2, 3, 4])))
        #expect(record([known]).blocks == 0)
    }
}

/// How a stream ends, and what is still counted of it.
struct StreamEndTests {
    private static let packets = (0 ..< 5).map { Capture.packet(Frames.ethernet(World.ofLab[$0].packet), sent: true) }
    private static let good = Capture.bytes([Capture.interface(.ethernet)] + packets)

    private func stream(_ bytes: [UInt8], limit: UInt64 = .max) -> StreamRecord {
        var tally = Tally(holdsPackets: false, packetLimit: limit)
        tally.take(bytes[...])
        return tally.stream
    }

    @Test func `packets in front of a block that is refused are counted`() {
        let whole = stream(Self.good)
        #expect(whole.packets == 5 && whole.framingRefusal == nil && whole.bytesLeftOver == 0)
        // A block of no length at all, then one whose two lengths differ.
        let none = Frames.little(6, 4) + Frames.little(0, 4)
        let uneven = Frames.little(6, 4) + Frames.little(12, 4) + Frames.little(16, 4)
        for bad in [none, uneven] {
            let refused = stream(Self.good + bad)
            #expect(refused.packets == 5 && refused.framingRefusal == .badLength)
            #expect(refused.bytesLeftOver == UInt64(bad.count))
            #expect(refused.blockTypes.map(\.count) == [1, 1, 5])
        }
    }

    @Test func `a stream that stops inside a block says how many bytes were left over`() {
        let half = stream(Array(Self.good.dropLast(7)))
        #expect(half.packets == 4 && half.framingRefusal == nil)
        let last = Self.good.count - Capture.bytes([Capture.interface(.ethernet)] + Self.packets.dropLast()).count
        #expect(half.bytesLeftOver == UInt64(last - 7))
    }

    @Test func `no packet past the limit is counted, however many came at once`() {
        for limit in 1 ... 5 {
            let limited = stream(Self.good, limit: UInt64(limit))
            #expect(limited.packets == UInt64(limit))
            #expect(limited.blockTypes.last?.count == UInt64(limit))
        }
    }
}

struct HostileInputTests {
    /// Captures of every labeling, changed at random: nothing traps, the counts stay within the stream, and what is
    /// written as a sample is still only the lab's.
    @Test(arguments: World.Labeling.allCases)
    func `changed captures are counted without a trap`(labeling: World.Labeling) {
        var random = SeededGenerator(seed: 0xCA97)
        let whole = World.capture(World.ofLab + World.ofOthers, labeling)
        for _ in 0 ..< 1500 {
            var bytes = whole
            for _ in 0 ..< Int.random(in: 1 ... 6, using: &random) {
                let index = Int.random(in: 28 ..< bytes.count, using: &random)
                bytes[index] = Bool.random(using: &random) ? .max : UInt8.random(in: 0 ... 255, using: &random)
            }
            if Int.random(in: 0 ..< 4, using: &random) == 0 {
                bytes.removeLast(Int.random(in: 1 ..< bytes.count, using: &random))
            }
            let (report, tally) = World.report(bytes)
            #expect(report.stream.packets <= 13)
            #expect(ReportJSON.encode(report) != nil)
            let sample = tally.held?.sample(TruthIndex(World.truth))
            guard let written = sample?.bytes else {
                continue
            }
            var reader = PcapngReader(bytes: written)
            while case let .some(block) = try? reader.next() {
                if case let .packet(packet) = block {
                    #expect(!Self.holdsStranger(packet.data.untrusted), "seed 0xCA97")
                }
            }
        }
    }

    /// Whether the two ports of the stranger's connection are in the bytes, side by side, as in its packets.
    private static func holdsStranger(_ data: [UInt8]) -> Bool {
        let ports = [Frames.big16(50777) + Frames.big16(80), Frames.big16(80) + Frames.big16(50777)]
        return ports.contains { pattern in
            data.indices.dropLast(3).contains { Array(data[$0 ..< $0 + 4]) == pattern }
        }
    }

    @Test func `random bytes after a section header are counted without a trap`() {
        var random = SeededGenerator(seed: 0xF00D)
        let start = Capture.bytes([Capture.interface(.pktap), Capture.interface(.ethernet), Capture.interface(.null)])
        for _ in 0 ..< 3000 {
            var bytes = start
            for _ in 0 ..< 4 {
                let words = Int.random(in: 5 ... 60, using: &random)
                let types: [UInt32] = [1, 3, 5, 6, 6, 6, Capture.localType, 0xFFFF_FFFF, 0xBAD]
                let type = types[Int.random(in: 0 ..< types.count, using: &random)]
                var body = (0 ..< words * 4).map { _ in UInt8.random(in: 0 ... 255, using: &random) }
                if type == 6 {
                    // An interface that is there, and lengths that fit, so that the packet itself is looked at.
                    let captured = UInt64(words * 4 - 20)
                    body.replaceSubrange(0 ..< 4, with: [UInt8.random(in: 0 ... 2, using: &random), 0, 0, 0])
                    body.replaceSubrange(12 ..< 20, with: Frames.little(captured, 4) + Frames.little(captured, 4))
                }
                let length = Frames.little(UInt64(body.count + 12), 4)
                bytes += Frames.little(UInt64(type), 4) + length + body + length
            }
            let (report, _) = World.report(bytes)
            #expect(report.stream.packets <= 4)
        }
    }

    /// The sender chooses a segment's sequence number, so any host that can reach the Mac can send these.
    @Test(arguments: [16, 17, 18, 40, 300])
    func `empty segments that jump ahead again and again are counted without a trap`(count: Int) throws {
        let jump = UInt32(SequenceTracker.largestJump)
        let packets = (0 ... count).map { index in
            Capture.packet(Frames.ethernet(Frames.tcp(
                World.page, World.labEnd, sequence: 7 &+ jump &* UInt32(index)
            )), sent: false)
        }
        let (report, _) = World.report(Capture.bytes([Capture.interface(.ethernet)] + packets))
        let page = try #require(report.groups.first { $0.group == .pageSocket })
        #expect(page.packets == UInt64(count + 1) && page.missingBytes == UInt64(count) * UInt64(jump))
    }
}

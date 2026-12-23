// SPDX-License-Identifier: Apache-2.0

import S3Shared
@testable import S3Tally
import S3TestSupport
import SightCapture
import Testing

/// What is told of the capture tool's own blocks of programs: how many numbers and names, and never one of them.
struct OwnBlockTests {
    @Test func `the blocks are told by how many numbers and names they have, and which of four names`() {
        let programs = [
            World.lab, World.child, World.load, World.resolver, World.stranger,
            Frames.Program(process: 7, name: "curl"), Frames.Program(process: 8, name: "s3-lab2"),
            Frames.Program(process: 9, name: ""),
        ]
        let blocks = Own.report([Capture.interface(.ethernet)] + programs.flatMap { program in
            [Capture.ownBlock(program), Capture.ownBlock(program, isLong: true)]
        }).ownLabels.blocks
        #expect(blocks.blocks == 16 && blocks.listed == 16 && blocks.differentNumbers == 8 && blocks.spellings == 6)
        #expect(blocks.programs == [
            OwnProgramRecord(program: .lab, blocks: 4), OwnProgramRecord(program: .curl, blocks: 2),
            OwnProgramRecord(program: .networkQuality, blocks: 2), OwnProgramRecord(program: .nameService, blocks: 2),
            OwnProgramRecord(program: .another, blocks: 4), OwnProgramRecord(program: .notNamed, blocks: 2),
        ])
        #expect(blocks.bodyOptions == [
            CodeRecord(code: UInt64(Capture.nameCode), count: 16, smallestBytes: 0, largestBytes: 14),
            CodeRecord(code: UInt64(Capture.extraCode), count: 8, smallestBytes: 16, largestBytes: 16),
        ])
    }

    /// The bodies sitting 1 counted, for names of 4, 6 and 14 letters: the form tried here gives those lengths.
    @Test(arguments: [("curl", 16, 36), ("s3-lab", 20, 40), ("networkQuality", 28, 48)])
    func `the form that is tried gives the lengths sitting 1 counted`(name: String, short: Int, long: Int) {
        #expect(Capture.ownBody(1, name).count == short && Capture.ownBody(1, name, isLong: true).count == long)
    }

    @Test func `a body whose lengths lie is no list, and its name ends at the first zero`() {
        let number = Frames.little(1001, 4)
        let name = Array("s3-lab".utf8)
        let lead = Frames.little(UInt64(Capture.nameCode), 2)
        let bodies: [(body: [UInt8], program: KnownProgram)] = [
            // A length past the end, by far and by one group of four.
            (number + lead + [0xFF, 0xFF] + name + [0, 0], .lab), (number + lead + [9, 0] + name + [0, 0], .lab),
            // An end that states a length, bytes after the end, and an option with less than its length.
            (number + Capture.option(Capture.nameCode, name) + [0, 0, 4, 0], .lab),
            (number + Capture.option(Capture.nameCode, name) + [0, 0, 0, 0, 1, 1, 1, 1], .lab),
            (number + Capture.option(Capture.nameCode, name) + [1, 1, 1, 0], .lab),
            // With no list to say where it ends, the name goes on into what follows it.
            (number + lead + [0xFF, 0xFF] + Array("curl".utf8) + [1, 1, 1, 1], .another),
            (number + lead + [0xFF, 0xFF], .notNamed),
        ]
        for (index, one) in bodies.enumerated() {
            let blocks = Own.report([Capture.ownBlock(one.body)]).ownLabels.blocks
            #expect(blocks.listed == 0 && blocks.bodyOptions.isEmpty, "body \(index)")
            #expect(blocks.programs == [OwnProgramRecord(program: one.program, blocks: 1)], "body \(index)")
        }
        // A list may end with its block, without the marker.
        let open = Own.report([Capture.ownBlock(number + Capture.option(Capture.nameCode, name))]).ownLabels.blocks
        #expect(open.listed == 1 && open.programs == [OwnProgramRecord(program: .lab, blocks: 1)])
        // A list of more options than are followed is not taken for one.
        for (count, listed) in [(OwnPrograms.bodyOptionLimit, 1), (OwnPrograms.bodyOptionLimit + 1, 0)] {
            let many = (0 ..< count).flatMap { _ in Capture.option(Capture.nameCode, name) }
            #expect(Own.report([Capture.ownBlock(number + many)]).ownLabels.blocks.listed == UInt64(listed))
        }
        // Nor is one that is longer than what is looked at, though its start reads well.
        let long = number + Capture.option(Capture.nameCode, name)
            + Capture.option(Capture.extraCode, [UInt8](repeating: 0, count: LocalBlocks.headBytes))
        let cut = Own.report([Capture.ownBlock(long)]).ownLabels.blocks
        #expect(cut.listed == 0 && cut.programs == [OwnProgramRecord(program: .lab, blocks: 1)])
        // Nor one with a list that ends just where the looking does, and bytes after it.
        let extra = [UInt8](repeating: 1, count: LocalBlocks.headBytes - 20)
        let full = number + Capture.option(Capture.nameCode, name) + Capture.option(Capture.extraCode, extra)
        #expect(full.count == LocalBlocks.headBytes)
        #expect(Own.report([Capture.ownBlock(full)]).ownLabels.blocks.listed == 1)
        #expect(Own.report([Capture.ownBlock(full + [1, 1, 1, 1])]).ownLabels.blocks.listed == 0)
    }

    @Test func `numbers and names past their limits are not kept`() throws {
        // Sections, so that the limit on a section's blocks is not what holds them.
        let header = PcapngBlock.section(PcapngSection(byteOrder: .littleEndian))
        let count = OwnPrograms.numberLimit + 300
        let blocks = (0 ..< count).flatMap { index in
            (index % 2000 == 0 ? [header] : []) + [Capture.ownBlock(
                Frames.Program(process: UInt32(index + 1), name: "program \(index)")
            )]
        }
        let found = try World.report(PcapngWriter.bytes(of: blocks)).report.ownLabels.blocks
        #expect(found.blocks == UInt64(count) && found.notHeld == 0)
        #expect(found.differentNumbers == UInt64(OwnPrograms.numberLimit))
        #expect(found.spellings == UInt64(OwnPrograms.spellingLimit))
        // Two names that differ only past the bytes looked at are one.
        let long = String(repeating: "a", count: OwnPrograms.nameBytes)
        let alike = Own.report(["", "b"].map { Capture.ownBlock(Frames.Program(process: 5, name: long + $0)) })
        #expect(alike.ownLabels.blocks.spellings == 1)
    }

    @Test func `no number and no name of a block is in the report's text`() throws {
        let odd = Frames.Program(process: 3_141_592, name: "quite private")
        let blocks = [Capture.interface(.ethernet), Capture.ownBlock(odd), Capture.ownBlock(odd, isLong: true)]
        let report = Own.report(blocks + [Own.packet(Own.first(0), Own.second(77_777_777))])
        let json = try #require(ReportJSON.encode(report))
        let text = try #require(String(bytes: json, encoding: .utf8))
        #expect(!text.contains("3141592") && !text.contains("77777777") && !text.contains("private"))
    }
}

/// Blocks and options as a hostile sender, or a fault, could make them.
struct OwnHostileInputTests {
    /// Captures changed at random where the second way looks: the options' values and the blocks' bodies.
    @Test func `changed blocks and options are counted without a trap, and every count adds up`() {
        var random = SeededGenerator(seed: 0x0B10)
        let seen = World.ofLab + World.ofOthers
        let whole = World.capture(seen + seen, .own)
        var reached = 0
        for _ in 0 ..< 3000 {
            var bytes = whole
            for _ in 0 ..< Int.random(in: 1 ... 12, using: &random) {
                let index = Int.random(in: 28 ..< bytes.count, using: &random)
                bytes[index] = Bool.random(using: &random) ? .max : UInt8.random(in: 0 ... 9, using: &random)
            }
            let (report, _) = World.report(bytes)
            expectSound(report)
            reached += report.stream.packets > 13 ? 1 : 0
        }
        // Many of them are read far enough for the second way to have something to do.
        #expect(reached > 1000, "\(reached) of 3000, seed 0x0B10")
    }

    @Test func `random bodies and options are counted without a trap`() {
        var random = SeededGenerator(seed: 0x5EED)
        for _ in 0 ..< 1500 {
            var blocks = [Capture.interface(.ethernet)]
            for _ in 0 ..< Int.random(in: 1 ... 12, using: &random) {
                let length = 4 * Int.random(in: 0 ... 7, using: &random)
                let top: UInt8 = Bool.random(using: &random) ? 3 : .max
                let bytes = (0 ..< length).map { _ in UInt8.random(in: 0 ... top, using: &random) }
                blocks.append(Bool.random(using: &random) ? Capture.ownBlock(bytes) : Own.packet(
                    Own.first(UInt32.random(in: 0 ... 6, using: &random)),
                    PcapngOption(code: OwnPrograms.secondOption, value: PcapngBytes(bytes))
                ))
            }
            expectSound(Own.report(blocks))
        }
    }

    /// What holds of every report, whatever was read.
    private func expectSound(_ report: TallyReport) {
        let own = report.ownLabels
        for one in own.options {
            #expect(one.carried == one.badLength + one.past + one.notHeld + one.noNumber + one.named)
            #expect(one.carried <= report.stream.packets && one.foundLater <= one.past)
            #expect(one.leads.reduce(0) { $0 + $1.packets } + one.leadsPastLimit == one.named)
        }
        let blocks = own.blocks
        #expect(blocks.programs.reduce(0) { $0 + $1.blocks } + blocks.notHeld == blocks.blocks)
        #expect(blocks.listed + blocks.tooShort + blocks.notHeld <= blocks.blocks)
        let ways = own.ways
        #expect(ways.agree + ways.disagree + ways.publishedOnly + ways.ownOnly + ways.neither
            + report.tap.malformed == report.stream.packets)
        for group in own.groups {
            #expect(group.labels.allSatisfy { $0.right + $0.wrong <= $0.packets && $0.tied <= $0.packets })
        }
    }
}

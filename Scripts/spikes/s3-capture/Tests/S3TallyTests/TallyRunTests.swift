// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import S3Shared
@testable import S3Tally
import S3TestSupport
import Testing

/// Runs of the tally on pipes inside the test, with files in a folder of their own.
struct TallyRunTests {
    /// A new folder, removed when the test is done with it.
    private final class Folder {
        let url: URL

        init() throws {
            url = FileManager.default.temporaryDirectory.appending(path: "s3-tally-tests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }

        deinit {
            try? FileManager.default.removeItem(at: url)
        }

        func path(_ name: String) -> String {
            url.appending(path: name).path
        }
    }

    /// The reading end of a pipe that holds `bytes`, whose writing end is closed, or given back when `open` is true.
    private func pipe(_ bytes: [UInt8], open: Bool = false) -> (reader: Int32, writer: Int32?) {
        var ends: [Int32] = [0, 0]
        #expect(Darwin.pipe(&ends) == 0)
        // The captures here are far smaller than a pipe holds, so this cannot wait.
        #expect(bytes.count < 16384)
        #expect(write(ends[1], bytes, bytes.count) == bytes.count)
        if open {
            return (ends[0], ends[1])
        }
        close(ends[1])
        return (ends[0], nil)
    }

    /// Whether nobody can read a pipe any more, as the tool that writes to it learns: its next write is refused. The
    /// reading end's number would not tell: once that end is closed the number is free, and a test running beside this
    /// one may open a file and be given it.
    private func isRefused(writingTo writer: Int32) -> Bool {
        // Without this the refusal comes as a signal, which would end the test process.
        guard fcntl(writer, F_SETNOSIGPIPE, 1) == 0 else {
            return false
        }
        return write(writer, [0], 1) == -1 && errno == EPIPE
    }

    private static let capture = World.capture(World.ofLab + World.ofOthers, .tapOne)

    @Test func `a whole run counts, compares, and writes the sample file`() throws {
        let folder = try Folder()
        var options = TallyOptions(truth: folder.path("truth"))
        options.sample = folder.path("sample.pcapng")
        try TruthFile.write(World.truth, to: options.truth)
        var run = TallyRun(options)
        let report = run.run(reading: pipe(Self.capture).reader)
        #expect(report.ending == .streamEnded && report.truth == .read)
        #expect(report.sample?.outcome == .written && report.sample?.packets == 9)
        #expect(report.groups.map(\.group) == [.pageSocket, .shortChild, .load])
        let sample = try Data(contentsOf: URL(fileURLWithPath: folder.path("sample.pcapng")))
        #expect(UInt64(sample.count) == report.sample?.bytes)
        var facts = stat()
        #expect(stat(folder.path("sample.pcapng"), &facts) == 0 && facts.st_mode & 0o777 == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).sorted()
            == ["sample.pcapng", "truth"])
    }

    /// The guard on the sample file, from the pipe to the disk: a packet of a connection the truth lists is left out
    /// when the capture names another program for it.
    @Test(arguments: World.Labeling.read)
    func `a whole run keeps a packet named as another program's out of the file`(labeling: World.Labeling) throws {
        let folder = try Folder()
        var options = TallyOptions(truth: folder.path("truth"))
        options.sample = folder.path("sample.pcapng")
        try TruthFile.write(World.truth, to: options.truth)
        var seen = World.ofLab
        // The one packet with this payload, on the lab's own connection.
        seen[2].program = World.stranger
        let payload = Data([UInt8](repeating: 0x53, count: 50))
        seen[3].packet = Frames.tcp(World.page, World.labEnd, sequence: 10)

        var run = TallyRun(options)
        let report = run.run(reading: pipe(World.capture(seen, labeling)).reader)
        #expect(report.sample?.outcome == .written)
        #expect(report.sample?.packets == 8 && report.sample?.namedOtherwise == 1)
        let sample = try Data(contentsOf: URL(fileURLWithPath: folder.path("sample.pcapng")))
        #expect(sample.range(of: payload) == nil && sample.range(of: Data("stranger".utf8)) == nil)
    }

    @Test func `the run ends once the truth file is there, though the capture goes on`() throws {
        let folder = try Folder()
        let options = TallyOptions(truth: folder.path("truth"))
        try TruthFile.write(World.truth, to: options.truth)
        var run = TallyRun(options)
        run.lingerNs = 300_000_000
        let ends = pipe(Self.capture, open: true)
        let writer = try #require(ends.writer)
        let report = run.run(reading: ends.reader)
        #expect(report.ending == .labFinished && report.stream.packets == 13)
        // The reading end is closed by then, which is what tells the capture tool to stop.
        #expect(isRefused(writingTo: writer))
        close(writer)
    }

    @Test func `without a truth file nothing is compared and nothing is written`() throws {
        let folder = try Folder()
        var options = TallyOptions(truth: folder.path("truth"))
        options.sample = folder.path("sample.pcapng")
        options.seconds = 1
        var run = TallyRun(options)
        let (reader, writer) = pipe(Self.capture, open: true)
        let report = run.run(reading: reader)
        try close(#require(writer))
        #expect(report.ending == .timeLimit && report.truth == .missing && report.groups.isEmpty)
        #expect(report.stream.packets == 13 && report.sample?.outcome == .nothingToWrite)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
    }

    @Test func `a packet limit, a broken stream and a file already there each end a run as they should`() throws {
        let folder = try Folder()
        var options = TallyOptions(truth: folder.path("truth"))
        try TruthFile.write(World.truth, to: options.truth)
        options.packets = 5
        var limited = TallyRun(options)
        let five = limited.run(reading: pipe(Self.capture).reader)
        #expect(five.ending == .packetLimit && five.stream.packets == 5)

        options.packets = 100
        var broken = TallyRun(options)
        let refused = broken.run(reading: pipe([UInt8](repeating: 7, count: 100)).reader)
        #expect(refused.ending == .streamRefused && refused.stream.framingRefusal == .notPcapng)

        options.sample = folder.path("taken")
        try Data("mine".utf8).write(to: URL(fileURLWithPath: folder.path("taken")))
        var taken = TallyRun(options)
        #expect(taken.run(reading: pipe(Self.capture).reader).sample?.outcome == .notWritten)
        #expect(try Data(contentsOf: URL(fileURLWithPath: folder.path("taken"))) == Data("mine".utf8))
    }

    @Test func `the command line is read strictly`() {
        let most = TallyOptions.parse(["--truth", "t", "--sample", "s", "--seconds", "5", "--packets", "9"])
        #expect(most == TallyOptions(truth: "t", sample: "s", seconds: 5, packets: 9))
        #expect(TallyOptions.parse(["--truth", "t"]) == TallyOptions(truth: "t"))
        #expect(TallyOptions.parse(["--linger", "30", "--truth", "t"]) == TallyOptions(truth: "t", linger: 30))
        #expect(TallyRun(TallyOptions(truth: "t")).lingerNs == 3_000_000_000)
        for wrong in [
            [], ["--truth"], ["--truth", ""], ["--truth", "--sample"], ["--sample", "s"], ["--truth", "t", "extra"],
            ["--truth", "t", "--truth", "u"], ["--truth", "t", "--other", "1"], ["--truth", "t", "--sample", "t"],
            ["--truth", "t", "--seconds", "0"], ["--truth", "t", "--seconds", "181"],
            ["--truth", "t", "--seconds", "+5"], ["--truth", "t", "--packets", "5000001"],
            ["--truth", "t", "--linger", "31"],
            ["--truth", String(repeating: "a", count: 1025)],
        ] {
            #expect(TallyOptions.parse(wrong) == nil, "\(wrong.count) arguments")
        }
    }
}

struct TallyReportTests {
    /// A report with every list and every optional field filled.
    static var full: TallyReport {
        var report = TallyReport()
        report.stream.blockTypes = [CodeRecord(code: 1)]
        report.stream.packetOptions = [CodeRecord(code: 1)]
        report.stream.interfaceOptions = [CodeRecord(code: 1)]
        report.stream.framingRefusal = .badLength
        report.stream.readerRefusal = 1
        report.links = [LinkRecord(
            interface: .loopback, linkType: 258, innerLinkType: 0, shapes: [ShapeRecord(shape: .tcp, packets: 1)]
        )]
        report.sources = [SourceRecord(source: .tapProgram)]
        report.localBlocks.places = [LocalPlaceRecord(
            blockType: 0x8000_0000, bodyBytes: 8, offset: 4, form: .numberInSectionOrder, count: 1, differentNumbers: 1
        )]
        report.labOptions.options = [LabOptionRecord(
            code: 0x8000, bytes: 4, positions: [LabPositionRecord(counting: .amongAll, firstIs: 1)]
        )]
        report.directions = [DirectionRecord(direction: .sent, transport: .tcp)]
        report.groups = [GroupRecord(group: .load, labels: [
            GroupLabelRecord(source: .tapProgram, direction: .sent),
        ])]
        report.sample = SampleRecord(outcome: .written)
        report.ownLabels.blocks.programs = [OwnProgramRecord(program: .lab, blocks: 1)]
        report.ownLabels.blocks.bodyOptions = [CodeRecord(code: 1)]
        report.ownLabels.options = [OwnOptionRecord(option: .first, leads: [OwnLeadRecord(bodyBytes: 20, packets: 1)])]
        report.ownLabels.groups = [OwnGroupRecord(group: .pageSocket, labels: [
            GroupLabelRecord(source: .ownFirst, direction: .sent),
        ])]
        report.ownLabels.load = [OwnFlowsRecord(direction: .sent)]
        return report
    }

    @Test func `a report holds 64-bit numbers, Booleans and fixed cases only`() {
        #expect(ReportWalk.problems(in: Self.full) == [])
    }

    @Test func `the walk finds what a report may not hold`() {
        struct Leaky: ReportRecord {
            var size: Int32 = 1
            var label = "text"
            var programName: UInt64 = 0
            var remotePort: UInt64 = 0
        }
        #expect(ReportWalk.problems(in: Leaky()).count == 4)
    }

    /// The addresses, ports, process numbers and names of a made-up run, looked for in the report's text.
    @Test(arguments: World.Labeling.allCases)
    func `nothing of the packets or the truth is in the report's text`(labeling: World.Labeling) throws {
        let json = try #require(ReportJSON.encode(World.report(World.capture(
            World.ofLab + World.ofOthers, labeling
        )).report))
        let text = try #require(String(bytes: json, encoding: .utf8))
        let numbers = Set(text.split { !$0.isNumber }.map(String.init))
        for secret in ["1001", "1002", "1003", "2002", "300", "50000", "50777", "50888", "50999", "60000", "60001"] {
            #expect(!numbers.contains(secret))
        }
        for name in ["s3-lab", "stranger", "mDNSResponder", "198", "192"] {
            #expect(!text.contains(name))
        }
        let read = try JSONDecoder().decode(TallyReport.self, from: json)
        #expect(read.stream.packets == 13)
    }
}

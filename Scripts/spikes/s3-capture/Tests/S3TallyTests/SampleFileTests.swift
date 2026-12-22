// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S3Tally
import SightCapture
import Testing

/// The three files in Samples/, made up here with no capture: the same packets each time, their program named three
/// different ways. Opened in Wireshark, they show which way gives a program's name there.
enum SampleFile: String, CaseIterable {
    /// In the tap header before each packet, with link type 258.
    case label = "1-label"
    /// By the pcapng draft's process option only: a number, no name.
    case number = "2-number"
    /// Both.
    case both = "3-both"

    static let program = Frames.Program(process: 4242, name: "s3-lab")
    static let effective = Frames.Program(process: 4343, name: "s3-effective")

    /// Where the committed files are.
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../Samples").standardizedFileURL

    var url: URL {
        Self.folder.appending(path: rawValue + ".pcapng")
    }

    /// One TCP connection opened, used and closed, and one UDP question and answer, between documentation addresses.
    static var packets: [(bytes: [UInt8], sent: Bool)] {
        let here = Frames.End(address: Frames.here, port: 50000)
        let there = Frames.End(address: Frames.there, port: 80)
        let hereSix = Frames.End(address: Frames.hereSix, port: 50001)
        let thereSix = Frames.End(address: Frames.thereSix, port: 50002)
        typealias Flag = Frames.Flag
        return [
            (Frames.tcp(here, there, sequence: 1000, flags: Flag.syn), true),
            (Frames.tcp(there, here, sequence: 5000, acknowledges: 1001, flags: Flag.syn | Flag.ack), false),
            (Frames.tcp(here, there, sequence: 1001, acknowledges: 5001), true),
            (
                Frames.tcp(here, there, sequence: 1001, acknowledges: 5001, flags: Flag.psh | Flag.ack, payload: 64),
                true
            ),
            (
                Frames.tcp(there, here, sequence: 5001, acknowledges: 1065, flags: Flag.psh | Flag.ack, payload: 128),
                false
            ),
            (Frames.tcp(here, there, sequence: 1065, acknowledges: 5129, flags: Flag.fin | Flag.ack), true),
            (Frames.tcp(there, here, sequence: 5129, acknowledges: 1066, flags: Flag.fin | Flag.ack), false),
            (Frames.tcp(here, there, sequence: 1066, acknowledges: 5130), true),
            (Frames.udp(hereSix, thereSix, payload: 32), true),
            (Frames.udp(thereSix, hereSix, payload: 32), false),
        ]
    }

    var contents: [UInt8] {
        let blocks = Self.packets.enumerated().map { index, packet in
            let frame = Frames.ethernet(packet.bytes)
            let data = self == .number ? frame : Frames.tapOne(
                frame, link: 1, interface: "en0", sent: packet.sent, Self.program, effective: Self.effective
            )
            return Capture.packet(
                data, sent: packet.sent, process: self == .label ? nil : Self.program.process,
                time: 1_800_000_000_000_000 + UInt64(index) * 1000
            )
        }
        let interface = PcapngInterface(
            linkType: self == .number ? .ethernet : .pktap, snapLength: Self.snapLength,
            name: try! PcapngText(.init("en0"))
        )
        let section = PcapngSection(
            byteOrder: .littleEndian, application: try! PcapngText(.init("Made up by spike S3's tests. Not a capture."))
        )
        return try! PcapngWriter.bytes(of: [.section(section), .interface(interface)] + blocks)
    }

    /// The most of a packet the made-up capture would have kept. The draft lets a file say 0, for no limit, but the
    /// `tcpdump` of macOS 27 was seen to refuse the first packet of such a file.
    static let snapLength: UInt32 = 524_288
}

struct SampleFileTests {
    @Test(arguments: SampleFile.allCases)
    func `the committed file is what the code here makes`(file: SampleFile) throws {
        let committed = try Data(contentsOf: file.url)
        #expect(Array(committed) == file.contents, "write them again as the README says")
    }

    @Test(arguments: SampleFile.allCases)
    func `the project's reader reads the committed file, whose packets fit the length it states`(
        file: SampleFile
    ) throws {
        var reader = try PcapngReader(bytes: Array(Data(contentsOf: file.url)))
        var stated: [UInt32] = []
        var packets = 0
        while let block = try reader.next() {
            if case let .interface(interface) = block {
                stated.append(interface.snapLength)
            }
            if case let .packet(packet) = block {
                packets += 1
                #expect(packet.data.count <= Int(stated.first ?? 0))
            }
        }
        #expect(packets == SampleFile.packets.count && stated == [524_288])
        #expect(reader.report.skipped.total == 0)
    }

    @Test
    func `every made-up packet has right checksums`() {
        for (packet, _) in SampleFile.packets {
            let isSix = packet[0] >> 4 == 6
            let start = isSix ? 40 : 20
            let next = isSix ? packet[6] : packet[9]
            let addresses = Array(isSix ? packet[8 ..< 40] : packet[12 ..< 20])
            let body = Array(packet[start...])
            #expect(isSix || Frames.checksum(Array(packet[0 ..< 20])) == 0)
            #expect(Frames.checksum(addresses + [0, next] + Frames.big16(body.count) + body) == 0)
        }
    }

    @Test
    func `the tally reads the program as each file gives it`() {
        for file in SampleFile.allCases {
            var tally = Tally(holdsPackets: false)
            tally.take(file.contents[...])
            var report = TallyReport()
            tally.fill(&report)
            #expect(report.stream.packets == 10)
            #expect(report.stream.framingRefusal == nil && report.stream.readerRefusal == nil)
            #expect(report.sources.map(\.labeled) == (file == .label ? [10, 10, 0] : file == .number ? [0, 0, 10]
                    : [10, 10, 10]))
            #expect(report.tap.versionOne == (file == .number ? 0 : 10))
            #expect(report.links.map(\.linkType) == [file == .number ? 1 : 258])
            #expect(report.links.map(\.interface) == [.ethernetOrWiFi])
        }
    }

    /// Writes the three files to the folder named in `S3_WRITE_SAMPLES`, for a change of theirs. Off otherwise.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["S3_WRITE_SAMPLES"] != nil))
    func `the files can be written again`() throws {
        let folder = try #require(ProcessInfo.processInfo.environment["S3_WRITE_SAMPLES"])
        for file in SampleFile.allCases {
            try Data(file.contents).write(
                to: URL(fileURLWithPath: folder).appending(path: file.url.lastPathComponent)
            )
        }
    }
}

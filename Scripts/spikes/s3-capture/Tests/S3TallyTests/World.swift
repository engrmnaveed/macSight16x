// SPDX-License-Identifier: Apache-2.0

import S3Shared
@testable import S3Tally
import SightCapture

/// A made-up run: the lab's processes and connections, other programs beside them, and the captures that show them,
/// with their labels written each of the ways the tally reads and one it cannot read.
enum World {
    static let lab = Frames.Program(process: 1001, name: "s3-lab")
    static let child = Frames.Program(process: 1002, name: "s3-lab")
    static let load = Frames.Program(process: 1003, name: "networkQuality")
    static let resolver = Frames.Program(process: 300, name: "mDNSResponder")
    static let stranger = Frames.Program(process: 2002, name: "stranger")

    static let page = Frames.End(address: Frames.there, port: 80)
    static let labEnd = Frames.End(address: Frames.here, port: 50000)
    static let server = Frames.End(address: Frames.loopback, port: 60000)
    static let childEnd = Frames.End(address: Frames.loopback, port: 60001)
    static let strangerEnd = Frames.End(address: Frames.here, port: 50777)
    static let loadEnd = Frames.End(address: Frames.here, port: 50888)
    static let dns = Frames.End(address: Frames.there, port: 53)
    static let resolverEnd = Frames.End(address: Frames.here, port: 50999)

    static var truth: Truth {
        func end(
            _ group: TrafficGroup, _ program: Frames.Program, _ local: Frames.End, _ remote: Frames.End
        ) -> TruthEndpoint {
            TruthEndpoint(
                group: group, process: Int32(program.process), transport: .tcp, localPort: local.port,
                remotePort: remote.port, remoteAddress: remote.address
            )
        }
        var truth = Truth()
        truth.processes = [
            TruthProcess(process: 1001, group: nil), TruthProcess(process: 1002, group: .shortChild),
            TruthProcess(process: 1003, group: .load),
        ]
        truth.endpoints = [
            end(.pageSocket, lab, labEnd, page), end(.shortChild, child, childEnd, server),
            end(.shortChild, lab, server, childEnd),
        ]
        return truth
    }

    /// One packet, the program behind it, and the one it is carried for when that is another.
    struct Seen {
        var packet: [UInt8]
        var sent: Bool
        var isLoopback = false
        var program: Frames.Program?
        var effective: Frames.Program?
    }

    /// The lab's page connection (3 packets sent, 2 received), and the child's on loopback (2 packets, each seen sent
    /// and received).
    static var ofLab: [Seen] {
        typealias Flag = Frames.Flag
        let ask = Frames.tcp(childEnd, server, sequence: 10, flags: Flag.syn)
        let answer = Frames.tcp(server, childEnd, sequence: 20, flags: Flag.syn | Flag.ack)
        return [
            Seen(packet: Frames.tcp(labEnd, page, sequence: 1, flags: Flag.syn), sent: true, program: lab),
            Seen(packet: Frames.tcp(page, labEnd, sequence: 9, flags: Flag.syn | Flag.ack), sent: false, program: lab),
            Seen(packet: Frames.tcp(labEnd, page, sequence: 2, payload: 50), sent: true, program: lab),
            Seen(packet: Frames.tcp(page, labEnd, sequence: 10, payload: 70), sent: false, program: lab),
            Seen(packet: Frames.tcp(labEnd, page, sequence: 52), sent: true, program: lab),
            Seen(packet: ask, sent: true, isLoopback: true, program: child),
            Seen(packet: ask, sent: false, isLoopback: true, program: lab),
            Seen(packet: answer, sent: true, isLoopback: true, program: lab),
            Seen(packet: answer, sent: false, isLoopback: true, program: child),
        ]
    }

    /// Another program's connection to the same page, a name lookup the system's resolver carries for the lab, and one
    /// packet of `networkQuality`.
    static var ofOthers: [Seen] {
        [
            Seen(packet: Frames.tcp(strangerEnd, page, sequence: 1, payload: 999), sent: true, program: stranger),
            Seen(packet: Frames.tcp(page, strangerEnd, sequence: 1, payload: 998), sent: false, program: stranger),
            Seen(packet: Frames.udp(resolverEnd, dns, payload: 30), sent: true, program: resolver, effective: lab),
            Seen(packet: Frames.tcp(loadEnd, page, sequence: 5, payload: 100), sent: true, program: load),
        ]
    }

    /// One way a tool could number its blocks.
    struct Numbering: CaseIterable {
        var counting: BlockCounting
        var firstIs: UInt32

        static let allCases = BlockCounting.allCases.flatMap { counting in
            [0, 1].map { Numbering(counting: counting, firstIs: $0) }
        }
    }

    /// How a capture names programs. With `localBlocks` it only holds a block of the tool's own for each program, and
    /// two options of the tool's own in each packet, one of which has the number of the program's block: nothing the
    /// tally ties to a packet. With `own` it holds two such blocks for each program, of the type and with the options
    /// that sitting 1 counted, which the second way reads (`OwnLabels`).
    enum Labeling: CaseIterable {
        case tapOne, tapTwo, standardOption, localBlocks, own

        /// Those the tally reads a packet's program from by a published description.
        static let read: [Labeling] = [.tapOne, .tapTwo, .standardOption]
    }

    /// A capture of the packets. `numbering` is how the tool's own blocks are numbered, if it has any: invented, as
    /// everything about these blocks is.
    static func capture(
        _ seen: [Seen], _ labeling: Labeling, numbering: Numbering = Numbering(counting: .amongAll, firstIs: 1)
    ) -> [UInt8] {
        Capture.bytes(blocks(seen, labeling, numbering))
    }

    /// The blocks of a capture's one section, without its header.
    static func blocks(
        _ seen: [Seen], _ labeling: Labeling, _ numbering: Numbering, _ order: PcapngByteOrder = .littleEndian
    ) -> [PcapngBlock] {
        var blocks: [PcapngBlock] = labeling == .tapOne || labeling == .tapTwo
            ? [Capture.interface(.pktap), Capture.interface(.pktap)]
            : [Capture.interface(.ethernet, "en0"), Capture.interface(.null, "lo0")]
        var described: [UInt32: UInt32] = [:]
        for one in seen {
            let frame = one.isLoopback ? Frames.null(one.packet) : Frames.ethernet(one.packet)
            let interface: UInt32 = one.isLoopback ? 1 : 0
            let program = one.program ?? Frames.Program(process: 0, name: "")
            switch labeling {
            case .tapOne, .tapTwo:
                let tap = labeling == .tapOne ? Frames.tapOne : Frames.tapTwo
                blocks.append(Capture.packet(tap(
                    frame, one.isLoopback ? 0 : 1, one.isLoopback ? "lo0" : "en0", one.sent, program, one.effective
                ), on: interface))
            case .standardOption:
                blocks.append(Capture.packet(frame, on: interface, sent: one.sent, process: program.process))
            case .localBlocks:
                if program.process != 0, described[program.process] == nil {
                    let place = numbering.counting == .amongAll ? blocks.count : described.count
                    described[program.process] = UInt32(place) + numbering.firstIs
                    blocks.append(Capture.localBlock(program.process, bigEndian: order == .bigEndian))
                }
                let text = PcapngOption(
                    code: Capture.localOption, value: PcapngBytes(Array("nobody reads this".utf8))
                )
                let number = described[program.process].map { Capture.reference($0, order) }
                blocks.append(Capture.packet(
                    frame, on: interface, sent: one.sent, options: [text] + (number.map { [$0] } ?? [])
                ))
            case .own:
                // A program's two blocks come before its first packet. A packet sent refers to the shorter one, and
                // one received to the longer.
                let named = [(OwnPrograms.firstOption, one.program), (OwnPrograms.secondOption, one.effective)]
                let options = named.compactMap { code, program -> PcapngOption? in
                    guard let program, program.process != 0 else {
                        return nil
                    }
                    if described[program.process] == nil {
                        described[program.process] = UInt32(2 * described.count)
                        blocks += [false, true].map { Capture.ownBlock(program, isLong: $0, order) }
                    }
                    return described[program.process].map { Capture.own(code, $0 + (one.sent ? 0 : 1), order) }
                }
                blocks.append(Capture.packet(frame, on: interface, sent: one.sent, options: options))
            }
        }
        return blocks
    }

    /// The report on a capture, with the truth compared.
    static func report(_ bytes: [UInt8], truth: Truth = World.truth) -> (report: TallyReport, tally: Tally) {
        var tally = Tally(holdsPackets: true)
        tally.take(bytes[...])
        var report = TallyReport()
        tally.fill(&report)
        tally.compare(with: TruthIndex(truth), &report)
        return (report, tally)
    }
}

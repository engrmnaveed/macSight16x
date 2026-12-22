// SPDX-License-Identifier: Apache-2.0

import Darwin
import S3Shared

/// How much of each kind of traffic the lab makes. Fixed: the command line cannot change it.
enum LabPlan {
    /// Bytes sent each way on each loopback TCP connection of `known`.
    static let transferBytes: UInt64 = 262_144
    /// Datagrams sent and echoed on each loopback UDP pair, and the size of each.
    static let datagrams = 200
    static let datagramBytes = 512
    static let lookups = 5
    static let shortChildren = 40
    /// How long a short child lives, and what it sends.
    static let childLifeNs: UInt64 = 20_000_000
    static let childBytes = 1024
    /// Bytes sent on the one loopback connection of `load`.
    static let bulkBytes: UInt64 = 268_435_456
    /// The most of an answer read from the public site.
    static let pageLimit = 65536

    static let stepTimeoutNs: UInt64 = 10_000_000_000
    static let bulkTimeoutNs: UInt64 = 30_000_000_000
    static let networkQualityTimeoutNs: UInt64 = 90_000_000_000

    /// What is asked of the public site: its one page, and to close.
    static let pageRequest = Array("GET / HTTP/1.1\r\nHost: \(Fixed.publicHost)\r\nConnection: close\r\n\r\n".utf8)
    /// What the lab's own server answers a child with, whatever it asked.
    static let childAnswer = Array("HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\ns3-lab".utf8)

    /// A name to look up that no resolver has kept from an earlier run: the time and a count, under the public site.
    static func lookupName(_ index: Int, wallMs: Int64) -> String {
        "s3-\(String(wallMs, radix: 16))-\(index).\(Fixed.publicHost)"
    }
}

/// What the lab needs that reaches past its own process. The tests stand in for all of it, so that no test sends
/// anything off the Mac or starts a program.
protocol LabSystem: Sendable {
    /// Fetches the public page over a TCP socket; the connection's two ends and the bytes read, or nil.
    func pageOverSocket() -> PageFetch?
    /// Fetches the public page over Apple's Network framework.
    func pageOverNetwork() -> PageFetch?
    /// Asks the system to look a name up. True when it gave an answer, "no such name" included.
    func lookUp(_ name: String) -> Bool
    /// Starts a child that makes one connection to the lab's server on 127.0.0.1.
    func startChild(_ kind: ChildKind, port: UInt16) -> (any StartedChild)?
    /// Runs Apple's `networkQuality`, and calls `started` with its process number as soon as it has one.
    func networkQuality(started: (Int32) -> Void) -> NetworkQualityRecord
}

struct PageFetch: Sendable, Equatable {
    var local: SocketAddress
    var remote: SocketAddress
    var bytes: Int
}

enum ChildKind: Sendable {
    /// A copy of the lab, which lives about `LabPlan.childLifeNs`.
    case short
    /// `curl`: a program of another name.
    case otherName
}

/// A child the lab started, and nothing else: the lab ends no process it did not start.
protocol StartedChild: Sendable {
    var process: Int32 { get }
    /// Waits for the child to end, and ends it if it has not by `deadline`.
    func finish(untilNs deadline: UInt64) -> ChildEnding
}

/// Runs the lab's steps and keeps the truth as it goes.
struct LabRun {
    let system: any LabSystem
    /// The lab's own process number.
    let process: Int32
    /// `LabPlan.bulkBytes`, but in the tests, which send less.
    var bulkBytes = LabPlan.bulkBytes
    var report: LabReport
    var truth = Truth()

    init(_ command: LabCommandName, system: any LabSystem, process: Int32 = getpid()) {
        self.system = system
        self.process = process
        report = LabReport(command: command)
        truth.processes.append(TruthProcess(process: process, group: nil))
    }

    mutating func run() {
        switch report.command {
        case .known:
            loopbackTCP(.loopbackTCP, step: .loopbackTCP, families: Family.allCases, bytes: LabPlan.transferBytes)
            loopbackUDP()
            page(.pageSocket, step: .pageSocket) { $0.pageOverSocket() }
            page(.pageNetwork, step: .pageNetwork) { $0.pageOverNetwork() }
            lookups()
            children(.short, group: .shortChild, step: .shortChildren, count: LabPlan.shortChildren)
            children(.otherName, group: .otherNameChild, step: .otherNameChild, count: 1)
        case .load:
            loopbackTCP(.bulk, step: .bulk, families: [.ipv4], bytes: bulkBytes)
            var started: Int32?
            report.networkQuality = system.networkQuality { started = $0 }
            if let started {
                truth.processes.append(TruthProcess(process: started, group: .load))
            }
        }
        report.usage = .current()
        report.ended = .now()
    }

    /// Times one step and counts it.
    private mutating func step(_ name: StepName, planned: Int, _ body: (inout LabRun, inout StepRecord) -> Void) {
        var record = StepRecord(step: name, planned: UInt64(planned))
        let began = uptimeNanoseconds()
        body(&self, &record)
        record.elapsedNs = uptimeNanoseconds() - began
        report.steps.append(record)
    }

    /// Writes down one end of a connection.
    private mutating func note(
        _ group: TrafficGroup, _ transport: Transport, process: Int32, local: SocketAddress, remote: SocketAddress
    ) {
        truth.endpoints.append(TruthEndpoint(
            group: group, process: process, transport: transport, localPort: local.port, remotePort: remote.port,
            remoteAddress: remote.bytes
        ))
    }

    /// One connection inside this process for each family, the bytes out and then back.
    private mutating func loopbackTCP(_ group: TrafficGroup, step name: StepName, families: [Family], bytes: UInt64) {
        step(name, planned: families.count) { run, record in
            for family in families {
                let limit = group == .bulk ? LabPlan.bulkTimeoutNs : LabPlan.stepTimeoutNs
                let deadline = uptimeNanoseconds() + limit
                guard let server = LabSocket.bound(family, .tcp) else {
                    continue
                }
                defer { close(server.descriptor) }
                let client = LabSocket.connect(to: server.address, untilNs: deadline)
                guard client >= 0 else {
                    continue
                }
                defer { close(client) }
                let accepted = LabSocket.accept(server.descriptor, untilNs: deadline)
                guard accepted >= 0, let local = LabSocket.localAddress(client) else {
                    continue
                }
                defer { close(accepted) }
                run.note(group, .tcp, process: run.process, local: local, remote: server.address)
                run.note(group, .tcp, process: run.process, local: server.address, remote: local)
                let out = LabSocket.pump(from: client, to: accepted, count: bytes, untilNs: deadline)
                let back = LabSocket.pump(from: accepted, to: client, count: bytes, untilNs: deadline)
                record.bytes += out + back
                record.completed += out == bytes && back == bytes ? 1 : 0
            }
        }
    }

    /// One pair of UDP sockets inside this process for each family; each datagram is sent, read and sent back.
    private mutating func loopbackUDP() {
        step(.loopbackUDP, planned: Family.allCases.count * LabPlan.datagrams) { run, record in
            let datagram = [UInt8](repeating: Fixed.patternByte, count: LabPlan.datagramBytes)
            for family in Family.allCases {
                let deadline = uptimeNanoseconds() + LabPlan.stepTimeoutNs
                guard let one = LabSocket.bound(family, .udp) else {
                    continue
                }
                defer { close(one.descriptor) }
                guard let two = LabSocket.bound(family, .udp) else {
                    continue
                }
                defer { close(two.descriptor) }
                guard LabSocket.join(one.descriptor, to: two.address), LabSocket.join(two.descriptor, to: one.address)
                else {
                    continue
                }
                run.note(.loopbackUDP, .udp, process: run.process, local: one.address, remote: two.address)
                run.note(.loopbackUDP, .udp, process: run.process, local: two.address, remote: one.address)
                for _ in 0 ..< LabPlan.datagrams {
                    guard LabSocket.send(one.descriptor, datagram, untilNs: deadline),
                          LabSocket.drain(two.descriptor, limit: datagram.count, untilNs: deadline) == datagram.count,
                          LabSocket.send(two.descriptor, datagram, untilNs: deadline),
                          LabSocket.drain(one.descriptor, limit: datagram.count, untilNs: deadline) == datagram.count
                    else {
                        break
                    }
                    record.completed += 1
                    record.bytes += UInt64(2 * datagram.count)
                }
            }
        }
    }

    private mutating func page(
        _ group: TrafficGroup, step name: StepName, fetch: (any LabSystem) -> PageFetch?
    ) {
        step(name, planned: 1) { run, record in
            guard let page = fetch(run.system) else {
                return
            }
            run.note(group, .tcp, process: run.process, local: page.local, remote: page.remote)
            record.completed = page.bytes > 0 ? 1 : 0
            record.bytes = UInt64(page.bytes)
        }
    }

    private mutating func lookups() {
        step(.lookups, planned: LabPlan.lookups) { run, record in
            for index in 0 ..< LabPlan.lookups {
                let name = LabPlan.lookupName(index, wallMs: run.report.started.wallMs)
                record.completed += run.system.lookUp(name) ? 1 : 0
            }
        }
    }

    /// Starts `count` children one after the other. Each makes one connection to the lab's server, whose other end
    /// says which port the child had.
    private mutating func children(_ kind: ChildKind, group: TrafficGroup, step name: StepName, count: Int) {
        step(name, planned: count) { run, record in
            guard let server = LabSocket.bound(.ipv4, .tcp) else {
                return
            }
            defer { close(server.descriptor) }
            for _ in 0 ..< count {
                let deadline = uptimeNanoseconds() + LabPlan.stepTimeoutNs
                guard let child = run.system.startChild(kind, port: server.address.port) else {
                    continue
                }
                run.truth.processes.append(TruthProcess(process: child.process, group: group))
                let bytes = run.serve(server.descriptor, server.address, child: child.process, group, until: deadline)
                let ending = child.finish(untilNs: deadline)
                record.bytes += UInt64(bytes)
                record.completed += bytes > 0 && ending == .succeeded ? 1 : 0
            }
        }
    }

    /// Takes the child's one connection, reads what it sends and answers it. Gives the bytes read.
    private mutating func serve(
        _ listener: Int32, _ address: SocketAddress, child: Int32, _ group: TrafficGroup, until deadline: UInt64
    ) -> Int {
        let connection = LabSocket.accept(listener, untilNs: deadline)
        guard connection >= 0 else {
            return 0
        }
        defer { close(connection) }
        guard let peer = LabSocket.remoteAddress(connection) else {
            return 0
        }
        note(group, .tcp, process: child, local: peer, remote: address)
        note(group, .tcp, process: process, local: address, remote: peer)
        guard LabSocket.wait(connection, for: Int16(POLLIN), untilNs: deadline) else {
            return 0
        }
        var buffer = [UInt8](repeating: 0, count: LabPlan.childBytes)
        let read = buffer.withUnsafeMutableBytes { recv(connection, $0.baseAddress, $0.count, 0) }
        guard read > 0, LabSocket.send(connection, LabPlan.childAnswer, untilNs: deadline) else {
            return 0
        }
        return read
    }
}

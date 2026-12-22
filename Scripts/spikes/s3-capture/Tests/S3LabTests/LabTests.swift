// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S3Lab
import S3Shared
import S3TestSupport
import Synchronization
import Testing

/// Stands in for everything the lab does outside its own process: no test sends anything off the Mac or starts a
/// program. A child is played by a connection from this process to the lab's server on 127.0.0.1.
private final class FakeSystem: LabSystem {
    struct Child: StartedChild {
        var process: Int32
        var connection: Int32

        func finish(untilNs deadline: UInt64) -> ChildEnding {
            let answer = LabSocket.drain(connection, limit: LabPlan.pageLimit, untilNs: deadline)
            close(connection)
            return answer == LabPlan.childAnswer.count ? .succeeded : .failed
        }
    }

    static let page = PageFetch(
        local: SocketAddress(bytes: [192, 0, 2, 10], port: 50000),
        remote: SocketAddress(bytes: [198, 51, 100, 20], port: 80), bytes: 1256
    )

    let startsChildren: Bool
    let names = Mutex<[String]>([])
    let childPorts = Mutex<[Int32: UInt16]>([:])

    init(startsChildren: Bool = true) {
        self.startsChildren = startsChildren
    }

    func pageOverSocket() -> PageFetch? {
        Self.page
    }

    func pageOverNetwork() -> PageFetch? {
        nil
    }

    func lookUp(_ name: String) -> Bool {
        names.withLock { $0.append(name) }
        return true
    }

    func startChild(_: ChildKind, port: UInt16) -> (any StartedChild)? {
        let deadline = uptimeNanoseconds() + LabPlan.stepTimeoutNs
        let connection = LabSocket.connect(to: .loopback(.ipv4, port: port), untilNs: deadline)
        guard startsChildren, connection >= 0, let local = LabSocket.localAddress(connection),
              LabSocket.send(connection, [UInt8](repeating: Fixed.patternByte, count: 1024), untilNs: deadline)
        else {
            close(connection)
            return nil
        }
        return childPorts.withLock { ports in
            let process = Int32(5000 + ports.count)
            ports[process] = local.port
            return Child(process: process, connection: connection)
        }
    }

    func networkQuality(started: (Int32) -> Void) -> NetworkQualityRecord {
        started(7000)
        return NetworkQualityRecord(ending: .succeeded, downlinkThousandths: 1)
    }
}

struct LabRunTests {
    @Test func `the known traffic is made whole, and the truth has both ends of every connection`() {
        let system = FakeSystem()
        var run = LabRun(.known, system: system, process: 4000)
        run.run()

        let steps = Dictionary(uniqueKeysWithValues: run.report.steps.map { ($0.step, $0) })
        #expect(run.report.steps.map(\.step) == [
            .loopbackTCP, .loopbackUDP, .pageSocket, .pageNetwork, .lookups, .shortChildren, .otherNameChild,
        ])
        for (step, record) in steps where step != .pageNetwork {
            #expect(record.completed == record.planned && record.planned > 0)
        }
        #expect(steps[.loopbackTCP]?.bytes == 4 * LabPlan.transferBytes)
        #expect(steps[.loopbackUDP]?.bytes == UInt64(4 * LabPlan.datagrams * LabPlan.datagramBytes))
        #expect(steps[.pageNetwork]?.completed == 0)
        #expect(steps[.shortChildren]?.planned == 40)

        let ends = Dictionary(grouping: run.truth.endpoints, by: \.group)
        #expect(ends.mapValues(\.count) == [
            .loopbackTCP: 4, .loopbackUDP: 4, .pageSocket: 1, .shortChild: 80, .otherNameChild: 2,
        ])
        let loopback = Family.allCases.map { SocketAddress.loopback($0, port: 0).bytes }
        for (group, all) in ends where group != .pageSocket {
            for end in all {
                #expect(loopback.contains(end.remoteAddress))
                // The other end of the same connection is there too.
                #expect(all.contains { $0.localPort == end.remotePort && $0.remotePort == end.localPort })
            }
        }
        // Each child's own port, as the child had it.
        let ports = system.childPorts.withLock { $0 }
        #expect(ports.count == 41)
        for (process, port) in ports {
            #expect(run.truth.endpoints.filter { $0.process == process }.map(\.localPort) == [port])
        }
        #expect(run.truth.processes.count == 42 && run.truth.processes[0] == TruthProcess(process: 4000, group: nil))
        #expect(ends[.pageSocket] == [TruthEndpoint(
            group: .pageSocket, process: 4000, transport: .tcp, localPort: 50000, remotePort: 80,
            remoteAddress: [198, 51, 100, 20]
        )])
    }

    @Test func `children that cannot start, or never connect, are counted and leave the run whole`() {
        var run = LabRun(.known, system: FakeSystem(startsChildren: false), process: 4000)
        run.run()
        let children = run.report.steps.first { $0.step == .shortChildren }
        #expect(children?.completed == 0 && children?.planned == 40)
        #expect(!run.truth.endpoints.contains { $0.group == .shortChild })
    }

    @Test func `the load is one large transfer and one run of the system's own tool`() {
        var run = LabRun(.load, system: FakeSystem(), process: 4000)
        #expect(run.bulkBytes == 268_435_456)
        run.bulkBytes = 1_000_000
        run.run()
        #expect(run.report.steps.map(\.step) == [.bulk] && run.report.steps[0].bytes == 2_000_000)
        #expect(run.truth.endpoints.map(\.group) == [.bulk, .bulk])
        #expect(run.truth.processes == [
            TruthProcess(process: 4000, group: nil), TruthProcess(process: 7000, group: .load),
        ])
        #expect(run.report.networkQuality?.ending == .succeeded)
    }

    @Test func `names looked up are new each run, and always under the public site`() {
        let system = FakeSystem()
        var run = LabRun(.known, system: system, process: 4000)
        run.run()
        let names = system.names.withLock { $0 }
        #expect(names.count == 5 && Set(names).count == 5)
        #expect(names.allSatisfy { $0.hasSuffix(".example.com") && $0.hasPrefix("s3-") })
        #expect(LabPlan.lookupName(0, wallMs: 1) != LabPlan.lookupName(0, wallMs: 2))
    }

    @Test func `what is asked of the public site is its page and no more`() {
        #expect(Array(LabPlan.pageRequest)
            == Array("GET / HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n".utf8))
        #expect(Fixed.publicHost == "example.com")
    }

    @Test func `a socket that takes connections or datagrams is on a loopback address`() throws {
        for family in Family.allCases {
            for transport in Transport.allCases {
                let socket = try #require(LabSocket.bound(family, transport))
                defer { close(socket.descriptor) }
                #expect(socket.address.bytes == SocketAddress.loopback(family, port: 0).bytes)
                #expect(socket.address.port > 0)
                #expect(LabSocket.localAddress(socket.descriptor) == socket.address)
            }
        }
    }
}

struct LabReportTests {
    @Test func `a report holds 64-bit numbers, Booleans and fixed cases only`() {
        var report = LabReport(command: .load)
        report.steps = [StepRecord(step: .bulk)]
        report.networkQuality = NetworkQualityRecord(
            ending: .succeeded, downlinkThousandths: 1, uplinkThousandths: 1, responsivenessThousandths: 1
        )
        #expect(ReportWalk.problems(in: report) == [])
    }

    @Test func `the command line is read strictly`() {
        #expect(LabArguments.parse(["known", "--truth", "t"]) == .run(.known, truth: "t"))
        #expect(LabArguments.parse(["load", "--truth", "t"]) == .run(.load, truth: "t"))
        #expect(LabArguments.parse(["child", "65535"]) == .child(port: 65535))
        for wrong in [
            [], ["known"], ["known", "--truth"], ["known", "--truth", ""], ["known", "t", "--truth"],
            ["known", "--truth", "t", "x"], ["other", "--truth", "t"], ["child"], ["child", "0"], ["child", "65536"],
            ["child", "+1"], ["child", "1", "2"], ["known", "--truth", String(repeating: "a", count: 1025)],
        ] {
            #expect(LabArguments.parse(wrong) == nil)
        }
    }

    @Test func `of what networkQuality writes, three numbers are kept`() {
        let text = #"{"dl_throughput": 95000000, "ul_throughput": 1.5, "responsiveness": "fast", "other": "en0"}"#
        let record = NetworkQualityOutput.record(of: Array(text.utf8))
        #expect(record.downlinkThousandths == 95_000_000_000 && record.uplinkThousandths == 1500)
        #expect(record.responsivenessThousandths == nil)
        for odd in [#"{"dl_throughput": 1e300}"#, #"{"dl_throughput": true, "#, "[1]", "", "\u{0}"] {
            #expect(NetworkQualityOutput.record(of: Array(odd.utf8)).downlinkThousandths == nil)
        }
        let long = [UInt8](repeating: 0x20, count: NetworkQualityOutput.byteLimit) + Array(text.utf8)
        #expect(NetworkQualityOutput.record(of: long).downlinkThousandths == nil)
    }
}

struct TruthFileTests {
    private static func path() -> String {
        FileManager.default.temporaryDirectory.appending(path: "s3-truth-tests-\(UUID().uuidString)").path
    }

    private static var truth: Truth {
        var truth = Truth()
        truth.processes = [TruthProcess(process: 1, group: nil), TruthProcess(process: 2, group: .load)]
        truth.endpoints = [TruthEndpoint(
            group: .bulk, process: 1, transport: .udp, localPort: 1, remotePort: 65535, remoteAddress: [127, 0, 0, 1]
        )]
        return truth
    }

    @Test func `the truth is read back as it was written, by its owner only, and never written over`() throws {
        let path = Self.path()
        defer { unlink(path) }
        #expect(!TruthFile.exists(at: path))
        #expect(throws: TruthFile.Failure.missing) { try TruthFile.read(path) }
        try TruthFile.write(Self.truth, to: path)
        #expect(try TruthFile.read(path) == Self.truth)
        var facts = stat()
        #expect(stat(path, &facts) == 0 && facts.st_mode & 0o777 == 0o600)
        #expect(throws: TruthFile.Failure.exists) { try TruthFile.write(Truth(), to: path) }
        #expect(try TruthFile.read(path) == Self.truth)
        #expect(!TruthFile.exists(at: path + ".part"))
    }

    @Test func `a file that is no sound truth is refused`() throws {
        let path = Self.path()
        defer { unlink(path) }
        func write(_ bytes: [UInt8]) throws {
            unlink(path)
            try NewFile.write(bytes, to: path)
        }
        func encoded(_ change: (inout Truth) -> Void) throws -> [UInt8] {
            var truth = Self.truth
            change(&truth)
            return try Array(JSONEncoder().encode(truth))
        }
        for bytes in try [
            [], Array("{}".utf8), encoded { $0.format = 2 }, encoded { $0.processes[0].process = 0 },
            encoded { $0.endpoints[0].remoteAddress = [1, 2, 3] }, encoded { $0.endpoints[0].localPort = 0 },
            encoded { $0.processes = [TruthProcess](repeating: $0.processes[0], count: TruthFile.entryLimit + 1) },
            [UInt8](repeating: 0x20, count: TruthFile.byteLimit + 1),
        ] {
            try write(bytes)
            #expect(throws: TruthFile.Failure.refused) { try TruthFile.read(path) }
        }
        // A link is not followed, wherever it leads.
        let link = Self.path()
        defer { unlink(link) }
        try write(encoded { _ in })
        #expect(symlink(path, link) == 0)
        #expect(TruthFile.exists(at: link))
        #expect(throws: TruthFile.Failure.refused) { try TruthFile.read(link) }
        #expect(throws: TruthFile.Failure.exists) { try TruthFile.write(Truth(), to: link) }
    }
}

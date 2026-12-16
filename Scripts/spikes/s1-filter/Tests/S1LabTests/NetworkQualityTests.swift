// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Lab
@testable import S1Shared
import Testing

/// `nq` keeps numbers of a fixed list of keys and nothing else. The tool is never run here: a runner stands in for it
/// and hands back fixed output, made up, with text and names of the kinds the real output may hold.
struct NetworkQualityTests {
    /// Output of the shape `networkQuality -c` gives, made up, with text in places where the real one has some.
    static let fixture = Data("""
    {"base_rtt": 21.5, "dl_flows": 12, "dl_throughput": 123456789, "ul_flows": 8, "ul_throughput": 23456789,
     "responsiveness": 1234.75, "dl_responsiveness": 1500, "ul_responsiveness": 900,
     "test_endpoint": "made-up-server.example.net", "interface_name": "en9", "os_version": "Made-up OS 99",
     "start_date": "1/1/2099, 00:00:00", "end_date": "1/1/2099, 00:00:20",
     "il_h2_req_resp": [10, 11], "experimental": {"name": "made-up.example.org", "value": 5}}
    """.utf8)

    struct FixedRunner: NetworkQuality.Runner {
        var result: BoundedProcess.Result
        func run() -> BoundedProcess.Result {
            result
        }
    }

    static func value(_ run: NetworkQualityRun, _ key: NetworkQualityKey) -> NetworkQualityValue? {
        run.values.first { $0.key == key }
    }

    @Test func `the kept keys give their numbers in thousandths, and the rest are only counted`() {
        let run = NetworkQuality.parse(Array(Self.fixture))
        #expect(run.outcome == .completed)
        #expect(run.values.count == NetworkQualityKey.allCases.count)
        #expect(Self.value(run, .baseRTT) == NetworkQualityValue(key: .baseRTT, present: true, thousandths: 21500))
        #expect(Self.value(run, .downlinkThroughput)?.thousandths == 123_456_789_000)
        #expect(Self.value(run, .responsiveness)?.thousandths == 1_234_750)
        #expect(run.otherKeys == 7)
        #expect(run.rejectedValues == 0)
    }

    @Test func `no text of the tool's output reaches the report, only numbers and case names`() throws {
        var report = LabReportTests.full
        report.networkQuality = NetworkQuality.run(
            runs: 2, runner: FixedRunner(result: BoundedProcess.Result(ending: .exited(0), output: Array(Self.fixture)))
        )
        let data = try #require(Lab.json(report))
        let text = try #require(String(bytes: data, encoding: .utf8))
        for leaked in ["made-up-server", "example", "en9", "Made-up OS", "2099", "il_h2_req_resp", "experimental"] {
            #expect(!text.contains(leaked), "\(leaked)")
        }
        let object = try JSONSerialization.jsonObject(with: data)
        #expect(Set(LabSchemaWalker.strings(in: object)).isSubset(of: LabReportTests.caseNames))
        #expect(LabSchemaWalker.problems(in: report, named: "LabReport").isEmpty)
        // The numbers that are not kept (the lists' and the object's) do not reach it either.
        #expect(!LabSchemaWalker.numbers(in: object).contains(11))
    }

    @Test func `a kept key that holds text, a Boolean, a list or a huge number is rejected, not kept`() {
        let output = Data("""
        {"base_rtt": "21 ms", "dl_flows": true, "ul_flows": [1], "dl_throughput": 1e300, "ul_throughput": 5}
        """.utf8)
        let run = NetworkQuality.parse(Array(output))
        #expect(run.rejectedValues == 4)
        #expect(run.values.filter(\.present).map(\.key) == [.uplinkThroughput])
        #expect(run.values.allSatisfy { $0.present || $0.thousandths == 0 })
    }

    @Test func `output that is not one JSON object gives no values`() {
        for output in ["made-up-server.example.net 123", "[1, 2]", "", "{\"base_rtt\": 1"] {
            let run = NetworkQuality.parse(Array(output.utf8))
            #expect(run.outcome == .notJSON)
            #expect(run.values.isEmpty)
        }
    }

    @Test func `each way a run can end has its outcome, and only an exit reads the output`() {
        let cases: [(BoundedProcess.Ending, NetworkQualityOutcome)] = [
            (.notStarted, .notStarted), (.timedOut, .timedOut), (.outputTooLarge, .outputTooLarge),
            (.signalled, .exitedWithFailure), (.exited(1), .exitedWithFailure), (.exited(0), .completed),
        ]
        for (ending, outcome) in cases {
            let run = NetworkQuality.record(of: BoundedProcess.Result(ending: ending, output: Array(Self.fixture)))
            #expect(run.outcome == outcome, "\(ending)")
            #expect(run.values.isEmpty == (outcome != .completed && ending != .exited(1)), "\(ending)")
        }
    }

    @Test func `the number of runs is held to its range`() {
        let runner = FixedRunner(result: BoundedProcess.Result(ending: .timedOut))
        #expect(NetworkQuality.run(runs: 5, runner: runner).runs.count == 5)
        #expect(NetworkQuality.run(runs: 99, runner: runner).runs.count == NetworkQuality.maximumRuns)
        #expect(NetworkQuality.run(runs: 0, runner: runner).runs.count == 1)
    }

    @Test func `the program and its arguments are fixed`() {
        #expect(NetworkQuality.executable.path == "/usr/bin/networkQuality")
        #expect(NetworkQuality.arguments == ["-c"])
    }
}

/// The bounded read under `nq`, on a pipe made here: no program is run.
struct BoundedReadTests {
    static func pipe() throws -> (read: Int32, write: Int32) {
        var ends: [Int32] = [0, 0]
        try #require(Darwin.pipe(&ends) == 0)
        return (ends[0], ends[1])
    }

    @Test func `it reads everything up to the end`() throws {
        let ends = try Self.pipe()
        defer { close(ends.read) }
        let bytes = [UInt8](repeating: 7, count: 40000)
        let written = bytes.withUnsafeBytes { Darwin.write(ends.write, $0.baseAddress, $0.count) }
        close(ends.write)
        #expect(written == 40000)
        let result = BoundedRead.read(ends.read, limit: 65536, untilNs: uptimeNanoseconds() + Nanoseconds.second)
        #expect(result == BoundedRead.Result(bytes: bytes, tooLarge: false, ended: true))
    }

    @Test func `more than the limit gives nothing, and says so`() throws {
        let ends = try Self.pipe()
        defer { close(ends.read) }
        let bytes = [UInt8](repeating: 7, count: 2000)
        _ = bytes.withUnsafeBytes { Darwin.write(ends.write, $0.baseAddress, $0.count) }
        close(ends.write)
        let result = BoundedRead.read(ends.read, limit: 1000, untilNs: uptimeNanoseconds() + Nanoseconds.second)
        #expect(result == BoundedRead.Result(bytes: [], tooLarge: true, ended: false))
    }

    @Test func `a writer that never ends is left at the deadline`() throws {
        let ends = try Self.pipe()
        defer {
            close(ends.read)
            close(ends.write)
        }
        let began = uptimeNanoseconds()
        let result = BoundedRead.read(ends.read, limit: 1000, untilNs: began + 50 * Nanoseconds.millisecond)
        let took = uptimeNanoseconds() - began
        #expect(result == BoundedRead.Result())
        #expect(took >= 50 * Nanoseconds.millisecond)
        #expect(took < 2 * Nanoseconds.second)
    }
}

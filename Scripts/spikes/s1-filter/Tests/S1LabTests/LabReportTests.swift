// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Lab
@testable import S1Shared
import Testing

/// The lab's report holds numbers, Booleans and fixed cases only, like the filter's: these tests fail if a field of
/// any other kind is added, and if its JSON holds any text but a case name.
struct LabReportTests {
    static let caseNames: Set<String> = Set(
        [
            LabCommandName.allCases.map(\.rawValue),
            LabOutcome.allCases.map(\.rawValue),
            ConnectOutcome.allCases.map(\.rawValue),
            LabName.allCases.map(\.rawValue),
            TransferOutcome.allCases.map(\.rawValue),
            Family.allCases.map(\.rawValue),
            Transport.allCases.map(\.rawValue),
            BurstTarget.allCases.map(\.rawValue),
            ChildOutcome.allCases.map(\.rawValue),
            NetworkQualityKey.allCases.map(\.rawValue),
            NetworkQualityOutcome.allCases.map(\.rawValue),
            XPCProbeOutcome.allCases.map(\.rawValue),
            HoldEnd.allCases.map(\.rawValue),
            HoldOutcome.allCases.map(\.rawValue),
        ].joined()
    )

    /// A report with every optional set and every array filled, so that the walk sees every field.
    static var full: LabReport {
        var histogram = Log2Histogram()
        histogram.record(1500)
        var report = LabReport(
            command: .names, outcome: .completed, started: ClockReading(wallMs: 1, continuousNs: 2, uptimeNs: 3),
            ended: ClockReading(wallMs: 4, continuousNs: 5, uptimeNs: 6), system: OSVersionRecord(major: 27, minor: 2)
        )
        report.names = NamesRecord(timeoutMs: 10, cases: [NameCaseRecord(name: .socketName, outcome: .ready)])
        report.loopback = LoopbackRecord(
            port: Int(LabFixed.port), transfers: [TransferRecord(family: .ipv6, transport: .udp, outcome: .completed)]
        )
        report.burst = BurstRecord(
            target: .remote, ratePerSecond: 2, seconds: 1, timeoutMs: 5, latency: histogram.record,
            bySecond: [BurstSecond(second: 0, started: 2)]
        )
        report.roundTrips = RoundTripRecord(timeoutMs: 2, series: [RoundTripSeries(latency: histogram.record)])
        report.spawn = SpawnRecord(planned: 1, childNs: histogram.record)
        report.networkQuality = NetworkQualityRecord(runs: [
            NetworkQualityRun(outcome: .completed, values: [NetworkQualityValue(key: .baseRTT, present: true)]),
        ])
        report.xpcProbe = XPCProbeRecord(outcome: .refused, elapsedNs: 7)
        report.hold = HoldRecord(
            .make(remote: false, seconds: 5), target: .loopback,
            began: ClockReading(wallMs: 7, continuousNs: 8, uptimeNs: 9),
            connections: [HoldConnection(
                family: .ipv4, idle: false, firstToClose: .server, outcome: .lived, errorCode: 54, exchangesPlanned: 51,
                serverReceivedBytes: 1024, serverSentBytes: 1024, otherEndSawClose: true
            )]
        )
        return report
    }

    @Test func `every field of a lab report is a number, a Boolean, a fixed case or such a record`() {
        let problems = LabSchemaWalker.problems(in: Self.full, named: "LabReport")
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test func `the walk catches text in a lab record`() {
        struct Leaky: ReportRecord {
            var count = 1
            var host = LabFixed.socketName
        }
        #expect(LabSchemaWalker.problems(in: Leaky(), named: "Leaky") == ["Leaky.host is text"])
    }

    @Test func `the JSON of a lab report holds no text but case names`() throws {
        let data = try #require(Lab.json(Self.full))
        let texts = try LabSchemaWalker.strings(in: JSONSerialization.jsonObject(with: data))
        #expect(!texts.isEmpty)
        #expect(Set(texts).subtracting(Self.caseNames).isEmpty, "\(Set(texts).subtracting(Self.caseNames).sorted())")
        // One line, as the lab prints it.
        #expect(data.last == UInt8(ascii: "\n"))
        #expect(data.dropLast().allSatisfy { $0 != UInt8(ascii: "\n") })
    }

    @Test func `a lab report reads back as it was written`() throws {
        let data = try #require(Lab.json(Self.full))
        #expect(try JSONDecoder().decode(LabReport.self, from: data) == Self.full)
    }

    @Test func `no case name of the lab is a host name, an address or a path`() {
        for name in Self.caseNames {
            #expect(!name.contains("."), "\(name)")
            #expect(!name.contains("/"), "\(name)")
            #expect(!name.contains(":"), "\(name)")
        }
    }
}

/// The schema walk of `ReportSchemaTests`, for the lab's report: every field must be a number, a Boolean, a case of
/// an enumeration whose cases carry nothing, or a record of those. Every optional in the value walked must be set and
/// every array non-empty.
enum LabSchemaWalker {
    static func problems(in value: Any, named name: String) -> [String] {
        var found: [String] = []
        walk(value, path: name, into: &found)
        return found
    }

    private static func isAllowedLeaf(_ value: Any) -> Bool {
        if value is Bool || value is Int || value is Int32 || value is Int64 || value is UInt32 || value is UInt64 {
            return true
        }
        guard let fixed = value as? any ReportEnum else {
            return false
        }
        return carriesNothing(fixed)
    }

    private static func carriesNothing<E: ReportEnum>(_ value: E) -> Bool {
        func plainCase(_ value: Any) -> Bool {
            let mirror = Mirror(reflecting: value)
            return mirror.displayStyle == .enum && mirror.children.isEmpty
        }
        return plainCase(value) && E.allCases.allSatisfy { plainCase($0) }
    }

    private static func walk(_ value: Any, path: String, into found: inout [String]) {
        if isAllowedLeaf(value) {
            return
        }
        if value is String || value is Substring || value is Character {
            found.append("\(path) is text")
            return
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            guard let child = mirror.children.first else {
                found.append("\(path) is nil in the sample: set it, so the walk can see inside")
                return
            }
            walk(child.value, path: path, into: &found)
        case .collection:
            if mirror.children.isEmpty {
                found.append("\(path) is empty in the sample: fill it, so the walk can see inside")
            }
            for (index, child) in mirror.children.enumerated() {
                walk(child.value, path: "\(path)[\(index)]", into: &found)
            }
        case .struct where value is any ReportRecord:
            for child in mirror.children {
                walk(child.value, path: path + "." + (child.label ?? "?"), into: &found)
            }
        default:
            found.append("\(path) is a \(type(of: value)), which a report may not hold")
        }
    }

    /// Every string value in a decoded JSON object, keys excluded.
    static func strings(in object: Any) -> [String] {
        switch object {
        case let text as String: [text]
        case let array as [Any]: array.flatMap { strings(in: $0) }
        case let dictionary as [String: Any]: dictionary.values.flatMap { strings(in: $0) }
        default: []
        }
    }

    /// Every number in a decoded JSON object, as whole numbers.
    static func numbers(in object: Any) -> Set<Int64> {
        switch object {
        case let number as NSNumber: [number.int64Value]
        case let array as [Any]: array.reduce(into: Set<Int64>()) { $0.formUnion(numbers(in: $1)) }
        case let dictionary as [String: Any]: dictionary.values
            .reduce(into: Set<Int64>()) { $0.formUnion(numbers(in: $1)) }
        default: []
        }
    }
}

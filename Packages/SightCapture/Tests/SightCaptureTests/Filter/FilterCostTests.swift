// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Measures what putting a filter to many records costs. It is only meaningful in a release build, so it runs only
/// when asked for:
///
///     SIGHT_MEASURE=filter swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightCapture --filter FilterCostTests
///
/// The results are printed; the figures in docs/engineering/filter-language.md §11.6 come from this test.
struct FilterCostTests {
    static let isAsked = ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "filter"

    /// As many connections as the X4 frame lists.
    static let records: [FilterConnection] = (0 ..< 10412).map { index in
        var facts = SampleConnection.facts()
        facts.pid = .known(Int32(1 + index % 400))
        facts.processName = .known(ObservedString("process-\(index % 97)"))
        facts.hostName = .known(ObservedString("host-\(index % 511).example.com"))
        facts.farPort = .known(.one(UInt16(index % 1024)))
        return facts
    }

    /// Prints the middle of eleven runs, in processor time.
    static func measure(_ name: String, _ filter: String, _ records: [FilterConnection]) throws {
        let evaluator = try FilterEvaluator(Filter(parsing: filter, for: .connections))
        var count = FilterCount()
        let times = (0 ..< 11).map { _ in processorTime { count = evaluator.count(records) } }.sorted()
        #expect(count.total == records.count)
        print("== \(name): \(times[5]) for \(count.total) records, \(count.matching) matching")
    }

    @Test(.enabled(if: isAsked))
    func `the cost of a match count`() throws {
        try Self.measure("two terms", "actor:\"Claude Code\" sent:>1KB", Self.records)
        try Self.measure("a host and everything under it", "host:*.example.com", Self.records)
        try Self.measure("plain text", "example", Self.records)
        let terms = (0 ..< 64).map { index in
            ["host:h\(index).example", "process:*z\(index)*", "word\(index)", "port:\(2000 + index)"][index % 4]
        }
        try Self.measure("64 terms, none matching", terms.joined(separator: " or "), Self.records)
        var hostile = SampleConnection.facts()
        hostile.processName = .known(ObservedString(String(repeating: "a", count: 4096)))
        let value = "process:*" + String(repeating: "a", count: 2047) + "b*"
        try Self.measure("a 4,096-byte name made to be slow", value, Array(repeating: hostile, count: 1000))
    }

    /// What a packet costs once it is decoded: reading its facts, then a filter over them.
    @Test(.enabled(if: isAsked))
    func `the cost of reading packets`() throws {
        let connection = SampleConnection.facts()
        let trees = (0 ..< Self.records.count).map { index in
            let there = Endpoint(address: Endpoint.there.address, port: UInt16(index % 1024))
            return decode(Between.segment(.here, there, [UInt8](repeating: 7, count: 100)))
        }
        var packets: [FilterPacket] = []
        let times = (0 ..< 11).map { _ in
            processorTime {
                packets = trees.map { FilterPacket($0, direction: .outbound, connection: connection) }
            }
        }.sorted()
        print("== reading a packet's facts: \(times[5]) for \(packets.count) packets")
        let evaluator = try FilterEvaluator(Filter(parsing: "port:443 protocol:tcp", for: .packets))
        var count = FilterCount()
        let counted = (0 ..< 11).map { _ in processorTime { count = evaluator.count(packets) } }.sorted()
        #expect(count.total == packets.count)
        print("== a port and a protocol: \(counted[5]) for \(count.total) packets, \(count.matching) matching")
    }
}

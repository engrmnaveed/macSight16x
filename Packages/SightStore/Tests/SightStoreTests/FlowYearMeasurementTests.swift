// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a year of hour roll-ups takes in the file, with what is kept as long beside them. It takes some minutes and
/// runs only when asked for:
///
///     SIGHT_MEASURE=flow-year swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter FlowYearMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §15.10.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flow-year"))
struct FlowYearMeasurementTests {
    @Test(.timeLimit(.minutes(30)), arguments: [
        RolledDay.ordinary(services: 0, hasBytes: false), .ordinary(services: 5, hasBytes: true),
        .large(services: 0, hasBytes: false), .large(services: 5, hasBytes: true),
    ])
    func `a year of hours`(day: RolledDay) async throws {
        let year = try await RolledYear(day)
        let sizes = try await year.sizes()
        #expect(sizes.hours == day.rowsAnHour * day.hours * RolledYear.days)
        let hours = sizes.bytes["flow_hour"] ?? 0
        let sessions = sizes.bytes["session"] ?? 0
        try StoreMeasurementTests.report("""
        \(day.name) day, \(day.services) services each: \(sizes.hours) hour rows, \(hours) bytes, \
        \(hours / sizes.hours) a row; \(sizes.sessions) sessions, \(sessions) bytes, \(sessions / sizes.sessions) a \
        row; coverage \(sizes.bytes["flow_coverage"] ?? 0) bytes; the file \
        \(StoreMeasurementTests.size(year.fixture.flows.database.url))
        """)
    }

    /// The year is made up from what an hour of the day is taken to count. Here the day goes through the store and its
    /// jobs, connection by connection, and is held to the same number of rows.
    @Test(.timeLimit(.minutes(30)), arguments: [
        RolledDay.ordinary(services: 0, hasBytes: false), .large(services: 0, hasBytes: false),
    ])
    func `one such day as the jobs make it`(day: RolledDay) async throws {
        let fixture = try await FlowStoreFixture.make()
        let apps = try (0 ..< day.apps).map { try Made.app(named: "Example App \($0)", 5000 + Int32($0)) }
        var number = 0
        for hour in 0 ..< day.hours {
            let sessions = try (0 ..< day.sessions).map {
                try Made.agent(Made.root(Int32(10000 + hour * day.sessions + $0)), process: nil)
            }
            let actors = apps + sessions
            var changes: [FlowChange] = []
            for index in 0 ..< day.connections {
                var flow = try MadeFlow(1, actors[index % actors.count])
                flow.identifier = Made.id(number)
                flow.remote = .known(index / actors.count % 2 == 0
                    ? Made.address(UInt8(index % 250)) : Endpoint(address: .ipv4(127, 0, 0, 1), port: 8080))
                flow.firstSeen = Double(hour * 3600) + Double(index) * 3600 / Double(day.connections)
                flow.lastSeen = flow.firstSeen
                try changes.append(flow.opened(fixture.looks))
                number += 1
            }
            for start in stride(from: 0, to: changes.count, by: 2000) {
                try await fixture.store.write(FlowBatch(changes: Array(changes[start...].prefix(2000))))
            }
            try await fixture.store.runJobs(at: Made.time(Double(hour + 1) * 3600))
        }
        let made = try await fixture.rows("SELECT count(*), sum(connections) FROM flow_hour")
        #expect(made == [["\(day.rowsAnHour * day.hours)", "\(number)"]])
        let bytes = try await fixture.rows("""
        SELECT sum(pgsize) FROM dbstat WHERE name IN ('flow_hour', 'flow_hour_key')
        """)
        StoreMeasurementTests.report("\(day.name) day through the store: \(made) hour rows and connections, \(bytes)")
    }
}

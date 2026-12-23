// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// What a day of a made-up life left once its work was done. Everything is in days.
struct LivedDay {
    let day: Int
    /// The days, in order, whose connection was stored under the right clock and still is.
    let stored: [Int]
    /// How much later than the right time the time is from which ages are measured, below 0 where it is earlier.
    let ahead: Double

    /// How long ago the oldest of those connections ended.
    var oldest: Double {
        stored.first.map { Double(day - $0) + LivedRun.work - LivedRun.connection } ?? 0
    }
}

extension FlowStoreFixture {
    /// Lives through some runs. Each of their days has one short connection of its own, unless none is to be stored,
    /// and its work twenty hours after that. Each run ends when the next begins, as far as it was read.
    @discardableResult
    func live(_ runs: [LivedRun], storing: Bool = true) async throws -> [LivedDay] {
        var left: [LivedDay] = []
        for lived in runs {
            try await endRuns()
            let run = try FlowRun(
                capabilities: .contentFilter(watchOnly: true),
                started: Made.time(Double(lived.days.lowerBound + lived.ahead) * Self.day),
                streamOffset: 0,
                offsetSettled: true
            )
            let id = try await store.openRun(run)
            for day in lived.days {
                let shown = Double(day + lived.ahead) * Self.day
                if storing {
                    // Those of a wrong clock are a minute later in their day, by which they are told from the others.
                    try await store(connectionAt: shown + LivedRun.made + (lived.ahead == 0 ? 0 : 60), of: id)
                }
                let work = shown + LivedRun.work * Self.day
                try await store.write(FlowBatch(runs: [
                    FlowRunProgress(run: id, of: run, readThrough: Made.time(work), latestLook: nil, ended: nil),
                ]))
                try await runDay(at: work)
                let ahead = try await reference() / Self.day - Double(day) - LivedRun.work
                try await left.append(LivedDay(day: day, stored: daysStored(), ahead: ahead))
            }
        }
        return left
    }

    /// Ends the run that was going on, as the pipeline does at the next start.
    func endRuns() async throws {
        let open = try await store.unfinishedRuns().filter { ![looks, exact].contains($0.id) }
        try await store.write(FlowBatch(runs: open.map { record in
            let end = record.progress.readThrough
            return try FlowRunProgress(run: record.id, of: record.run, readThrough: end, latestLook: nil, ended: end)
        }))
    }

    /// Stores a connection that came and went at a time, in seconds after the hour.
    func store(connectionAt second: Double, of run: FlowRunID) async throws {
        var flow = try MadeFlow.exact().ended(at: second)
        flow.firstSeen = second
        flow.lastSeen = second
        flow.identifier = try await Made.id(100_000 + number("SELECT next_rev FROM flow_progress"))
        try await store.write(FlowBatch(changes: [flow.opened(run)]))
    }

    /// The days whose connection was stored under the right clock and still is.
    func daysStored() async throws -> [Int] {
        try await flows.pool.read { connection in
            let since = try Int.fetchAll(connection, sql: """
            SELECT CAST(first_seen - \(FlowRows.start) AS INTEGER) FROM flow
            WHERE end_time IS NOT NULL ORDER BY first_seen
            """)
            return since.map { $0 - Int(LivedRun.made) }.filter { $0 % 86400 == 0 }.map { $0 / 86400 }
        }
    }

    /// The time ages are measured from, in seconds after the hour.
    func reference() async throws -> Double {
        let stored = try await flows.pool.read {
            try Double.fetchOne($0, sql: "SELECT retention_reference FROM flow_progress")
        }
        return try #require(stored) - FlowRows.start
    }
}

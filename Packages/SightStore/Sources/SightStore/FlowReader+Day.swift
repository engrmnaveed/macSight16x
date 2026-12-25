// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

extension FlowReader {
    /// The most sessions that are read of a day, which no ordinary day has. A day with more says so.
    static let sessionsOfDay = 2000

    /// What is stored of the day that began at a time but its connections. `runsBefore` is the last run from before
    /// this start of Sight (`StoreLife.runsBefore`), or `nil` before store time's first step. This start has opened
    /// none by then, so none is said to be of it.
    func frame(ofDayFrom start: Date, runsBefore: Int64?) throws -> FlowDayFrame {
        let day = start ..< max(start, .distantFuture)
        let looked = try looked(over: day)
        let interval = try connection.cachedStatement(sql: StoreSQL.longestInterval)
        var intervals: [FlowRunID: Duration] = [:]
        for run in looked.runs.values {
            let row = try FlowRow.fetchOne(interval, ["run": run.id.rawValue, "start": start.stored])
            let milliseconds: Int64? = try row?.optional("interval_ms")
            intervals[run.id] = milliseconds.map { .milliseconds($0) }
        }
        let earliest = try connection.cachedStatement(sql: StoreSQL.earliestRun)
        let clock = try connection.cachedStatement(sql: StoreSQL.clockSkew)
        return try FlowDayFrame(
            runs: looked.runs.values,
            runsOfThisStart: Set(looked.runs.values.map(\.id).filter { $0.rawValue > runsBefore ?? .max }),
            longestIntervals: intervals,
            gaps: looked.gaps.values.flatMap(\.self),
            unreadable: looked.runs.unreadable + looked.gaps.unreadable,
            earliestRun: FlowRow.fetchOne(earliest, [:])?.optionalTime("started"),
            sessions: sessions(during: day, limit: Self.sessionsOfDay),
            lastErased: lastErased(),
            clockAhead: FlowRow.fetchOne(clock, [:])?.optional("clock_skew") ?? 0
        )
    }
}

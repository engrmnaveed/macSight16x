// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore
import SightFlows
import SightNet

/// From when to when one run of Sight watched connections, by its own record, in Unix seconds. It is what the retention
/// has to tell a Mac on which Sight was off from a clock that is wrong (store.md §15.11).
///
/// Between the two times that long did pass: they are counted on a clock that nobody can set. Only the first of them
/// was taken from the Mac's clock. So a run is wrong as a whole or not at all.
struct FlowRunTimes: Equatable {
    /// How long the clock must have shown time going by before its word is taken: a run that began less long ago says
    /// nothing by itself.
    static let proof: Double = 28 * 86400

    /// How long Sight may have been off for a run to be believed because the one before it was. It is a little over a
    /// week, for a Mac that is used once a week. A clock that is ahead by no more looks just the same.
    static let longestPause: Double = 8 * 86400

    /// Which provider was read. Its runs follow one another; those of two providers overlap.
    let source: Int64
    let started: Double
    let readThrough: Double

    /// A later run can correct an earlier clock that was far ahead. If that correction cannot be read, trust
    /// nothing before it from any provider. A query failure still stops the job.
    static func stored(_ connection: Database) throws -> [FlowRunTimes] {
        let statement = try connection.cachedStatement(sql: StoreSQL.retentionRuns)
        var runs: [FlowRunTimes] = []
        var unreadable = false
        try FlowRow.forEach(statement, [:]) { row in
            do {
                let started: Double = try row.value("started")
                let through: Double = try row.value("read_through")
                guard let source: ConnectionProviderID = try row.codedIfKnown("source"),
                      started.isFinite, through.isFinite, through >= started
                else { throw FlowRowRefusal.malformed }
                runs.append(FlowRunTimes(source: source.code, started: started, readThrough: through))
            } catch is FlowRowRefusal {
                runs.removeAll(keepingCapacity: true)
                unreadable = true
            }
        }
        if unreadable {
            FlowStore.log.error("Retention skipped unreadable runs (FlowRowRefusal)")
        }
        return runs
    }

    /// A time that has come, whatever the clock shows now, or `nil` when no run says so. The runs are in the order in
    /// which they were begun, so a run that a wrong clock put far ahead is passed over by those that came after it.
    static func vouchedTime(by runs: [FlowRunTimes], at time: Double) -> Double? {
        var known: [Int64: Double] = [:]
        for run in runs {
            let isNearLast = known[run.source].map { run.started <= $0 + longestPause } ?? false
            if run.started <= time - proof || isNearLast {
                known[run.source] = run.readThrough
            }
        }
        guard let latest = known.values.max() else { return nil }
        return time <= latest + longestPause ? time : latest
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// Sealing, downsampling, retention and erasing. Each job is one transaction, safe to run again after a crash.
extension MetricsStore {
    /// How many days one pull downsamples at most, so catching up never makes one long pause.
    static let daysPerPull = 7

    /// The furthest one retention run moves its reference past the previous one.
    static let retentionStep: Int64 = 2 * 86400

    /// Runs whichever jobs are due, by store time, for as long as a wait for the writer allows, if one is given.
    func runJobs(at time: Date, within wait: WriterWait?) async throws(StoreError) {
        let seconds = Int64(time.timeIntervalSince1970.rounded(.down))
        try await sealIfDue(at: seconds, within: wait)
        try await downsampleIfDue(at: seconds, within: wait)
        try await retainIfDue(at: seconds, within: wait)
    }

    /// Every six hours of store time, moves the minutes before then from the time-ordered table into the
    /// series-ordered one.
    func sealIfDue(at time: Int64, within wait: WriterWait? = nil) async throws(StoreError) {
        guard let stored = progress else { return }
        let boundary = floorDivide(time, 21600) * 21600
        guard boundary > stored.movedThrough ?? Int64.min else { return }
        var next = stored
        next.movedThrough = boundary
        _ = try await transaction("seal", from: stored, to: next, within: wait) { connection in
            try connection.execute(sql: StoreSQL.moveToSealed, arguments: [boundary])
            try connection.execute(sql: StoreSQL.recentDeleteBefore, arguments: [boundary])
        }
    }

    /// Adds each finished UTC day to the fifteen-minute and hourly tiers, an hour after the day ends by store time, so
    /// minutes judged quiet late still count.
    func downsampleIfDue(at time: Int64, within wait: WriterWait? = nil) async throws(StoreError) {
        guard var stored = progress, var day = try await firstDayToDownsample(stored) else { return }
        var days = 0
        while day + 86400 + 3600 <= time, days < Self.daysPerPull {
            let start = day
            var next = stored
            next.downsampledThrough = day + 86400
            guard try await transaction("downsample", from: stored, to: next, within: wait, { connection in
                try Self.downsample(day: start, in: connection)
            }) else { return }
            stored = next
            day += 86400
            days += 1
        }
    }

    private func firstDayToDownsample(_ progress: StoreProgress) async throws(StoreError) -> Int64? {
        if let through = progress.downsampledThrough {
            return through
        }
        let earliest: Int64?
        do {
            earliest = try await database.pool.read { connection in
                let sealed = try Int64.fetchOne(connection, sql: StoreSQL.earliestSealedMinute)
                let recent = try Int64.fetchOne(connection, sql: StoreSQL.earliestRecentMinute)
                return [sealed, recent].compactMap(\.self).min()
            }
        } catch {
            throw .writeFailed
        }
        return earliest.map { floorDivide($0, 86400) * 86400 }
    }

    /// Writes one day's fifteen-minute and hourly rows from its minutes. A quiet minute that a gap of its source
    /// overlaps counts as missing, as it reads at minute resolution.
    static func downsample(day: Int64, in connection: Database) throws {
        let quarter = try connection.cachedStatement(sql: StoreSQL.quarterReplace)
        let hour = try connection.cachedStatement(sql: StoreSQL.hourReplace)
        var gapsBySource: [String: [ObservationGap]] = [:]
        for row in try Row.fetchAll(connection, sql: StoreSQL.seriesWithSource) {
            let series: Int64 = row[0]
            let source: String = row[1]
            let minutes = try HistoryReader.minutes(of: series, from: day, to: day + 86400, in: connection)
            guard !minutes.isEmpty else { continue }
            if gapsBySource[source] == nil {
                gapsBySource[source] = try HistoryReader.gaps(of: source, from: day, to: day + 86400, in: connection)
            }
            let counted = MinuteRow.droppingQuietUnderGaps(minutes, gaps: gapsBySource[source] ?? [])
            for row in CoarseRow.combine(counted, every: 900) {
                try quarter.execute(arguments: row.arguments(series: series))
            }
            for row in CoarseRow.combine(counted, every: 3600) {
                try hour.execute(arguments: row.arguments(series: series))
            }
        }
    }

    /// Once a UTC day of store time, deletes what is past its retention. The coarse tiers and gaps are measured from a
    /// reference that never goes back and moves at most two days a run, so even a store time taken from a wrong clock
    /// at a start cannot erase much at once. Minutes are measured from store time itself, so the minute table stays
    /// bounded whatever the clock does, and are never deleted before their day has been downsampled: what goes is
    /// detail the coarse tiers already hold.
    func retainIfDue(at time: Int64, within wait: WriterWait? = nil) async throws(StoreError) {
        guard let stored = progress else { return }
        let today = floorDivide(time, 86400) * 86400
        guard today > stored.retainedOn ?? Int64.min else { return }
        let previous = stored.retentionReference.map { Int64($0) }
        let reference = max(previous ?? time, min(time, (previous ?? time) + Self.retentionStep))
        var next = stored
        next.retainedOn = today
        next.retentionReference = Double(reference)
        let retention = retention
        guard try await transaction("retention", from: stored, to: next, within: wait, { connection in
            if let downsampled = stored.downsampledThrough {
                let cut = min(time - retention.minuteSeconds, downsampled)
                try connection.execute(sql: StoreSQL.sealedDeleteBefore, arguments: [cut])
                try connection.execute(sql: StoreSQL.recentDeleteBefore, arguments: [cut])
            }
            try connection.execute(
                sql: StoreSQL.quarterDeleteBefore,
                arguments: [reference - retention.quarterHourSeconds]
            )
            try connection.execute(sql: StoreSQL.hourDeleteBefore, arguments: [reference - retention.hourSeconds])
            try connection.execute(
                sql: StoreSQL.gapDeleteBefore,
                arguments: [Double(reference - retention.hourSeconds)]
            )
            try connection.execute(sql: StoreSQL.seriesDeleteEmpty)
        }) else { return }
        seriesIDs = [:]
    }

    /// Does a job's work and saves how far the store got with it, in one transaction, and says whether it did. It does
    /// nothing where the vitals were erased since `stored` was read, from which the work was worked out. Where the
    /// database's writer is not free within a wait, if one is given, that is a failure like another.
    func transaction(
        _ job: StaticString,
        from stored: StoreProgress,
        to next: StoreProgress,
        within wait: WriterWait? = nil,
        _ work: @escaping @Sendable (Database) throws -> Void
    ) async throws(StoreError) -> Bool {
        guard !database.isClosed else { throw .closed }
        do {
            let isDone = try await database.pool.write(within: wait) { [database, stepper, clock] connection in
                guard try stored.isStored(connection) else { return false }
                try work(connection)
                try database.time.save(next, after: stored, by: stepper, reading: clock, in: connection)
                return true
            }
            return reached(isDone ? next : nil, from: stored)
        } catch {
            let code = SightDatabase.resultCode(error)
            Self.log.error("The \(job, privacy: .public) job failed (code \(code, privacy: .public))")
            throw .writeFailed
        }
    }
}

extension CoarseRow {
    /// The arguments of `StoreSQL.quarterReplace` and `StoreSQL.hourReplace`.
    func arguments(series: Int64) -> StatementArguments {
        [series, start, mean, lowest, highest, latest, minutes, unknownMinutes, quietMinutes]
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// Sealing, downsampling, retention and erasing. Each job is one transaction, safe to run again after a crash.
extension MetricsStore {
    /// How many days one pull downsamples at most, so catching up never makes one long pause. Days with no minutes are
    /// none of them.
    static let daysPerPull = 7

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
            try Self.tell(
                ofUnreadable: Int.fetchOne(connection, sql: StoreSQL.recentOfNoSeries, arguments: [boundary]) ?? 0
            )
            try connection.execute(sql: StoreSQL.moveToSealed, arguments: [boundary])
            try connection.execute(sql: StoreSQL.recentDeleteBefore, arguments: [boundary])
        }
    }

    /// Adds each finished UTC day to the fifteen-minute and hourly tiers, an hour after the day ends by store time, so
    /// minutes judged quiet late still count.
    ///
    /// A day with no minutes adds nothing and is passed over, so weeks in which Sight did not run take one pull and not
    /// one for every seven days. Where each visit is short, the days would otherwise never be caught up with, and no
    /// minute is deleted before its day was added.
    func downsampleIfDue(at time: Int64, within wait: WriterWait? = nil) async throws(StoreError) {
        guard var stored = progress else { return }
        let end = floorDivide(time - 3600, 86400) * 86400
        for _ in 0 ..< Self.daysPerPull {
            let through = stored.downsampledThrough
            guard through ?? Int64.min < end else { return }
            let from = through ?? Int64(StoreProgress.times.lowerBound)
            let minute = try await look { connection in
                try Int64.fetchOne(connection, sql: StoreSQL.firstMinuteBetween, arguments: [from, end])
            }
            let day = minute.map { floorDivide($0, 86400) * 86400 }
            guard day != nil || through != nil else { return }
            var next = stored
            next.downsampledThrough = day.map { $0 + 86400 } ?? end
            guard try await transaction("downsample", from: stored, to: next, within: wait, { connection in
                if let day {
                    try Self.downsample(day: day, in: connection)
                }
            }) else { return }
            stored = next
        }
    }

    /// Writes one day's fifteen-minute and hourly rows from its minutes. A quiet minute that a gap of its source
    /// overlaps counts as missing, as it reads at minute resolution. So does a minute that cannot be read: one hurt row
    /// would else hold this job for good, and with it the deletion of what is past its age. A series whose source
    /// cannot be read is counted without gaps.
    static func downsample(day: Int64, in connection: Database) throws {
        let quarter = try connection.cachedStatement(sql: StoreSQL.quarterReplace)
        let hour = try connection.cachedStatement(sql: StoreSQL.hourReplace)
        let every = try connection.cachedStatement(sql: StoreSQL.seriesWithSource)
        var gapsBySource: [String: [ObservationGap]] = [:]
        var unreadable = 0
        for (series, source) in try HistoryReader.series(every, with: [], leavingOut: &unreadable) {
            let minutes = try HistoryReader.minutes(
                of: series, from: day, to: day + 86400, in: connection, leavingOut: &unreadable
            )
            guard !minutes.isEmpty else { continue }
            if let source, gapsBySource[source] == nil {
                gapsBySource[source] = try HistoryReader.gaps(
                    of: source, from: day, to: day + 86400, in: connection, leavingOut: &unreadable
                )
            }
            let gaps = source.flatMap { gapsBySource[$0] } ?? []
            let counted = MinuteRow.droppingQuietUnderGaps(minutes, gaps: gaps)
            for row in CoarseRow.combine(counted, every: 900) {
                try quarter.execute(arguments: row.arguments(series: series))
            }
            for row in CoarseRow.combine(counted, every: 3600) {
                try hour.execute(arguments: row.arguments(series: series))
            }
        }
        tell(ofUnreadable: unreadable)
    }

    /// Once a UTC day of store time, deletes what is past its retention. The coarse tiers and gaps are measured from a
    /// reference that goes by the connections' rule (store.md §15.11): it never goes back, and moves at most two days a
    /// run past where it stood, or past the time that Sight's own runs vouch for. So a store time taken from a clock
    /// that is far ahead at a start cannot erase much at once, and on a Mac where Sight is seldom opened the old rows
    /// go all the same. Minutes are measured from store time itself, so the minute table stays bounded whatever the
    /// clock does, and are never deleted before their day has been downsampled: what goes is detail the coarse tiers
    /// already hold, but for a minute that could not be read.
    func retainIfDue(at time: Int64, within wait: WriterWait? = nil) async throws(StoreError) {
        guard let stored = progress else { return }
        let today = floorDivide(time, 86400) * 86400
        guard today > stored.retainedOn ?? Int64.min else { return }
        let last = stored.retentionReference.flatMap { $0 <= StoreProgress.lastGoneOnFrom ? $0 : nil }
        // A day's work is one transaction here, with the mark that it is done, so none is ever begun again.
        let measured = try await look { connection in
            try FlowRetention.reference(after: last, at: Double(time), isBegunAgain: false) {
                try FlowRunTimes.stored(connection)
            }
        }
        var next = stored
        next.retainedOn = today
        next.retentionReference = measured
        let reference = Int64(measured.rounded(.down))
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
                arguments: [Double(reference - retention.hourSeconds), StoreProgress.times.upperBound]
            )
            try connection.execute(sql: StoreSQL.seriesDeleteEmpty)
        }) else { return }
        seriesIDs = [:]
    }

    /// Reads what a job goes out from, in a snapshot, while the writer is free.
    private func look<Value: Sendable>(
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(StoreError) -> Value {
        guard !database.isClosed else { throw .closed }
        do {
            return try await database.pool.read(work)
        } catch {
            throw .writeFailed
        }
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

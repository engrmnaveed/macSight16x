// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// Sealing, downsampling, retention and erasing. Each job is one transaction, safe to run again after a crash.
extension MetricsStore {
    /// How many days one pull downsamples at most, so catching up never makes one long pause.
    static let daysPerPull = 7

    /// Runs whichever jobs are due.
    func runJobs(wall: Date) async throws(StoreError) {
        try await sealIfDue(wall: wall)
        try await downsampleIfDue()
        try await retainIfDue()
    }

    /// Every six hours of UTC time, moves the minutes before then from the time-ordered table into the series-ordered
    /// one. If the clock went back, the boundary goes back with it.
    func sealIfDue(wall: Date) async throws(StoreError) {
        guard var next = progress else { return }
        let boundary = floorDivide(Int64(wall.timeIntervalSince1970.rounded(.down)), 21600) * 21600
        guard boundary != next.movedThrough else { return }
        next.movedThrough = boundary
        let saved = next
        try await transaction("seal") { connection in
            try connection.execute(sql: StoreSQL.moveToSealed, arguments: [boundary])
            try connection.execute(sql: StoreSQL.recentDeleteBefore, arguments: [boundary])
            try saved.save(connection)
        }
        progress = next
    }

    /// Adds each finished UTC day to the fifteen-minute and hourly tiers, an hour after the day ends by the trusted
    /// reference, so minutes judged quiet late still count.
    func downsampleIfDue() async throws(StoreError) {
        guard var next = progress, let reference = next.clock.reference.map({ Int64($0) }),
              var day = try await firstDayToDownsample(next) else { return }
        var days = 0
        while day + 86400 + 3600 <= reference, days < Self.daysPerPull {
            let start = day
            next.downsampledThrough = day + 86400
            let saved = next
            try await transaction("downsample") { connection in
                try Self.downsample(day: start, in: connection)
                try saved.save(connection)
            }
            progress = next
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

    static func downsample(day: Int64, in connection: Database) throws {
        let quarter = try connection.cachedStatement(sql: StoreSQL.quarterReplace)
        let hour = try connection.cachedStatement(sql: StoreSQL.hourReplace)
        for series in try Int64.fetchAll(connection, sql: StoreSQL.seriesIDs) {
            let minutes = try HistoryReader.minutes(of: series, from: day, to: day + 86400, in: connection)
            guard !minutes.isEmpty else { continue }
            for row in CoarseRow.combine(minutes, every: 900) {
                try quarter.execute(arguments: row.arguments(series: series))
            }
            for row in CoarseRow.combine(minutes, every: 3600) {
                try hour.execute(arguments: row.arguments(series: series))
            }
        }
    }

    /// Once a UTC day by the trusted reference, deletes what is past its retention. Minutes are never deleted before
    /// their day has been downsampled.
    func retainIfDue() async throws(StoreError) {
        guard var next = progress, let reference = next.clock.reference.map({ Int64($0) }) else { return }
        let today = floorDivide(reference, 86400) * 86400
        guard today > next.retainedOn ?? Int64.min else { return }
        next.retainedOn = today
        let saved = next
        let retention = retention
        try await transaction("retention") { connection in
            if let downsampled = saved.downsampledThrough {
                let cut = min(reference - retention.minuteSeconds, downsampled)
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
            try saved.save(connection)
        }
        progress = next
        seriesIDs = [:]
    }

    /// Deletes every vitals row and where each job had reached, then rebuilds the file so nothing deleted is left in
    /// it (security-privacy §4).
    public func eraseAll() async throws(StoreError) {
        guard !database.isClosed else { throw .closed }
        do {
            try await database.pool.write { connection in try connection.execute(sql: StoreSQL.eraseVitals) }
            try await database.pool.writeWithoutTransaction { connection in
                try connection.execute(sql: StoreSQL.vacuum)
                try connection.execute(sql: StoreSQL.checkpointTruncate)
            }
        } catch {
            Self.log.error("Erasing vitals history failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .writeFailed
        }
        progress = nil
        memory = IntakeMemory()
        previousReading = nil
        seriesIDs = [:]
    }

    private func transaction(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Void
    ) async throws(StoreError) {
        guard !database.isClosed else { throw .closed }
        do {
            try await database.pool.write(work)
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

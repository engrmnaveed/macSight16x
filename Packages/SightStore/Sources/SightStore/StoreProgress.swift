// SPDX-License-Identifier: Apache-2.0

import GRDB

/// Where each job has reached, and the clocks' state: the one row of `metric_progress`.
struct StoreProgress: Sendable, Equatable {
    /// Minutes before this have been taken from the sampler (Unix seconds, a whole minute).
    var pulledThrough: Int64?
    /// Minutes before this have been sealed into `metric_1m` (a whole six hours).
    var movedThrough: Int64?
    /// Days before this have been downsampled (a whole UTC day).
    var downsampledThrough: Int64?
    /// The UTC day retention last ran for.
    var retainedOn: Int64?

    /// Where retention last measured from, in Unix seconds. It never goes back (`FlowRetention.reference`).
    var retentionReference: Double?
    var clock = ClockState()

    /// Moves every cursor back to a store time that went back, so each job runs again from there: the intake writes
    /// from that minute, sealing and downsampling resume there, and retention runs at once. Retention's reference
    /// never goes back.
    mutating func restart(at minute: Int64) {
        pulledThrough = minute
        movedThrough = min(movedThrough ?? minute, floorDivide(minute, 21600) * 21600)
        downsampledThrough = downsampledThrough.map { min($0, floorDivide(minute, 86400) * 86400) }
        retainedOn = retainedOn.map { min($0, floorDivide(minute, 86400) * 86400 - 86400) }
    }

    /// The times the row may hold, in Unix seconds: from the day before 1970 began, to which `restart(at:)` can set
    /// `retainedOn` back, to the end of the year 9999.
    static let times: ClosedRange<Double> = -86400 ... 253_402_300_799

    /// The last store time and the last reference of retention that are gone on from: a hundred years before the end of
    /// those, which is longer than a Mac runs. From a later one the store would come to a time that it may not write,
    /// and no pull and no erase could be saved from then on. So a later one counts as none (`ClockGuard.step`,
    /// `retainIfDue(at:within:)`).
    static let lastGoneOnFrom = times.upperBound - 100 * 366 * 86400

    /// Whether every time is one of those. What is worked out from any other can be more than its type holds, which
    /// would end the app, so the row is neither read nor written with one.
    private var isWithinTimes: Bool {
        let cursors = [pulledThrough, movedThrough, downsampledThrough, retainedOn].compactMap { $0.map(Double.init) }
        let moments = [retentionReference, clock.lastStoreTime].compactMap(\.self)
        return (cursors + moments).allSatisfy(Self.times.contains) && abs(clock.skew) <= Self.times.upperBound
    }

    /// Reads the row, every value checked. It throws where there is none, and where one is nothing Sight writes. Of the
    /// clocks' state only store time and the skew are kept: each run of the app starts its monotonic reckoning afresh
    /// (`ClockGuard`).
    static func load(_ connection: Database) throws -> StoreProgress {
        let statement = try connection.cachedStatement(sql: StoreSQL.progressRead)
        guard let row = try FlowRow.fetchOne(statement, [:]) else { throw FlowRowRefusal.missing }
        let progress = try StoreProgress(
            pulledThrough: row.optional("pulled_through"),
            movedThrough: row.optional("moved_through"),
            downsampledThrough: row.optional("downsampled_through"),
            retainedOn: row.optional("retained_on"),
            retentionReference: row.optional("retention_reference"),
            clock: ClockState(lastStoreTime: row.optional("clock_last_store_time"), skew: row.value("clock_skew"))
        )
        guard progress.isWithinTimes else { throw FlowRowRefusal.malformed }
        return progress
    }

    /// Reads the row for an erase, which writes it anew. One that cannot be read says nothing: the clocks, which are
    /// all that an erase needs of it, then begin as on a first run.
    static func loadToErase(_ connection: Database) throws -> StoreProgress {
        do {
            return try load(connection)
        } catch is FlowRowRefusal {
            return StoreProgress()
        }
    }

    /// Whether the row still says this, so that what was worked out from it may be written. An erase changes it.
    func isStored(_ connection: Database) throws -> Bool {
        var row = self
        row.clock = ClockState(lastStoreTime: clock.lastStoreTime, skew: clock.skew)
        return try Self.load(connection) == row
    }

    /// Writes the row, and throws where `load(_:)` would not read it again, as when the Mac's clock is thousands of
    /// years ahead: the file would be refused at the next start.
    func save(_ connection: Database) throws {
        guard isWithinTimes else { throw FlowRowRefusal.malformed }
        try connection.execute(sql: StoreSQL.progressWrite, arguments: [
            pulledThrough, movedThrough, downsampledThrough, retainedOn, retentionReference,
            clock.lastStoreTime, clock.skew,
        ])
    }
}

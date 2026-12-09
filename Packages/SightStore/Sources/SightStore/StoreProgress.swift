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

    /// Where retention last measured from, in Unix seconds. It never goes back, and one run moves it at most two days.
    var retentionReference: Double?
    var clock = ClockState()

    /// Moves every cursor back to a store time that went back, so each job runs again from there: the intake writes
    /// from that minute, sealing and downsampling resume there, and retention runs at once. Retention's reference
    /// never goes back, and coarse rows already written are never recomputed (`StoreSQL.quarterInsert`).
    mutating func restart(at minute: Int64) {
        pulledThrough = minute
        movedThrough = min(movedThrough ?? minute, floorDivide(minute, 21600) * 21600)
        downsampledThrough = downsampledThrough.map { min($0, floorDivide(minute, 86400) * 86400) }
        retainedOn = retainedOn.map { min($0, floorDivide(minute, 86400) * 86400 - 86400) }
    }

    /// Reads the row.
    static func load(_ connection: Database) throws -> StoreProgress {
        var progress = StoreProgress()
        guard let row = try Row.fetchOne(connection, sql: StoreSQL.progressRead) else { return progress }
        progress.pulledThrough = row[0]
        progress.movedThrough = row[1]
        progress.downsampledThrough = row[2]
        progress.retainedOn = row[3]
        progress.retentionReference = row[4]
        progress.clock.anchor = row[5]
        progress.clock.lastMonotonic = row[6]
        progress.clock.lastStoreTime = row[7]
        progress.clock.bootStarted = row[8]
        progress.clock.skew = row[9] ?? 0
        return progress
    }

    /// Writes the row.
    func save(_ connection: Database) throws {
        try connection.execute(sql: StoreSQL.progressWrite, arguments: [
            pulledThrough, movedThrough, downsampledThrough, retainedOn, retentionReference,
            clock.anchor, clock.lastMonotonic, clock.lastStoreTime, clock.bootStarted, clock.skew,
        ])
    }
}

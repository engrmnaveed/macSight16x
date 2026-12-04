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
    var clock = ClockState()

    /// Reads the row and the clock checkpoints.
    static func load(_ connection: Database) throws -> StoreProgress {
        var progress = StoreProgress()
        if let row = try Row.fetchOne(connection, sql: StoreSQL.progressRead) {
            progress.pulledThrough = row[0]
            progress.movedThrough = row[1]
            progress.downsampledThrough = row[2]
            progress.retainedOn = row[3]
            progress.clock.offset = row[4]
            progress.clock.agreeSince = row[5]
            progress.clock.runningTotal = row[6] ?? 0
            progress.clock.reference = row[7]
        }
        progress.clock.checkpoints = try Row.fetchAll(connection, sql: StoreSQL.checkpointsRead).map {
            ClockState.Checkpoint(running: $0[0], wall: $0[1])
        }
        return progress
    }

    /// Writes the row, and the checkpoints if they changed.
    func save(_ connection: Database, checkpoints: Bool = false) throws {
        try connection.execute(sql: StoreSQL.progressWrite, arguments: [
            pulledThrough, movedThrough, downsampledThrough, retainedOn,
            clock.offset, clock.agreeSince, clock.runningTotal, clock.reference,
        ])
        guard checkpoints else { return }
        try connection.execute(sql: StoreSQL.checkpointsClear)
        for checkpoint in clock.checkpoints {
            try connection.execute(sql: StoreSQL.checkpointInsert, arguments: [checkpoint.running, checkpoint.wall])
        }
    }
}

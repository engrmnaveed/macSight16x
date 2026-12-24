// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
import Synchronization

/// Store time at a moment, and whether it is settled.
public struct StoreMoment: Sendable, Hashable {
    /// The moment, in store time.
    public let time: Date

    /// Whether the wall clock can no longer be followed by a correction, as it can for fifteen minutes after a start.
    /// Until then a time that is stored may still move, and no job runs.
    public let isSettled: Bool
}

/// Store time, for everything that writes to one database (store.md §7).
///
/// `MetricsStore` takes each step of the clocks. The step that is saved is published here, once its transaction has
/// ended, and what the flow tables hold is moved in that same transaction where the step was a correction. So what is
/// stored, the saved clock and this agree whatever fails.
final class StoreTimeKeeper: Sendable {
    private struct Kept {
        var life: StoreLife
        /// The metrics store whose steps these are. Another over the same database begins anew, as after a relaunch.
        let stepper: UUID
        let clock: any StoreClock
        /// The latest time the pipeline was given.
        var given = -Double.infinity
    }

    private let kept = Mutex<Kept?>(nil)

    /// How the time stands, or `nil` before the first step since the start. To agree with what is stored, it is read
    /// while the database's writer is held.
    var life: StoreLife? {
        kept.withLock { $0?.life }
    }

    /// Store time now, or `nil` before the first step since the start.
    var moment: StoreMoment? {
        kept.withLock { kept in
            kept.map { kept in
                let now = kept.clock.now().monotonic
                return StoreMoment(
                    time: Date(timeIntervalSince1970: kept.life.storeTime(at: now)),
                    isSettled: kept.life.isSettled(at: now)
                )
            }
        }
    }

    /// The time the pipeline goes by, or `nil` before the first step since the start. It never goes back.
    var pipelineTime: Date? {
        kept.withLock { kept in
            guard let life = kept?.life, let now = kept?.clock.now().monotonic else { return nil }
            let time = max(life.pipelineTime(at: now), kept?.given ?? now)
            kept?.given = time
            return Date(timeIntervalSince1970: time)
        }
    }

    /// The moment some seconds ago when the app started, in the pipeline's time, or `nil` before the first step. What
    /// the pipeline then says of the time since is this start's, and moves with the rest of it.
    ///
    /// That is told by its time, so the start may reach back over nothing that is stored. Where the clock was set back,
    /// and an earlier start stands there, it is taken to have started just after that.
    func appStarted(_ secondsAgo: Double, in connection: Database) throws -> Date? {
        guard let life, let now = pipelineTime else { return nil }
        let asked = now.stored - secondsAgo
        guard asked < life.began else { return Date(timeIntervalSince1970: asked) }
        let stored = try Double.fetchOne(
            connection.cachedStatement(sql: StoreSQL.storedJustAfter),
            arguments: ["time": asked + life.moved, "within": life.began - asked]
        )
        let started = Date(timeIntervalSince1970: min(stored.map { $0 + 0.001 - life.moved } ?? asked, life.began))
        kept.withLock { $0?.life.reachBack(to: started.stored) }
        return started
    }

    /// Takes in that a run was opened in this start. Its number comes after that of every run that is stored, but not
    /// of every run that was: once an erase has taken the runs away, the numbers begin again, and it may have one that
    /// a run from before this start had. No run from before is left then that has that number or a later one.
    func opened(_ run: FlowRunID, in connection: Database) {
        connection.afterNextTransaction { [self] _ in
            kept.withLock { kept in
                guard let last = kept?.life.runsBefore, run.rawValue <= last else { return }
                kept?.life.runsBefore = run.rawValue - 1
            }
        }
    }

    /// Saves a progress that a metrics store worked out from another, and does what its step of the clocks asks for:
    /// moves what is stored where that was a correction, and marks this run's provider runs once their time is settled.
    func save(
        _ progress: StoreProgress,
        after stored: StoreProgress,
        by stepper: UUID,
        reading clock: any StoreClock,
        in connection: Database
    ) throws {
        try progress.save(connection)
        guard progress.clock != stored.clock else { return }
        var next = kept.withLock { $0 }
        if next?.stepper == stepper, let life = next?.life {
            next?.life = try Self.step(life, to: progress.clock, in: connection)
        } else {
            next = StoreLife(progress.clock).map { Kept(life: $0, stepper: stepper, clock: clock) }
            // The pipeline has no time before this, so no run of this start is stored yet.
            next?.life.runsBefore = try Int64.fetchOne(connection, sql: StoreSQL.lastRun) ?? 0
        }
        guard let next else { return }
        connection.afterNextTransaction { [self] _ in
            kept.withLock { kept in
                // The pipeline may have been given a later time since `next` was copied, and must not be given an
                // earlier one after it.
                let given = kept?.stepper == stepper ? kept?.given : nil
                kept = next
                kept?.given = given ?? next.given
            }
        }
    }

    private static func step(
        _ life: StoreLife,
        to state: ClockState,
        in connection: Database
    ) throws -> StoreLife {
        guard let monotonic = state.lastMonotonic, let time = state.lastStoreTime else { return life }
        var next = life
        let seconds = next.follow(state)
        if seconds != 0 {
            next.gaveWay = try StoreTimeCorrection(life, at: monotonic, by: seconds, to: time, connection)
                .run(connection)
        }
        if next.isSettled, !life.isSettled {
            try settle(next.written(until: monotonic, and: 60), connection)
        }
        return next
    }

    /// Marks the runs that a start wrote as settled: nothing of theirs moves any more. What gave way to it is not
    /// marked, since nobody knows that its time is right. It moves no more either, as nothing from before a settled
    /// run does.
    private static func settle(_ written: StoreTimeStretch, _ connection: Database) throws {
        try connection.cachedStatement(sql: StoreSQL.settleRuns)
            .execute(arguments: ["from": written.from, "through": written.through])
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// The steps of the store's clock, which this store takes for everything in the database (store.md §7).
extension MetricsStore {
    /// The time the pipeline runs by, which only the metrics store can start. Everything the pipeline hands the
    /// flow store is moved from it to store time there, so a correction of the clock after a start needs nothing of it.
    ///
    /// The app gives the clock that waits are counted on, one that never goes back and counts through sleep, and when
    /// it started by that clock. It takes that moment before it opens the database, which can take minutes. From then
    /// on to the first look the pipeline says that Sight was not looking, and not that it was not running.
    ///
    /// It makes the providers and the session feed after this. A sighting from before it started is taken for one of an
    /// earlier start's, and no correction moves it.
    public func flowClock(
        appStarted: Duration,
        elapsed: @escaping @Sendable () -> Duration,
        sleep: @escaping @Sendable (_ until: Duration) async throws -> Void
    ) async throws(StoreError) -> FlowClock {
        let stored = try await loadedProgress()
        if stored.clock.anchor == nil {
            var next = stored
            next.clock = try await stepClock(stored, now: clock.now()).state
            // Where it writes nothing, a pull or an erase has taken the first step meanwhile.
            _ = try await transaction("clock", from: stored, to: next) { _ in }
        }
        // With the writer held, as every change of the store's time is made.
        let started = try? await database.pool.write { [database] connection in
            try database.time.appStarted(max(.zero, elapsed() - appStarted) / .seconds(1), in: connection)
        }
        guard let started else { throw .writeFailed }
        return FlowClock(
            appStarted: started,
            elapsed: elapsed,
            storeTime: { [database, clock] in database.time.pipelineTime ?? clock.now().wall },
            sleep: sleep
        )
    }

    /// Steps the clocks, first asking whether the history is clear where store time would move back to.
    func stepClock(_ stored: StoreProgress, now: ClockReading) async throws(StoreError) -> ClockGuard.Step {
        let state = try await clockAfterFlows(stored.clock)
        let clear = try await wallIsClear(ClockGuard.backwardCandidate(state, now: now), stored, now: now)
        let held = try await isHeld(stored, now: now)
        let step = ClockGuard.step(state, now: now, wallIsClear: clear, isHeld: held)
        // In the first minutes after a start the skew does not change: store time goes back with the wall clock.
        if step.skewChanged || now.wall < continuityFrom ?? .distantPast {
            continuityFrom = now.wall
        }
        return step
    }

    /// At a start, the last store time is that of what the last run of the pipeline stored, where that is a little
    /// later than the last step that was saved: a step is taken once a minute, and the pipeline writes in between. A
    /// time further on is not of that run, but of one whose clock was wrong.
    private func clockAfterFlows(_ state: ClockState) async throws(StoreError) -> ClockState {
        guard state.anchor == nil, let last = state.lastStoreTime else { return state }
        let stored = try await read { connection in
            try Double.fetchOne(
                connection.cachedStatement(sql: StoreSQL.storedJustAfter),
                arguments: ["time": last, "within": ClockGuard.followWindow]
            )
        }
        var state = state
        // A moment later, so that nothing from before the start has the time of the start.
        state.lastStoreTime = stored.map { $0 + 0.001 } ?? last
        return state
    }

    /// Whether an earlier run holds back what a correction forward would move. One back asks it with the rest
    /// (`wallIsClear`).
    private func isHeld(_ stored: StoreProgress, now: ClockReading) async throws(StoreError) -> Bool {
        guard stored.clock.anchor != nil, let life = database.time.life, !life.isSettled else { return false }
        let seconds = life.seconds(to: now.wall.timeIntervalSince1970, at: now.monotonic)
        guard seconds > 0 else { return false }
        return try await read { try StoreTimeCorrection(life, at: now.monotonic, by: seconds).isHeld($0) }
    }

    /// Whether store time may move back to a wall-clock time. The store holds no reading in the 48 hours after it, and
    /// it is not so far back that the fifteen-minute tier's retention would delete what is recorded there. And what
    /// this run of the app has written of the connections would land on no earlier run of theirs. `nil` asks nothing.
    private func wallIsClear(
        _ candidate: Double?,
        _ stored: StoreProgress,
        now: ClockReading
    ) async throws(StoreError) -> Bool {
        guard let candidate else { return false }
        let start = Int64(candidate.rounded(.down))
        if let reference = stored.retentionReference, Double(start) < reference - Double(retention.quarterHourSeconds) {
            return false
        }
        let life = stored.clock.anchor == nil ? nil : database.time.life
        return try await read { connection in
            let end = start + Int64(StoreTimeCorrection.clearFor)
            guard try Bool.fetchOne(connection, sql: StoreSQL.anyRowBetween, arguments: [start, end]) == false else {
                return false
            }
            guard let life else {
                // Nothing of this start is stored yet, and the last run is not ended: what a crash left of it can be
                // later than it was read, so everything that is stored is asked for.
                let stored = try Double.fetchOne(
                    connection.cachedStatement(sql: StoreSQL.storedJustAfter),
                    arguments: ["time": candidate, "within": StoreTimeCorrection.clearFor]
                )
                return try stored == nil
                    && StoreTimeCorrection.isClear(from: candidate, until: candidate, connection)
            }
            let seconds = life.seconds(to: candidate, at: now.monotonic)
            guard seconds != 0 else { return true }
            return try StoreTimeCorrection(life, at: now.monotonic, by: seconds, to: candidate, connection)
                .isClear(until: candidate, connection)
        }
    }

    private func read<Value: Sendable>(
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(StoreError) -> Value {
        guard !database.isClosed else { throw .closed }
        do {
            return try await database.pool.read(work)
        } catch {
            throw .writeFailed
        }
    }
}

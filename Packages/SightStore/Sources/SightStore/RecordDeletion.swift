// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// A refusal before commit. After commit only the clean-up can fail.
public enum RecordDeletionError: Error {
    case noRoom
    case other
}

public extension FlowStore {
    /// The owner has joined the pipeline writer, the jobs and changes of the lists. Keep the minute and the
    /// compaction timer out until it has forgotten the hour, sessions and day and calls `finishErasing`.
    func eraseEverything(with metrics: MetricsStore) async throws(RecordDeletionError) {
        try await eraseEverything(with: metrics, beforeCommit: {})
    }

    package func eraseEverything(
        with metrics: MetricsStore, beforeAnswers: @escaping @Sendable (Database) throws -> Void = { _ in },
        beforeCommit: @escaping @Sendable () throws -> Void
    ) async throws(RecordDeletionError) {
        guard !deleting, metrics.database === database, !database.isClosed else { throw .other }
        deleting = true
        compactionTimer?.cancel()
        compactionTimer = nil
        // Admission and registration share one lock, even for a timer already off the actor.
        let running = database.compactions.withLock { state in
            state.paused = true
            return state.tasks
        }
        await metrics.pausePulls()
        for work in running.values {
            _ = await work.value
        }
        do {
            try await metrics.deleteRecord(beforeAnswers, beforeCommit)
        } catch {
            await metrics.resumePulls()
            database.compactions.withLock { $0.paused = false }
            deleting = false
            startTimerIfOwed()
            throw SightDatabase.compactionFailure(error) == .noRoom ? .noRoom : .other
        }
        jobs.erased()
        danglingReferences = 0
    }

    /// Only after everything in memory has gone. A quit can still leave the rebuild for the next start.
    func finishErasing(with metrics: MetricsStore) async {
        guard deleting, metrics.database === database else { return }
        database.compactions.withLock { $0.paused = false }
        deleting = false
        _ = await compactIfOwed()
        await retryCleanup()
        await metrics.resumePulls()
    }

    /// Even without a pipeline the minute retries both kinds of clean-up.
    func retryCleanup() async {
        guard !deleting else { return }
        startTimerIfOwed()
        guard await ProgramAnswerStore.debt(in: database.pool) else { return }
        let payment = await ProgramAnswerStore.payDebt(of: database.pool, by: SightDatabase.truncateWAL)
        answerCleanup = payment == .failed(.noRoom) ? payment : .failed(.other)
        cleanupChanged?()
    }

    func cleanup(onChange: (@Sendable () -> Void)? = nil) async -> FlowCompaction {
        if let onChange {
            cleanupChanged = onChange
        }
        let files = compaction
        guard files == .notOwed, await ProgramAnswerStore.debt(in: database.pool) else { return files }
        return answerCleanup
    }
}

private extension MetricsStore {
    func deleteRecord(
        _ beforeAnswers: @escaping @Sendable (Database) throws -> Void,
        _ beforeCommit: @escaping @Sendable () throws -> Void
    ) async throws {
        let prior = continuityFrom
        let cached = progress
        do {
            let stored = try await loadedProgress(StoreProgress.loadToErase)
            let now = clock.now()
            let step = try await stepClock(stored, now: now)
            let saved = StoreProgress(
                pulledThrough: minuteStart(Date(timeIntervalSince1970: step.storeTime)), clock: step.state
            )
            try await database.writeUnchecked { [database, stepper, clock] connection in
                try Self.checkSchema(connection)
                try FlowStore.eraseConnections(in: connection, at: step.storeTime)
                try connection.execute(sql: StoreSQL.eraseVitals)
                try database.time.save(saved, after: stored, by: stepper, reading: clock, in: connection)
                try connection.execute(sql: StoreSQL.overwriteAnswers)
                try beforeAnswers(connection)
                try ProgramAnswerStore.erase(connection)
                try beforeCommit()
                connection.afterNextTransaction { _ in
                    database.debt.withLock { $0.owe(.cleared) }
                    database.farEnds.withLock { $0.erased() }
                }
            }
            erased(saved, at: now.wall)
        } catch {
            continuityFrom = prior
            progress = cached
            throw error
        }
    }

    /// A trigger could keep a deleted row, or a column on a surviving row could hold a copy.
    static func checkSchema(_ connection: Database) throws {
        let empty = try DatabaseQueue()
        try StoreMigrations.migrator().migrate(empty)
        let expected = try empty.read { try Row.fetchAll($0, sql: StoreSQL.eraseSchema) }
        guard try Row.fetchAll(connection, sql: StoreSQL.eraseSchema) == expected,
              try schemaParts(connection) == empty.read(schemaParts)
        else {
            throw RecordDeletionError.other
        }
    }

    static func schemaParts(_ connection: Database) throws -> [[Row]] {
        try [
            Row.fetchAll(connection, sql: StoreSQL.eraseColumns),
            Row.fetchAll(connection, sql: StoreSQL.eraseIndexes),
            Row.fetchAll(connection, sql: StoreSQL.eraseReferences),
        ]
    }
}

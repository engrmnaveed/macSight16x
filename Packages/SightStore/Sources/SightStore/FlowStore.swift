// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import Synchronization

/// Keeps the connections the providers reported, who made them, and when Sight was looking, and reads them back.
///
/// It is the single writer of the flow tables. Each batch is one transaction, all or nothing. A batch that breaks a
/// rule of the tables, one a CHECK holds or one only a writer can, is refused, which is told apart from a write that
/// failed: the same batch would be refused again. Reads never wait for a write: each takes its own snapshot. But while
/// where a browser connected is still to be cleared, one that could tell of it is refused. How it all works is in
/// docs/engineering/store.md §15.
public actor FlowStore: FlowSink, FlowDayReads {
    static let log = SightLog(.store)

    /// The database the store writes to.
    public nonisolated let database: SightDatabase

    let logHold: @Sendable (Int) -> Void
    let writeLog: FlowWriteLog

    /// Says what kind of destination the hours' connections went to.
    nonisolated let classifier: DestinationClassifier

    /// What an owed compaction waits by.
    let clock: any Clock<Duration>

    /// Rebuilds the files.
    let rebuild: SightDatabase.Rebuild

    /// How much room the disk has.
    let room: DiskRoom

    /// When the jobs are next due.
    var jobs = FlowJobSchedule()

    /// How many rows would have named nothing, had what the last weekly deletion found been deleted: above 0 none of
    /// it was.
    var danglingReferences = 0

    /// Why the last compaction could not run, until one does, and how long the next waits.
    var compactionWait = CompactionWait()

    /// Waits for the time an owed compaction is due, and how long it does.
    var compactionTimer: Task<Void, Never>?
    var compactionTimerWait = FlowStore.compactionInterval
    var deleting = false
    var cleanupChanged: (@Sendable () -> Void)?
    var answerCleanup = FlowCompaction.failed(.other)

    /// Makes a store over an open database, which names the services of the hours it keeps by a classifier.
    public init(database: SightDatabase, classifier: DestinationClassifier) {
        self.init(database: database, classifier: classifier, clock: ContinuousClock())
    }

    /// Makes a store that waits by a clock of the caller's, and rebuilds its files as the caller says, on a disk that
    /// has as much room as the caller says.
    init(
        database: SightDatabase,
        classifier: DestinationClassifier,
        clock: any Clock<Duration>,
        rebuild: @escaping SightDatabase.Rebuild = SightDatabase.rebuild,
        room: DiskRoom? = nil,
        writeLog: FlowWriteLog = FlowWriteLog(),
        logHold: @escaping @Sendable (Int) -> Void = { count in
            FlowStore.log.notice("Writing held after \(count, privacy: .public) unsuccessful attempts")
        }
    ) {
        self.database = database
        self.classifier = classifier
        self.clock = clock
        self.rebuild = rebuild
        self.room = room ?? DiskRoom(at: URL(filePath: database.pool.path))
        self.logHold = logHold
        self.writeLog = writeLog
        database.farEnds.withLock { $0.start() }
        // One that was owed and did not run when the database was opened runs an interval after the first write.
        if case let .failed(failure) = database.compactionAtStart {
            compactionWait.failed(failure, owedFor: .cleared)
        }
    }

    deinit {
        compactionTimer?.cancel()
    }

    /// Records a run the pipeline has begun reading, and returns the identifier the store minted for it.
    public func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID {
        try await transaction("open a run", recording: true) { [self] connection in
            guard !database.farEnds.withLock(\.isListOwed) else { throw FlowRefusal.browsersNotNamed }
            let opened = try FlowWriter.open(database.time.life?.stored(run) ?? run, in: connection)
            database.farEnds.withLock { $0.memory.history.beginsEarlier() }
            database.time.opened(opened, in: connection)
            return opened
        }
    }

    /// Writes one batch in one transaction, all or nothing. After one that cleared a far end, or that took back what
    /// was stored of a session, the database's log is emptied, and a compaction is owed.
    public func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        guard try await submit(batch) else { throw .writeFailed }
    }

    /// Writes one batch, returning false only when a hold kept it out of the writer.
    public func submit(_ batch: FlowBatch) async throws(FlowSinkError) -> Bool {
        guard hold == nil else { return false }
        let result: Bool? = try await transaction("write a batch", recording: true) { [self] connection in
            let memory = try database.farEnds.withLock { gate throws(FlowRefusal) -> FlowMemory? in
                guard gate.hold == nil else { return nil }
                guard !gate.isListOwed else { throw .browsersNotNamed }
                return gate.memory
            }
            guard let memory else { return nil }
            guard !batch.isEmpty else { return false }
            var writer = try FlowWriter(connection, memory: memory, classifier: classifier)
            let stored = try database.time.life?.stored(batch) { try writer.runToEnd($0) }
            try writer.write(stored ?? batch, room: room)
            database.farEnds.withLock { $0.memory.take(writer) }
            if writer.hasCleared {
                database.debt.withLock { $0.owe(.cleared) }
            }
            return writer.hasCleared
        }
        guard let hasCleared = result else { return false }
        writeLog.wroteBatch()
        if hasCleared {
            await followClearing()
        }
        return true
    }

    /// Runs one write transaction and says why it kept nothing, if it did not. A caller that needs to know more than
    /// the pipeline does is told the error itself.
    func transaction<Value: Sendable>(
        _ job: StaticString,
        recording: Bool = false,
        failing: (any Error) -> Void = { _ in },
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(FlowSinkError) -> Value {
        guard !database.isClosed else { throw .notOpen }
        startTimerIfOwed()
        do {
            return try await database.pool.write(work)
        } catch {
            failing(error)
            throw Self.sinkError(error, job, reporting: recording ? writeLog : nil)
        }
    }

    /// What a failed transaction means to the pipeline. A constraint of the tables, a rule of the writer's and a value
    /// that makes no sense are refusals; anything else SQLite reports, such as a full disk, is a failed write. The log
    /// has the rule's own name or SQLite's number, never a message, which can carry values.
    static func sinkError(
        _ error: any Error, _ job: StaticString, reporting recorder: FlowWriteLog? = nil
    ) -> FlowSinkError {
        // Maintenance jobs have their own schedules. Only the recorder groups failures across calls.
        let report = recorder ?? FlowWriteLog()
        if let refusal = error as? FlowRefusal {
            guard refusal != .browsersNotNamed else { return .browsersNotNamed }
            report.record(job, .refused(refusal))
            return .refused
        }
        if let invalid = error as? FlowValueRefusal {
            report.record(job, .invalid(invalid))
            return .refused
        }
        if error is NoRoom {
            report.record(job, .noRoom)
            return .writeFailed
        }
        let code = (error as? DatabaseError)?.extendedResultCode.rawValue ?? -1
        if SightDatabase.resultCode(error) == ResultCode.SQLITE_CONSTRAINT.rawValue {
            report.record(job, .constraint(code))
            return .refused
        }
        report.record(job, .failed(code))
        return .writeFailed
    }
}

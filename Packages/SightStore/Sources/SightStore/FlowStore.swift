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

    /// What one write leaves the next. A batch that is refused leaves nothing.
    nonisolated let memory: Mutex<FlowMemory>

    /// Whether what is stored of where things connected may be read.
    nonisolated let farEnds = Mutex(FarEndGate())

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

    /// The compaction last begun.
    var compactionUnderWay: Task<FlowCompaction, Never>?

    /// What a compaction is still run for: both reasons, until Sight is about to quit.
    var reasonsToCompact: Set<CompactionReason> = [.cleared, .aged]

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
        room: DiskRoom? = nil
    ) {
        self.database = database
        self.classifier = classifier
        self.clock = clock
        self.rebuild = rebuild
        self.room = room ?? DiskRoom(at: database.url)
        memory = Mutex(FlowMemory())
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
        try await transaction("open a run") { [self] connection in
            try memory.withLock { $0 }.checkBrowsersNamed()
            let opened = try FlowWriter.open(database.time.life?.stored(run) ?? run, in: connection)
            memory.withLock { $0.history.beginsEarlier() }
            database.time.opened(opened, in: connection)
            return opened
        }
    }

    /// Writes one batch in one transaction, all or nothing. After one that cleared a far end the database's log is
    /// emptied, and a compaction is owed.
    public func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        guard !batch.isEmpty else { return }
        let hasCleared = try await transaction("write a batch") { [self] connection in
            let memory = memory.withLock { $0 }
            try memory.checkBrowsersNamed()
            var writer = try FlowWriter(connection, memory: memory, classifier: classifier)
            let stored = try database.time.life?.stored(batch) { try writer.runToEnd($0) }
            try writer.write(stored ?? batch)
            self.memory.withLock { $0.take(writer) }
            if writer.hasCleared {
                database.debt.withLock { $0.owe(.cleared) }
            }
            return writer.hasCleared
        }
        if hasCleared {
            await followClearing()
        }
    }

    /// Runs one write transaction and says why it kept nothing, if it did not. A caller that needs to know more than
    /// the pipeline does is told the error itself.
    func transaction<Value: Sendable>(
        _ job: StaticString,
        failing: (any Error) -> Void = { _ in },
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(FlowSinkError) -> Value {
        guard !database.isClosed else { throw .notOpen }
        startTimerIfOwed()
        do {
            return try await database.pool.write(work)
        } catch {
            failing(error)
            throw Self.sinkError(error, job)
        }
    }

    /// What a failed transaction means to the pipeline. A constraint of the tables, a rule of the writer's and a value
    /// that makes no sense are refusals; anything else SQLite reports, such as a full disk, is a failed write. The log
    /// has the rule's own name or SQLite's number, never a message, which can carry values.
    static func sinkError(_ error: any Error, _ job: StaticString) -> FlowSinkError {
        if let refusal = error as? FlowRefusal {
            log.error("Refused to \(job, privacy: .public): \(refusal, privacy: .public)")
            return refusal == .browsersNotNamed ? .browsersNotNamed : .refused
        }
        if error is NoRoom {
            log.error("There is too little room on the disk to \(job, privacy: .public)")
            return .writeFailed
        }
        let code = (error as? DatabaseError)?.extendedResultCode.rawValue ?? -1
        if error is FlowValueRefusal || SightDatabase.resultCode(error) == ResultCode.SQLITE_CONSTRAINT.rawValue {
            log.error("Refused to \(job, privacy: .public) (code \(code, privacy: .public))")
            return .refused
        }
        log.error("Could not \(job, privacy: .public) (code \(code, privacy: .public))")
        return .writeFailed
    }
}

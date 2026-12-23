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
/// failed: the same batch would be refused again. Reads never wait for a write: each takes its own snapshot. How it all
/// works is in docs/engineering/store.md §15.
public actor FlowStore: FlowSink {
    static let log = SightLog(.store)

    /// The database the store writes to.
    public nonisolated let database: SightDatabase

    /// What one write leaves the next. A batch that is refused leaves nothing.
    nonisolated let memory: Mutex<FlowMemory>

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

    /// Whether Sight is about to quit.
    var isQuitting = false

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
            let opened = try FlowWriter.open(run, in: connection)
            memory.withLock { $0.history.beginsEarlier() }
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
            try writer.write(batch)
            self.memory.withLock { $0.take(writer) }
            if writer.hasCleared {
                database.debt.withLock { $0.owe(.cleared) }
            }
            return writer.hasCleared
        }
        if hasCleared {
            startTimerIfOwed()
            await database.emptyLog()
        }
    }

    /// Names every browser whose far ends are not kept, and clears what was stored of where each connected: every
    /// connection of the apps and programs with these keys is left with its times and its counts, and its ends, its
    /// host and its first contact not kept (the owner's ruling on browsers, M2-07). Their contacts go, their roll-ups
    /// keep only their counts, a destination nothing else names goes, and what is stored for others reads as if the
    /// browsers had never been there. If anything was cleared, the files are then rebuilt, so that they keep none of it
    /// either; the result says whether they were.
    ///
    /// From then on a far end of theirs is refused, until the next call, which gives the whole list again: the store
    /// does not remember it when the app quits, and takes no run and no batch after a start until it is given. Safe to
    /// run again. An agent's session is that agent's activity, a browser it runs included, and is not touched: a key
    /// that is neither an app's nor a program's is refused.
    @discardableResult
    public func scrubFarEnds(of browsers: Set<ActorKey>) async throws(FlowSinkError) -> FlowScrubResult {
        let (connections, hasCleared) = try await transaction("scrub the browsers") { [self] connection in
            try FlowScrub.check(browsers)
            // Before the work, so that the list holds even if the scrub then fails and must be asked for again.
            memory.withLock { $0.browsers = browsers }
            var scrub = try FlowScrub(connection, classifier: classifier)
            let connections = try scrub.run(browsers)
            if scrub.hasCleared {
                database.debt.withLock { $0.owe(.cleared) }
            }
            return (connections, scrub.hasCleared)
        }
        if hasCleared {
            let outcome = await compact()
            // One that a revision had asked for may have come first, and cleared what this scrub left too.
            return FlowScrubResult(connections: connections, compaction: outcome == .notOwed ? .done : outcome)
        }
        await database.emptyLog()
        return FlowScrubResult(connections: connections, compaction: compaction)
    }

    /// Runs one write transaction and says why it kept nothing, if it did not.
    func transaction<Value: Sendable>(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(FlowSinkError) -> Value {
        guard !database.isClosed else { throw .notOpen }
        startTimerIfOwed()
        do {
            return try await database.pool.write(work)
        } catch {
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
        let code = (error as? DatabaseError)?.extendedResultCode.rawValue ?? -1
        if error is FlowValueRefusal || SightDatabase.resultCode(error) == ResultCode.SQLITE_CONSTRAINT.rawValue {
            log.error("Refused to \(job, privacy: .public) (code \(code, privacy: .public))")
            return .refused
        }
        log.error("Could not \(job, privacy: .public) (code \(code, privacy: .public))")
        return .writeFailed
    }
}

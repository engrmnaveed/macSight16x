// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

/// Writes one batch of the pipeline's inside a transaction the caller holds, keeping every rule of the flow tables that
/// a CHECK cannot (store.md §15.4 and §15.7). A rule that is broken throws a `FlowRefusal`, and a CHECK that is broken
/// a database error; either way the caller's transaction keeps nothing.
///
/// It works with the tables' row ids, which SQLite gives and which never leave the store. It reads what it needs from
/// the tables each time: within the transaction they are the only truth.
struct FlowWriter {
    let connection: Database

    /// What the store remembers between batches, as this one leaves it.
    var memory: FlowMemory

    /// Whether this batch took out something that was stored: a revision a far end, or what a session left that is not
    /// to be kept.
    var hasCleared = false

    /// The places this batch cleared connections from, and when those were first seen, until they are settled.
    var forgotten: (places: Set<Int64>, firstSeen: Set<Double>) = ([], [])

    /// When the connections that this batch gave to another actor or session, at the same place, were first seen, until
    /// then.
    var moved: Set<Double> = []

    /// The revision the next write of a connection takes.
    private(set) var next: Int64

    /// What the hours' roll-ups are made by.
    let classifier: DestinationClassifier

    /// The program of each session this batch met, as the session's row has it now.
    var roots: [Int64: StoredRoot] = [:]

    /// The program of each process this batch met, as the process's row has it now.
    var programs: [Int64: FlowProgram] = [:]

    private var runs: [FlowRunID: SafeReading<FlowRun>] = [:]

    /// Starts a batch where the last one ended.
    init(_ connection: Database, memory: FlowMemory, classifier: DestinationClassifier) throws {
        self.connection = connection
        self.memory = memory
        self.classifier = classifier
        let statement = try connection.cachedStatement(sql: StoreSQL.nextRevision)
        next = try Int64.fetchOne(statement) ?? 1
    }

    /// Writes a batch: the sessions first, then what takes sessions back, the connections' changes in their order, and
    /// last what says how far the runs were read.
    mutating func write(_ batch: FlowBatch, room: DiskRoom = DiskRoom(free: { nil })) throws {
        try store(batch.sessions)
        for root in batch.sessionsNotKept {
            try takeBack(root)
        }
        for change in batch.changes {
            try write(change)
        }
        try finishConnections(batch.signatures, room: room)
        for exit in batch.exits {
            try store(exit)
        }
        for gap in batch.gaps {
            try Self.store(gap, in: connection)
        }
        for reading in batch.coverage {
            _ = try run(reading.run)
            try connection.cachedStatement(sql: StoreSQL.coverageStore).execute(arguments: reading.columns.arguments)
        }
        memory.history.observed(minutes: Set(batch.coverage.map(\.minute)).count)
        for progress in batch.runs {
            try advance(progress)
        }
    }

    /// Finish the connections in a batch, or just the signatures left at a stop during a hold.
    mutating func finishConnections(_ signatures: [FlowSignature], room: DiskRoom) throws {
        let listed = try Set(signatures.compactMap { try learn($0) })
        try settleForgotten()
        if !listed.isEmpty {
            var scrub = try FlowScrub(connection, classifier: classifier, room: room)
            scrub.next = next
            let found = try scrub.look(for: .init(processes: listed, actors: nil, renewed: []))
            try room.checkToClear(scrub.extent(of: found), connection)
            if try scrub.clear(found) > 0 {
                hasCleared = true
                next = scrub.next
            }
        }
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": next])
        if hasCleared {
            try SightDatabase.oweCompaction(connection, for: .cleared)
        }
    }

    private mutating func write(_ change: FlowChange) throws {
        switch change {
        case let .opened(opening): try open(opening)
        case let .updated(facts): try update(facts)
        case let .endedInsideGap(end): try endInsideGap(end)
        case let .revised(revision): try revise(revision)
        }
    }

    /// Takes the next revision.
    mutating func takeRevision() -> Int64 {
        defer { next += 1 }
        return next
    }

    /// Offers the next revision to a write that may change no connection, and takes it when the write says it did.
    mutating func takeRevision(for write: (Int64) throws -> Bool) rethrows {
        if try write(next) {
            next += 1
        }
    }

    // MARK: - Runs, gaps and coverage

    /// Records a run and returns the id SQLite gave it.
    static func open(_ run: FlowRun, in connection: Database) throws -> FlowRunID {
        guard run.source != .demo else { throw FlowRefusal.demoSource }
        try connection.cachedStatement(sql: StoreSQL.runInsert).execute(arguments: run.columns.arguments)
        let id = FlowRunID(rawValue: connection.lastInsertedRowID)
        try connection.cachedStatement(sql: StoreSQL.contactsSinceLower)
            .execute(arguments: ["started": run.started.stored])
        return id
    }

    /// The run that something new is written under, as it was opened. One with a code this version does not know takes
    /// nothing new: what was left out of it cannot be told from what it never had.
    mutating func run(_ id: FlowRunID) throws -> FlowRun {
        let run = try reading(of: id)
        guard !run.hasUnknownCode else { throw FlowRefusal.unknownRun }
        return run.value
    }

    /// The run that ends, or in which a connection does. One that lists a source of names of a later version is ended
    /// all the same, or what that version left open would stay open for good: no end rests on such a source.
    mutating func runToEnd(_ id: FlowRunID) throws -> FlowRun {
        try reading(of: id).value
    }

    /// A run, read once a batch.
    private mutating func reading(of id: FlowRunID) throws -> SafeReading<FlowRun> {
        if let run = runs[id] {
            return run
        }
        guard let stored = try FlowReader(connection).reading(of: id) else { throw FlowRefusal.unknownRun }
        let run = SafeReading(value: stored.value.run, hasUnknownCode: stored.hasUnknownCode)
        runs[id] = run
        return run
    }

    private mutating func advance(_ progress: FlowRunProgress) throws {
        let run = try progress.ended == nil ? run(progress.run) : runToEnd(progress.run)
        guard progress.latestLook == nil || run.hasLooks else {
            throw FlowRefusal.lookWithExactTimes
        }
        try connection.cachedStatement(sql: StoreSQL.runAdvance).execute(arguments: [
            "run": progress.run.rawValue, "read_through": progress.readThrough.stored,
            "latest_look": progress.latestLook?.stored, "ended": progress.ended?.stored,
        ])
        guard connection.changesCount == 1 else { throw FlowRefusal.unknownRun }
    }

    static func store(_ gap: FlowGap, in connection: Database) throws {
        guard gap.source != .demo else { throw FlowRefusal.demoSource }
        try connection.cachedStatement(sql: StoreSQL.flowGapStore).execute(arguments: [
            "source": gap.source.code, "stream": gap.stream.code, "start": gap.gap.from.stored,
            "finish": gap.gap.to.stored, "reason": gap.gap.reason.code,
        ])
    }

    // MARK: - Contact history

    /// Whether contacts have been kept for long enough to say that one is the first. The minutes are counted at most
    /// once in a batch, since its own are written after its connections (`ContactHistory`).
    mutating func contactHistoryIsOldEnough() throws -> Bool {
        let statement = try connection.cachedStatement(sql: StoreSQL.contactHistoryMinutes)
        return try memory.history.isOldEnough { limit in
            try Int.fetchOne(statement, arguments: ["limit": limit]) ?? 0
        }
    }
}

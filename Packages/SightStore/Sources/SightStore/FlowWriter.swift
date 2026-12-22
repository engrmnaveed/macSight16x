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
    /// How old, in whole minutes of observed time, the contact history must be before a first contact is worked out.
    static let contactHistoryMinutes = 1440

    let connection: Database

    /// Whether the contact history was old enough, once asked. It never becomes too young again but by erasing.
    private(set) var hasContactHistory: Bool

    /// The revision the next write of a connection takes.
    private(set) var next: Int64

    private var runs: [FlowRunID: FlowRun] = [:]

    /// Starts a batch where the last one ended.
    init(_ connection: Database, hasContactHistory: Bool) throws {
        self.connection = connection
        self.hasContactHistory = hasContactHistory
        let statement = try connection.cachedStatement(sql: StoreSQL.nextRevision)
        next = try Int64.fetchOne(statement) ?? 1
    }

    /// Writes a batch: the sessions first, then the connections' changes in their order, then what says how far the
    /// runs were read.
    mutating func write(_ batch: FlowBatch) throws {
        try store(batch.sessions)
        for change in batch.changes {
            try write(change)
        }
        for exit in batch.exits {
            try store(exit)
        }
        for gap in batch.gaps {
            try store(gap)
        }
        for reading in batch.coverage {
            try connection.cachedStatement(sql: StoreSQL.coverageStore).execute(arguments: reading.columns.arguments)
        }
        for progress in batch.runs {
            try advance(progress)
        }
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": next])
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

    /// The run a change names, as it was opened. Read once a batch.
    mutating func run(_ id: FlowRunID) throws -> FlowRun {
        if let run = runs[id] {
            return run
        }
        guard let run = try FlowReader(connection).run(id)?.run else { throw FlowRefusal.unknownRun }
        runs[id] = run
        return run
    }

    private mutating func advance(_ progress: FlowRunProgress) throws {
        guard try progress.latestLook == nil || run(progress.run).hasLooks else {
            throw FlowRefusal.lookWithExactTimes
        }
        try connection.cachedStatement(sql: StoreSQL.runAdvance).execute(arguments: [
            "run": progress.run.rawValue, "read_through": progress.readThrough.stored,
            "latest_look": progress.latestLook?.stored, "ended": progress.ended?.stored,
        ])
        guard connection.changesCount == 1 else { throw FlowRefusal.unknownRun }
    }

    private func store(_ gap: FlowGap) throws {
        guard gap.source != .demo else { throw FlowRefusal.demoSource }
        try connection.cachedStatement(sql: StoreSQL.flowGapStore).execute(arguments: [
            "source": gap.source.code, "stream": gap.stream.code, "start": gap.gap.from.stored,
            "finish": gap.gap.to.stored, "reason": gap.gap.reason.code,
        ])
    }

    // MARK: - Contact history

    /// Whether contacts have been kept for long enough to say that one is the first.
    mutating func contactHistoryIsOldEnough() throws -> Bool {
        if !hasContactHistory {
            let statement = try connection.cachedStatement(sql: StoreSQL.contactHistoryMinutes)
            let minutes = try Int.fetchOne(statement, arguments: ["limit": Self.contactHistoryMinutes]) ?? 0
            hasContactHistory = minutes >= Self.contactHistoryMinutes
        }
        return hasContactHistory
    }
}

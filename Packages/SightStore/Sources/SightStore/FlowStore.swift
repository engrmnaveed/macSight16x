// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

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

    /// Whether the contact history was old enough to say what is a first contact, once asked. Asking again would cost a
    /// query each batch, and it never becomes too young again but by erasing.
    private var hasContactHistory = false

    /// Makes a store over an open database.
    public init(database: SightDatabase) {
        self.database = database
    }

    /// Records a run the pipeline has begun reading, and returns the identifier the store minted for it.
    public func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID {
        try await transaction("open a run") { connection in
            try FlowWriter.open(run, in: connection)
        }
    }

    /// Writes one batch in one transaction, all or nothing.
    public func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        guard !batch.isEmpty else { return }
        let known = hasContactHistory
        let isOldEnough = try await transaction("write a batch") { connection in
            var writer = try FlowWriter(connection, hasContactHistory: known)
            try writer.write(batch)
            return writer.hasContactHistory
        }
        hasContactHistory = hasContactHistory || isOldEnough
    }

    /// Clears what was stored of where a browser connected, when an app joins the list of browsers: every connection of
    /// the app or program with this key is left with its times and its counts, and its ends, its host and its first
    /// contact not kept (the owner's ruling on browsers, M2-07). Its contacts go, its roll-ups keep only their counts,
    /// and a destination nothing else names goes. Safe to run again. Returns how many connections it changed.
    ///
    /// An agent's session is that agent's activity, a browser it runs included, and is not touched: a key that is
    /// neither an app's nor a program's is refused.
    @discardableResult
    public func scrubFarEnds(of key: ActorKey) async throws(FlowSinkError) -> Int {
        try await transaction("scrub a browser") { connection in
            try FlowScrub(connection).run(key)
        }
    }

    /// Runs one write transaction and says why it kept nothing, if it did not.
    private func transaction<Value: Sendable>(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(FlowSinkError) -> Value {
        guard !database.isClosed else { throw .notOpen }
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
            return .refused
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

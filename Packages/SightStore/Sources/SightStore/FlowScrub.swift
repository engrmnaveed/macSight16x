// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

/// Clears where a browser connected from every flow table, inside one transaction the caller holds (store.md §15.8).
struct FlowScrub {
    private let connection: Database

    init(_ connection: Database) {
        self.connection = connection
    }

    /// Scrubs the actor with a key and returns how many connections it changed. An actor the store never met has none.
    func run(_ key: ActorKey) throws -> Int {
        guard key.kind == .appBundle || key.kind == .programPath else { throw FlowRefusal.notABrowserKey }
        let find = try connection.cachedStatement(sql: StoreSQL.actorFind)
        guard let actor = try Int64.fetchOne(find, arguments: key.columns.arguments) else { return 0 }
        let candidates = try Int64.fetchAll(
            connection.cachedStatement(sql: StoreSQL.scrubCandidates),
            arguments: ["actor": actor]
        )
        let changed = try scrubConnections(of: actor)
        try connection.cachedStatement(sql: StoreSQL.scrubContacts).execute(arguments: ["actor": actor])
        try foldMinutes(of: actor)
        try foldHours(of: actor)
        for destination in candidates {
            try release(destination)
        }
        return changed
    }

    /// The one statement that clears the rows, each with a revision of its own.
    private func scrubConnections(of actor: Int64) throws -> Int {
        let next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        try connection.cachedStatement(sql: StoreSQL.scrubFlows).execute(arguments: ["actor": actor, "next": next])
        let changed = connection.changesCount
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise)
            .execute(arguments: ["next": next + Int64(changed)])
        return changed
    }

    /// Folds the actor's minutes into one row a minute, source and session, to the destination not kept. What they
    /// counted stays, a minute whose connections are gone included.
    private func foldMinutes(of actor: Int64) throws {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.scrubMinuteTotals), ["actor": actor])
        let delete = try connection.cachedStatement(sql: StoreSQL.scrubMinuteDelete)
        let insert = try connection.cachedStatement(sql: StoreSQL.scrubMinuteInsert)
        for row in rows {
            let total = try RollUpTotal(row, actor: actor)
            try delete.execute(arguments: total.key.arguments)
            try insert.execute(arguments: (total.key + total.counts).arguments)
        }
    }

    /// Folds the actor's hours into one row an hour, source and session, of the class not kept.
    private func foldHours(of actor: Int64) throws {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.scrubHourTotals), ["actor": actor])
        let delete = try connection.cachedStatement(sql: StoreSQL.scrubHourDelete)
        let insert = try connection.cachedStatement(sql: StoreSQL.scrubHourInsert)
        for row in rows {
            let total = try RollUpTotal(row, actor: actor)
            try delete.execute(arguments: total.key.arguments)
            try insert.execute(arguments: (total.key + total.counts).arguments)
        }
    }

    /// Deletes a destination nothing names any more, or, where others contacted it too, takes its times from theirs.
    private func release(_ destination: Int64) throws {
        try connection.cachedStatement(sql: StoreSQL.destinationDeleteUnnamed).execute(arguments: ["id": destination])
        guard connection.changesCount == 0 else { return }
        try connection.cachedStatement(sql: StoreSQL.destinationRecount).execute(arguments: ["id": destination])
    }
}

/// Several roll-up rows added into one. Its byte sums are held at `Int64.max` rather than overflowing.
struct RollUpTotal {
    /// What the total is of.
    let key: FlowColumns

    /// The total's counts.
    let counts: FlowColumns

    /// Reads one row of `StoreSQL.scrubMinuteTotals` or `StoreSQL.scrubHourTotals`.
    init(_ row: FlowRow, actor: Int64) throws {
        key = try [
            "start": Self.number("start", row), "source": Self.number("source", row), "actor": actor,
            "session": Self.number("session", row),
        ]
        counts = try [
            "connections": Self.number("connections", row), "exact_starts": Self.number("exact_starts", row),
            "ended": Self.number("ended", row), "bytes_known": Self.number("bytes_known", row),
            "bytes_unknown": Self.number("bytes_unknown", row),
            "bytes_sent": Self.sum(high: row.optional("sent_high"), low: row.optional("sent_low")),
            "bytes_received": Self.sum(high: row.optional("received_high"), low: row.optional("received_low")),
        ]
    }

    private static func number(_ column: String, _ row: FlowRow) throws -> Int64? {
        try row.optional(column)
    }

    /// A sum from the sums of its values' upper and lower 32 bits, or `nil` where nothing was added.
    static func sum(high: Int64?, low: Int64?) -> Int64? {
        guard let high, let low else { return nil }
        let upper = high.multipliedReportingOverflow(by: 1 << 32)
        let total = upper.partialValue.addingReportingOverflow(low)
        return upper.overflow || total.overflow ? .max : total.partialValue
    }
}

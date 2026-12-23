// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

/// Clears where the browsers connected from every flow table, inside one transaction the caller holds, so that nothing
/// stored for any other actor tells of it either (store.md §15.8).
struct FlowScrub {
    private let connection: Database

    /// The revision the next connection changed takes.
    private var next: Int64

    /// Whether anything was cleared: a connection, or a contact or a roll-up whose connections are gone.
    private(set) var hasCleared = false

    init(_ connection: Database) throws {
        self.connection = connection
        next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
    }

    /// Refuses a list that names an actor that cannot be a browser: an agent, macOS, or one that is not known.
    static func check(_ browsers: Set<ActorKey>) throws {
        guard browsers.allSatisfy({ $0.kind == .appBundle || $0.kind == .programPath }) else {
            throw FlowRefusal.notABrowserKey
        }
    }

    /// Scrubs the actors with some keys and returns how many connections it cleared. An actor the store never met has
    /// none.
    mutating func run(_ browsers: Set<ActorKey>) throws -> Int {
        let find = try connection.cachedStatement(sql: StoreSQL.actorFind)
        let actors = try browsers.compactMap { try Int64.fetchOne(find, arguments: $0.columns.arguments) }
        var cleared = 0
        let changes = connection.totalChangesCount
        for actor in actors.sorted() {
            cleared += try scrub(actor)
        }
        hasCleared = connection.totalChangesCount > changes
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": next])
        if hasCleared {
            try SightDatabase.oweCompaction(connection)
        }
        return cleared
    }

    private mutating func scrub(_ actor: Int64) throws -> Int {
        let places = try FlowRow.fetchAll(
            connection.cachedStatement(sql: StoreSQL.scrubCandidates),
            ["actor": actor]
        )
        try connection.cachedStatement(sql: StoreSQL.scrubFlows).execute(arguments: ["actor": actor, "next": next])
        let cleared = connection.changesCount
        next += Int64(cleared)
        try connection.cachedStatement(sql: StoreSQL.scrubContacts).execute(arguments: ["actor": actor])
        try foldMinutes(of: actor)
        try foldHours(of: actor)
        for row in places {
            let place = try FlowPlace(id: row.value("destination"), connection: connection)
            // Where something else was there before the actor, others' answers never rested on it.
            if try !row.value("others_before") {
                next += try place.renewFirstOfMac(revision: next) ? 1 : 0
                next += try place.endOtherFirst(revision: next) ? 1 : 0
            }
            try place.release()
        }
        return cleared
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

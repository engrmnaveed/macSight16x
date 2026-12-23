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

    private var rollUps: FlowRollUps

    init(_ connection: Database, classifier: DestinationClassifier) throws {
        self.connection = connection
        next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        rollUps = try FlowRollUps(connection, classifier: classifier)
    }

    /// Scrubs every actor that is a listed browser and returns how many connections it cleared.
    mutating func run(_ browsers: BrowserList) throws -> Int {
        var cleared = 0
        let changes = connection.totalChangesCount
        for actor in try actors(in: browsers) {
            cleared += try scrub(actor)
        }
        hasCleared = connection.totalChangesCount > changes
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": next])
        if hasCleared {
            try SightDatabase.oweCompaction(connection, for: .cleared)
        }
        return cleared
    }

    /// The rows of the apps and programs that a list holds. One whose key cannot be read is no path it could hold.
    private func actors(in browsers: BrowserList) throws -> [Int64] {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.scrubActors), [:])
        return try rows.compactMap { row in
            guard let key = try? row.actorKey(), browsers.holds(key) else { return nil }
            return try row.value("id")
        }
    }

    private mutating func scrub(_ actor: Int64) throws -> Int {
        let places = try FlowRow.fetchAll(
            connection.cachedStatement(sql: StoreSQL.scrubCandidates),
            ["actor": actor]
        )
        // A connection revised since the roll-ups were last made may still be counted under the actor it had before.
        let unrolled = try Double.fetchSet(
            connection.cachedStatement(sql: StoreSQL.scrubUnrolled),
            arguments: ["actor": actor]
        )
        try connection.cachedStatement(sql: StoreSQL.scrubFlows).execute(arguments: ["actor": actor, "next": next])
        let cleared = connection.changesCount
        next += Int64(cleared)
        try connection.cachedStatement(sql: StoreSQL.scrubContacts).execute(arguments: ["actor": actor])
        try foldMinutes(of: actor)
        try foldHours(of: actor)
        try rollUps.forgetFarEnds(firstSeen: unrolled)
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
        try fold(rows, of: actor, to: .notKeptDestination, deleting: delete, storing: .minute)
    }

    /// Folds the actor's hours into one row an hour, source and session, of the class not kept.
    private func foldHours(of actor: Int64) throws {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.scrubHourTotals), ["actor": actor])
        let delete = try connection.cachedStatement(sql: StoreSQL.scrubHourDelete)
        try fold(rows, of: actor, to: .notKeptClass, deleting: delete, storing: .hour)
    }

    private func fold(
        _ totals: [FlowRow],
        of actor: Int64,
        to place: RollUpKey.Place,
        deleting delete: Statement,
        storing tier: RollUpTier
    ) throws {
        let store = try FlowRollUps.store(tier, connection)
        for row in totals {
            let whose: FlowColumns = try [
                "start": row.value("start") as Int64, "source": row.value("source") as Int64, "actor": actor,
                "session": row.optional("session") as Int64?,
            ]
            try delete.execute(arguments: whose.arguments)
            try store.execute(arguments: (whose + place.columns + RollUpCounts(row).columns).arguments)
        }
    }
}

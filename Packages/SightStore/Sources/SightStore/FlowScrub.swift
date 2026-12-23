// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

/// Clears where the browsers connected from every flow table, inside one transaction the caller holds, so that nothing
/// stored for any other actor tells of it either (store.md §15.8).
struct FlowScrub {
    let connection: Database

    /// The revision the next connection changed takes.
    var next: Int64

    /// Whether anything was cleared: a connection, or a contact or a roll-up whose connections are gone.
    private(set) var hasCleared = false

    var rollUps: FlowRollUps

    init(_ connection: Database, classifier: DestinationClassifier) throws {
        self.connection = connection
        next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        rollUps = try FlowRollUps(connection, classifier: classifier)
    }

    /// Scrubs every actor that is a listed browser and returns how many connections it cleared.
    mutating func run(_ browsers: BrowserList) throws -> Int {
        try clearing { scrub in
            var cleared = 0
            for actor in try scrub.actors(in: browsers) {
                cleared += try scrub.scrub(actor)
            }
            return cleared
        }
    }

    /// Does some clearing, which returns how many connections it cleared. If it changed anything, saves the next
    /// revision and makes a compaction owed, in the same transaction.
    mutating func clearing(_ work: (inout FlowScrub) throws -> Int) throws -> Int {
        let changes = connection.totalChangesCount
        let cleared = try work(&self)
        guard connection.totalChangesCount > changes else { return cleared }
        hasCleared = true
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": next])
        try SightDatabase.oweCompaction(connection, for: .cleared)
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
        let minutes = try connection.cachedStatement(sql: StoreSQL.scrubMinuteTotals)
        try fold(.minute, FlowRow.fetchAll(minutes, ["actor": actor]), of: actor)
        let hours = try connection.cachedStatement(sql: StoreSQL.scrubHourTotals)
        try fold(.hour, FlowRow.fetchAll(hours, ["actor": actor]), of: actor)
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

    /// Writes an actor's minutes or hours as one row for each start, source and session, given added up: to the
    /// destination not kept, or of the class not kept. What they counted stays, a minute whose connections are gone
    /// included.
    func fold(_ tier: RollUpTier, _ totals: [FlowRow], of actor: Int64) throws {
        let store = try FlowRollUps.store(tier, connection)
        let (delete, place): (Statement, RollUpKey.Place) = switch tier {
        case .minute: try (connection.cachedStatement(sql: StoreSQL.scrubMinuteDelete), .notKeptDestination)
        case .hour: try (connection.cachedStatement(sql: StoreSQL.scrubHourDelete), .notKeptClass)
        }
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

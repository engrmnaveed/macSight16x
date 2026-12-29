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

    /// How much room there is on the disk. It is asked before anything is changed.
    let room: DiskRoom

    /// The most rows one statement reads or changes, but for those of one moment, one minute or one hour, which go
    /// together. SQLite holds what a statement changes in memory until it is done, and the rows it gave are held here.
    var rowsAtOnce = 500

    /// A place that an actor reached, and whether something else had been there before it.
    private struct Reached {
        let destination: Int64
        let othersBefore: Bool
    }

    init(_ connection: Database, classifier: DestinationClassifier, room: DiskRoom) throws {
        self.connection = connection
        self.room = room
        next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        rollUps = try FlowRollUps(connection, classifier: classifier)
    }

    /// Scrubs every actor that is a listed browser and returns how many connections it cleared.
    mutating func run(_ browsers: BrowserList) throws -> Int {
        try clearing { scrub in
            let (actors, extent) = try scrub.leftToClear(of: scrub.actors(in: browsers))
            try scrub.room.checkToClear(extent, scrub.connection)
            return try actors.reduce(0) { try $0 + scrub.scrub($1) }
        }
    }

    /// Those of some actors that have anything left to clear, and how much it is of them all.
    private func leftToClear(of actors: [Int64]) throws -> (actors: [Int64], extent: FlowClearingExtent) {
        let statement = try connection.cachedStatement(sql: StoreSQL.scrubExtent)
        let kinds: [WritableKeyPath<FlowClearingExtent, Int64>] = [\.connections, \.contacts, \.minutes, \.hours]
        var (left, extent): (Set<Int64>, FlowClearingExtent) = ([], FlowClearingExtent())
        try FlowRow.forEach(statement, ["actors": FlowColumns.list(actors)]) { row in
            let (kind, found): (Int, Int64) = try (row.value("kind"), row.value("found"))
            extent[keyPath: kinds[kind]] += found
            try left.insert(row.value("actor"))
        }
        return (left.sorted(), extent)
    }

    /// Does some clearing, which returns how many connections it cleared. If it changed anything, saves the next
    /// revision and makes a compaction owed, in the same transaction.
    mutating func clearing(_ work: (inout FlowScrub) throws -> Int) throws -> Int {
        let changes = connection.totalChangesCount
        try connection.execute(sql: StoreSQL.clearingPragma)
        // Where this fails, later writes hold fewer pages than they could, and nothing else differs.
        defer { try? connection.execute(sql: StoreSQL.clearedPragma) }
        let cleared = try work(&self)
        guard connection.totalChangesCount > changes else { return cleared }
        hasCleared = true
        try connection.cachedStatement(sql: StoreSQL.nextRevisionRaise).execute(arguments: ["next": next])
        try SightDatabase.oweCompaction(connection, for: .cleared)
        return cleared
    }

    /// The rows of the apps and programs that a list holds. One whose key cannot be read is no path it could hold. What
    /// is damaged beside the path hides none.
    private func actors(in browsers: BrowserList) throws -> [Int64] {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.scrubActors), [:])
        return try rows.compactMap { row in
            guard let key = try row.actorPlace(), browsers.holds(key) else { return nil }
            return try row.value("id")
        }
    }

    private mutating func scrub(_ actor: Int64) throws -> Int {
        let candidates = try connection.cachedStatement(sql: StoreSQL.scrubCandidates)
        let places = try FlowRow.read(candidates, ["actor": actor]) { row in
            try Reached(destination: row.value("destination"), othersBefore: row.value("others_before"))
        }.sorted { $0.destination < $1.destination }
        // A connection revised since the roll-ups were last made may still be counted under the actor it had before.
        let unrolled = try Double.fetchSet(
            connection.cachedStatement(sql: StoreSQL.scrubUnrolled),
            arguments: ["actor": actor]
        )
        let cleared = try clearFlows(of: actor)
        try deleteContacts(of: actor, at: places)
        try fold(.minute, of: actor)
        try fold(.hour, of: actor)
        try rollUps.forgetFarEnds(firstSeen: unrolled)
        for reached in places {
            let place = FlowPlace(id: reached.destination, connection: connection)
            // Where something else was there before the actor, others' answers never rested on it.
            if !reached.othersBefore {
                next += try place.renewFirstOfMac(revision: next) ? 1 : 0
                next += try place.endOtherFirst(revision: next) ? 1 : 0
            }
            try place.release()
        }
        return cleared
    }

    /// Deletes an actor's contacts, some at a time. The places are in order, and every contact is at one of them.
    private func deleteContacts(of actor: Int64, at places: [Reached]) throws {
        let delete = try connection.cachedStatement(sql: StoreSQL.scrubContacts)
        for part in places.parts(of: rowsAtOnce) {
            try delete.execute(arguments: [
                "actor": actor, "from": part.first?.destination, "through": part.last?.destination,
            ])
        }
    }

    /// Clears an actor's connections, some at a time by when they were first seen, all of one moment together.
    private mutating func clearFlows(of actor: Int64) throws -> Int {
        let bound = try connection.cachedStatement(sql: StoreSQL.scrubBound)
        let flows = try connection.cachedStatement(sql: StoreSQL.scrubFlows)
        let count = rowsAtOnce
        return try clearInParts(from: -Double.infinity, through: .infinity, after: \.nextUp, bound: { from in
            try Double.fetchOne(bound, arguments: ["actor": actor, "from": from, "count": count])
        }, clear: { part, next in
            try flows.execute(arguments: [
                "actor": actor, "from": part.lowerBound, "to": part.upperBound, "next": next,
            ])
        })
    }

    /// Clears connections in parts, and returns how many. Each takes the next revision.
    mutating func clearInParts<Place: Comparable>(
        from first: Place,
        through last: Place,
        after: (Place) -> Place,
        bound: (Place) throws -> Place?,
        clear: (Range<Place>, Int64) throws -> Void
    ) throws -> Int {
        var cleared = 0
        var revision = next
        try Self.inParts(from: first, through: last, after: after, bound: bound) { part in
            try clear(part, revision)
            cleared += connection.changesCount
            revision += Int64(connection.changesCount)
        }
        next = revision
        return cleared
    }

    /// Does something in parts that follow each other along an index. Done in one, a busy app's thirty days took
    /// hundreds of megabytes (store.md §15.8).
    ///
    /// `bound` gives where the part after the one that begins at a place begins, or `nil` when it is the last.
    private static func inParts<Place: Comparable>(
        from first: Place,
        through last: Place,
        after: (Place) -> Place,
        bound: (Place) throws -> Place?,
        work: (Range<Place>) throws -> Void
    ) throws {
        var from = first
        while true {
            let bound = try bound(from)
            let to = bound.map { max($0, after(from)) } ?? last
            try work(from ..< to)
            guard bound != nil else { return }
            from = to
        }
    }

    /// Folds all of an actor's minutes or hours that say where.
    private func fold(_ tier: RollUpTier, of actor: Int64) throws {
        let (bound, totals): (Statement, Statement) = switch tier {
        case .minute: try (
                connection.cachedStatement(sql: StoreSQL.scrubMinuteBound),
                connection.cachedStatement(sql: StoreSQL.scrubMinuteTotals)
            )
        case .hour: try (
                connection.cachedStatement(sql: StoreSQL.scrubHourBound),
                connection.cachedStatement(sql: StoreSQL.scrubHourTotals)
            )
        }
        try Self.inParts(from: Int64.min, through: .max, after: { $0 + 1 }, bound: { from in
            try Int64.fetchOne(bound, arguments: ["from": from, "count": rowsAtOnce])
        }, work: { part in
            let whose: FlowColumns = ["actor": actor, "from": part.lowerBound, "to": part.upperBound]
            try fold(tier, FlowRow.fetchAll(totals, whose), of: actor)
        })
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

extension Array {
    /// The elements in their order, so many at a time: a list that is given to a statement is held in memory as text.
    func parts(of size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0...].prefix(size) }
    }
}

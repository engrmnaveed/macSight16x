// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// Clears where a browser's programs connected under an actor that has other programs too, as macOS (store.md §15.8).
///
/// The actor keeps what its other connections show. Its contacts are made again from the connections still stored, and
/// where its roll-ups count some that are gone, they stop saying where: nothing tells whether those were the browser's.
/// In doubt less is kept.
extension FlowScrub {
    /// An actor at a place.
    private struct Pair: Hashable {
        let actor: Int64
        let destination: Int64
    }

    /// What there is of the connections about to be cleared.
    private struct Found {
        /// Where each actor went. A far end that was not known is at no place.
        var pairs: Set<Pair> = []

        /// When each actor's connections were first seen.
        var firstSeen: [Int64: Set<Double>] = [:]

        /// When those were that the roll-ups may still count under another actor.
        var unrolled: Set<Double> = []

        /// Each place, and whether something else was there before the browser.
        var places: [Int64: Bool] = [:]

        var actors: [Int64] {
            firstSeen.keys.sorted()
        }
    }

    /// Clears every connection of a browser's program that still has its far end, and returns how many. It looks for
    /// them itself: what was found before the transaction may have changed since.
    mutating func runPrograms(_ browsers: BrowserList) throws -> Int {
        try clearing { scrub in
            let processes = try FlowBrowserPrograms.processes(of: browsers, in: scrub.connection)
            return try processes.isEmpty ? 0 : scrub.clear(["processes": FlowColumns.list(processes)])
        }
    }

    private mutating func clear(_ processes: FlowColumns) throws -> Int {
        var found = try look(for: processes)
        let flows = try connection.cachedStatement(sql: StoreSQL.programFlows)
        try flows.execute(arguments: (processes + ["next": next]).arguments)
        let cleared = connection.changesCount
        next += Int64(cleared)

        for actor in found.actors {
            for destination in try renewContacts(of: actor) {
                found.pairs.insert(Pair(actor: actor, destination: destination))
                found.places[destination] = found.places[destination] ?? false
            }
        }
        try renewFirsts(found)
        var named = Set(found.places.keys)
        for actor in found.actors {
            for tier in RollUpTier.allCases {
                try named.formUnion(foldWhereDoubtful(tier, of: actor, found.firstSeen[actor] ?? []))
            }
        }
        try rollUps.forgetFarEnds(firstSeen: found.unrolled)
        for destination in named.sorted() {
            try FlowPlace(id: destination, connection: connection).release()
        }
        return cleared
    }

    private func look(for processes: FlowColumns) throws -> Found {
        var found = Found()
        for row in try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.programContacts), processes) {
            let actor: Int64 = try row.value("actor")
            found.firstSeen[actor] = []
            if let destination: Int64 = try row.optional("destination") {
                found.pairs.insert(Pair(actor: actor, destination: destination))
            }
        }
        let firstSeen = try connection.cachedStatement(sql: StoreSQL.programFirstSeen)
        for actor in found.actors {
            found.firstSeen[actor] = try Double.fetchSet(firstSeen, arguments: (processes + ["actor": actor]).arguments)
        }
        let unrolled = try connection.cachedStatement(sql: StoreSQL.programUnrolled)
        found.unrolled = try Double.fetchSet(unrolled, arguments: processes.arguments)
        for row in try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.programPlaces), processes) {
            let destination: Int64 = try row.value("destination")
            found.places[destination] = try row.value("others_before") as Bool
        }
        return found
    }

    /// Makes an actor's contacts again from the connections it still has, and returns the places where that changed
    /// one. A contact that none of them backs goes: the browser may have been the one that made it.
    private func renewContacts(of actor: Int64) throws -> [Int64] {
        let astray = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.contactsAstray), ["actor": actor])
        return try astray.map { row in
            let destination: Int64 = try row.value("destination")
            let contact: FlowColumns = ["actor": actor, "destination": destination]
            if let first: Double = try row.optional("first_seen"), let last: Double = try row.optional("last_seen") {
                try connection.cachedStatement(sql: StoreSQL.contactSet)
                    .execute(arguments: (contact + ["first_seen": first, "last_seen": last]).arguments)
            } else {
                try connection.cachedStatement(sql: StoreSQL.contactDelete).execute(arguments: contact.arguments)
            }
            return destination
        }
    }

    /// Works out again which connection is an actor's first at a place, and which is this Mac's.
    private mutating func renewFirsts(_ found: Found) throws {
        for pair in found.pairs.sorted(by: { ($0.destination, $0.actor) < ($1.destination, $1.actor) }) {
            let place = FlowPlace(id: pair.destination, connection: connection)
            next += try place.renewFirst(of: pair.actor, revision: next) ? 1 : 0
        }
        // Where something else was there before the browser, others' answers never rested on it.
        for (destination, othersBefore) in found.places.sorted(by: { $0.key < $1.key }) where !othersBefore {
            let place = FlowPlace(id: destination, connection: connection)
            next += try place.renewFirstOfMac(revision: next) ? 1 : 0
            next += try place.endOtherFirst(revision: next) ? 1 : 0
        }
    }

    /// Folds an actor's rows of some minutes or hours into the place not kept: of those a cleared connection was first
    /// seen in, and of those that count more connections than the actor still has. The job makes the first again where
    /// every connection is still stored, since a cleared one has a new revision. Returns the places the rows named.
    private func foldWhereDoubtful(
        _ tier: RollUpTier,
        of actor: Int64,
        _ firstSeen: Set<Double>
    ) throws -> Set<Int64> {
        let (short, totals) = switch tier {
        case .minute: try (
                connection.cachedStatement(sql: StoreSQL.actorMinutesShort),
                connection.cachedStatement(sql: StoreSQL.actorMinuteTotals)
            )
        case .hour: try (
                connection.cachedStatement(sql: StoreSQL.actorHoursShort),
                connection.cachedStatement(sql: StoreSQL.actorHourTotals)
            )
        }
        let starts = try Int64.fetchSet(short, arguments: ["actor": actor])
            .union(firstSeen.compactMap(tier.start))
        let these: FlowColumns = try ["actor": actor, "starts": FlowColumns.list(starts.sorted())]
        var named: Set<Int64> = []
        if tier == .minute {
            let places = try connection.cachedStatement(sql: StoreSQL.actorMinutePlaces)
            named = try Int64.fetchSet(places, arguments: these.arguments)
        }
        try fold(tier, FlowRow.fetchAll(totals, these), of: actor)
        return named
    }
}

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
    /// Some minutes or hours of an actor, by their starts in order.
    private struct Fold {
        let tier: RollUpTier
        let actor: Int64
        let starts: [Int64]

        func columns() throws -> FlowColumns {
            try ["actor": actor, "starts": FlowColumns.list(starts)]
        }
    }

    /// What there is of the connections about to be cleared. A long history has millions of them, so nothing here is
    /// kept for each.
    private struct Found {
        var connections: Int64 = 0

        /// Where each actor went. A far end that was not known is at no place.
        var pairs: Set<Pair> = []

        /// The minutes each actor's connections were first seen in, those apart that no clock gives.
        var minutes: [Int64: Set<Int64>] = [:]

        /// When those were first seen that the roll-ups may still count under another actor.
        var unrolled: Set<Double> = []

        /// Each place, and whether something else was there before the browser.
        var places: [Int64: Bool] = [:]

        /// The minutes and the hours of each actor whose rows stop saying where.
        var folds: [Fold] = []

        var actors: [Int64] {
            minutes.keys.sorted()
        }

        mutating func meet(_ actor: Int64, firstSeen: Double, isUnrolled: Bool) {
            connections += 1
            // Taken out meanwhile, so that it is not copied for each.
            var met = minutes.removeValue(forKey: actor) ?? []
            if let minute = RollUpTier.minute.start(of: firstSeen) {
                met.insert(minute)
            }
            minutes[actor] = met
            if isUnrolled {
                unrolled.insert(firstSeen)
            }
        }
    }

    /// Clears every connection of a browser's program that still has its far end, and returns how many. It looks for
    /// them itself: what was found before the transaction may have changed since.
    mutating func runPrograms(_ browsers: BrowserList) throws -> Int {
        try clearing { scrub in
            let processes = try FlowBrowserPrograms.processes(of: browsers, in: scrub.connection)
            guard !processes.isEmpty else { return 0 }
            let found = try scrub.look(for: processes)
            try scrub.room.checkToClear(scrub.extent(of: found), scrub.connection)
            return try scrub.clear(processes, found)
        }
    }

    /// How much there is to clear: a contact made again is one that already says something else than the connections
    /// stored, or one that a cleared connection backs.
    private func extent(of found: Found) throws -> FlowClearingExtent {
        func count(_ statement: Statement, _ columns: FlowColumns) throws -> Int64 {
            try Int64.fetchOne(statement, arguments: columns.arguments) ?? 0
        }
        let minutes = try connection.cachedStatement(sql: StoreSQL.actorMinuteRows)
        let hours = try connection.cachedStatement(sql: StoreSQL.actorHourRows)
        var extent = FlowClearingExtent(connections: found.connections, contacts: found.connections)
        for actor in found.actors {
            extent.contacts += try Int64(contactsAstray(of: actor).count)
        }
        for fold in found.folds {
            switch fold.tier {
            case .minute: extent.minutes += try count(minutes, fold.columns())
            case .hour: extent.hours += try count(hours, fold.columns())
            }
        }
        return extent
    }

    private mutating func clear(_ processes: [Int64], _ met: Found) throws -> Int {
        var found = met
        var cleared = 0
        for process in processes {
            cleared += try clearFlows(ofProcess: process)
        }

        for actor in found.actors {
            for destination in try renewContacts(of: actor) {
                found.pairs.insert(Pair(actor: actor, destination: destination))
                found.places[destination] = found.places[destination] ?? false
            }
        }
        try renewFirsts(found.pairs, at: found.places)
        var named = Set(found.places.keys)
        for fold in found.folds {
            try named.formUnion(make(fold))
        }
        try rollUps.forgetFarEnds(firstSeen: found.unrolled)
        for destination in named.sorted() {
            try FlowPlace(id: destination, connection: connection).release()
        }
        return cleared
    }

    /// Clears a process's connections, some at a time in the order they were stored.
    private mutating func clearFlows(ofProcess process: Int64) throws -> Int {
        let bound = try connection.cachedStatement(sql: StoreSQL.programBound)
        let flows = try connection.cachedStatement(sql: StoreSQL.programFlows)
        let count = rowsAtOnce
        return try clearInParts(from: 0, through: .max, after: { $0 + 1 }, bound: { from in
            try Int64.fetchOne(bound, arguments: ["process": process, "from": from, "count": count])
        }, clear: { part, next in
            try flows.execute(arguments: [
                "process": process, "from": part.lowerBound, "to": part.upperBound, "next": next,
            ])
        })
    }

    // MARK: - What there is

    private func look(for processes: [Int64]) throws -> Found {
        var found = Found()
        var places: [Int64: Earliest] = [:]
        let flows = try connection.cachedStatement(sql: StoreSQL.programFound)
        for part in processes.parts(of: rowsAtOnce) {
            try FlowRow.forEach(flows, ["processes": FlowColumns.list(Array(part))]) { row in
                let (actor, firstSeen): (Int64, Double) = try (row.value("actor"), row.value("first_seen"))
                try found.meet(actor, firstSeen: firstSeen, isUnrolled: row.value("unrolled"))
                guard let destination: Int64 = try row.optional("destination") else { return }
                found.pairs.insert(Pair(actor: actor, destination: destination))
                let flow: Int64 = try row.value("id")
                if flow < places[destination]?.flow ?? .max {
                    let isNew: Bool? = try row.optional("new_for_mac")
                    places[destination] = Earliest(flow: flow, firstSeen: firstSeen, wasNotNew: isNew == false)
                }
            }
        }
        found.places = try othersBefore(at: places, reachedBy: Set(found.pairs.map(\.actor)))
        found.folds = try found.actors.flatMap { actor in
            try RollUpTier.allCases.flatMap { try doubtful($0, of: actor, found.minutes[actor] ?? []) }
        }
        return found
    }

    /// The minutes or the hours of an actor that a cleared connection was first seen in, and those that count more
    /// connections than the actor still has, some at a time. Clearing takes no connection from an actor, so they are
    /// the same after it.
    private func doubtful(_ tier: RollUpTier, of actor: Int64, _ minutes: Set<Int64>) throws -> [Fold] {
        let short = switch tier {
        case .minute: try connection.cachedStatement(sql: StoreSQL.actorMinutesShort)
        case .hour: try connection.cachedStatement(sql: StoreSQL.actorHoursShort)
        }
        let met = minutes.compactMap { tier.start(of: Double($0)) }
        let starts = try Int64.fetchSet(short, arguments: ["actor": actor]).union(met).sorted()
        return starts.parts(of: rowsAtOnce).map { Fold(tier: tier, actor: actor, starts: Array($0)) }
    }

    /// Folds an actor's rows of some minutes or hours into the place not kept. The job makes those again of which every
    /// connection is still stored, since a cleared one has a new revision. Returns the places the rows named.
    private func make(_ doubtful: Fold) throws -> Set<Int64> {
        var named: Set<Int64> = []
        let columns = try doubtful.columns()
        let totals: Statement
        switch doubtful.tier {
        case .minute:
            let places = try connection.cachedStatement(sql: StoreSQL.actorMinutePlaces)
            named = try Int64.fetchSet(places, arguments: columns.arguments)
            totals = try connection.cachedStatement(sql: StoreSQL.actorMinuteTotals)
        case .hour:
            totals = try connection.cachedStatement(sql: StoreSQL.actorHourTotals)
        }
        try fold(doubtful.tier, FlowRow.fetchAll(totals, columns), of: doubtful.actor)
        return named
    }
}

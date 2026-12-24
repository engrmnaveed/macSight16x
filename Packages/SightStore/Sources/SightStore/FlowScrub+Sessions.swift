// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// Clears where some of an agent's sessions connected, and leaves its other sessions what they show (store.md §15.8).
///
/// The connections, the minutes and the hours carry their session, so those of others are not touched. A contact and a
/// first contact are the agent's, whichever of its sessions made them, and are worked out again.
extension FlowScrub {
    /// What there is to clear of some sessions. A long history has millions of connections, so nothing here is kept for
    /// each.
    private struct Found {
        /// The sessions of which anything says where they connected.
        var sessions: Set<Int64> = []

        var connections: Int64 = 0

        /// Where each agent went. A far end that was not known is at no place.
        var pairs: Set<Pair> = []

        /// Each of these places, and whether something else was there before the browser.
        var places: [Int64: Bool] = [:]

        /// When those connections were first seen that the roll-ups may still count in another session or under
        /// another actor.
        var unrolled: Set<Double> = []

        /// The minutes and the hours that say where, how many rows of them do, and the places they name.
        var starts: [RollUpTier: Set<Int64>] = [:]
        var rows: [RollUpTier: Int64] = [:]
        var minutePlaces: Set<Int64> = []

        /// When each agent's sessions can have begun a connection.
        var spans: [Int64: [ClosedRange<Double>]] = [:]

        mutating func meet(_ tier: RollUpTier, _ start: Int64, of session: Int64) {
            sessions.insert(session)
            starts[tier, default: []].insert(start)
            rows[tier, default: 0] += 1
        }
    }

    /// Clears every session that the list has cleared and of which anything says where it connected, and returns how
    /// many connections it cleared. It looks for them itself: what was found before the transaction may have changed
    /// since.
    mutating func runSessions(_ browsers: BrowserList) throws -> Int {
        try clearing { scrub in
            let sessions = try FlowBrowserSessions.sessions(of: browsers, in: scrub.connection)
            guard !sessions.isEmpty else { return 0 }
            let found = try scrub.look(at: sessions)
            guard !found.sessions.isEmpty else { return 0 }
            try scrub.room.checkToClear(scrub.extent(of: found), scrub.connection)
            return try scrub.clear(found)
        }
    }

    /// How much there is to clear, counted as for programs.
    private func extent(of found: Found) throws -> FlowClearingExtent {
        var extent = FlowClearingExtent(
            connections: found.connections,
            contacts: found.connections,
            minutes: found.rows[.minute] ?? 0,
            hours: found.rows[.hour] ?? 0
        )
        for (actor, spans) in found.spans {
            extent.contacts += try Int64(contactsAstray(of: actor, clearedIn: spans).count)
        }
        return extent
    }

    /// Each step reads what the one before it left. The minutes come after the contacts and the first contacts, which
    /// do not ask them, and the places last, since any of these may name one.
    private mutating func clear(_ found: Found) throws -> Int {
        var (pairs, places) = (found.pairs, found.places)
        var cleared = 0
        for session in found.sessions.sorted() {
            cleared += try clearFlows(ofSession: session)
        }
        for (actor, spans) in found.spans.sorted(by: { $0.key < $1.key }) {
            for destination in try renewContacts(of: actor, clearedIn: spans) {
                pairs.insert(Pair(actor: actor, destination: destination))
                places[destination] = places[destination] ?? false
            }
        }
        try renewFirsts(pairs, at: places)
        for tier in RollUpTier.allCases {
            try fold(tier, of: found)
        }
        try rollUps.forgetFarEnds(firstSeen: found.unrolled)
        for destination in found.minutePlaces.union(places.keys).sorted() {
            try FlowPlace(id: destination, connection: connection).release()
        }
        return cleared
    }

    /// Clears a session's connections, some at a time by when they were first seen, all of one moment together.
    private mutating func clearFlows(ofSession session: Int64) throws -> Int {
        let bound = try connection.cachedStatement(sql: StoreSQL.sessionBound)
        let flows = try connection.cachedStatement(sql: StoreSQL.sessionFlows)
        let count = rowsAtOnce
        return try clearInParts(from: -Double.infinity, through: .infinity, after: \.nextUp, bound: { from in
            try Double.fetchOne(bound, arguments: ["session": session, "from": from, "count": count])
        }, clear: { part, next in
            try flows.execute(arguments: [
                "session": session, "from": part.lowerBound, "to": part.upperBound, "next": next,
            ])
        })
    }

    /// Folds the sessions' minutes or hours that say where, some at a time. Each row counts for one session, so no
    /// other row tells of them.
    private func fold(_ tier: RollUpTier, of found: Found) throws {
        let totals = switch tier {
        case .minute: try connection.cachedStatement(sql: StoreSQL.sessionMinuteTotals)
        case .hour: try connection.cachedStatement(sql: StoreSQL.sessionHourTotals)
        }
        let sessions = try FlowColumns.list(found.sessions.sorted())
        for part in found.starts[tier, default: []].sorted().parts(of: rowsAtOnce) {
            let rows = try FlowRow.fetchAll(
                totals, ["starts": FlowColumns.list(Array(part)), "sessions": sessions]
            )
            for row in rows {
                try fold(tier, [row], of: row.value("actor"))
            }
        }
    }

    // MARK: - What there is

    private func look(at sessions: [FlowBrowserSessions.Session]) throws -> Found {
        var found = Found()
        // When each session is known to have connected or to have been there.
        var spans = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.firstSeen ... $0.firstSeen) })
        func widen(_ session: Int64, to first: Double, _ last: Double) {
            guard let span = spans[session] else { return }
            spans[session] = min(span.lowerBound, first) ... max(span.upperBound, last)
        }
        var places: [Int64: Earliest] = [:]
        let flows = try connection.cachedStatement(sql: StoreSQL.sessionFound)
        for part in sessions.map(\.id).parts(of: rowsAtOnce) {
            try FlowRow.forEach(flows, ["sessions": FlowColumns.list(Array(part))]) { row in
                let (session, firstSeen): (Int64, Double) = try (row.value("session"), row.value("first_seen"))
                found.connections += 1
                found.sessions.insert(session)
                widen(session, to: firstSeen, firstSeen)
                if try row.value("unrolled") {
                    found.unrolled.insert(firstSeen)
                }
                guard let destination: Int64 = try row.optional("destination") else { return }
                try found.pairs.insert(Pair(actor: row.value("actor"), destination: destination))
                let flow: Int64 = try row.value("id")
                if flow < places[destination]?.flow ?? .max {
                    let isNew: Bool? = try row.optional("new_for_mac")
                    places[destination] = Earliest(flow: flow, firstSeen: firstSeen, wasNotNew: isNew == false)
                }
            }
        }
        // All of them in one, since each goes through the whole table.
        let whose: FlowColumns = try ["sessions": FlowColumns.list(sessions.map(\.id))]
        try FlowRow.forEach(connection.cachedStatement(sql: StoreSQL.sessionMinutesFound), whose) { row in
            try found.meet(.minute, row.value("minute"), of: row.value("session"))
            if let destination: Int64 = try row.optional("destination") {
                found.minutePlaces.insert(destination)
            }
        }
        try FlowRow.forEach(connection.cachedStatement(sql: StoreSQL.sessionHoursFound), whose) { row in
            let (session, hour): (Int64, Int64) = try (row.value("session"), row.value("hour"))
            widen(session, to: Double(hour), Double(hour + RollUpTier.hour.seconds))
            if try row.value("says_where") {
                found.meet(.hour, hour, of: session)
            }
        }
        found.places = try othersBefore(at: places, reachedBy: Set(found.pairs.map(\.actor)))
        for session in sessions where found.sessions.contains(session.id) {
            found.spans[session.actor, default: []] += spans[session.id].map { [$0] } ?? []
        }
        found.spans = found.spans.mapValues(Self.joined)
        return found
    }

    /// Some spans in their order, those that meet as one.
    private static func joined(_ spans: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        spans.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { joined, span in
            guard let last = joined.last, span.lowerBound <= last.upperBound else {
                joined.append(span)
                return
            }
            joined[joined.count - 1] = last.lowerBound ... max(last.upperBound, span.upperBound)
        }
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a world compares: every read of the roll-ups with the plain reading of the same.
extension RollUpWorld {
    /// Holds what the store gives to the plain reading: over everything, and over a span cut anywhere. A world goes no
    /// further once they differ.
    mutating func compare(_ when: Comment) async throws {
        let bounds = [-7200, now + 7200].map { Int64($0) + Int64.random(in: -4000 ... 4000, using: &random) }
        for span in [Int64(-10_000_000) ..< 10_000_000, bounds[0] ..< bounds[1]] {
            let dates = Made.time(Double(span.lowerBound)) ..< Made.time(Double(span.upperBound))
            let isIn = { (start: Int64) in span.contains(start - Made.minute) }
            let minutes = try await read(fixture.store.minutes(in: dates))
            try #require(minutes == plain.current(60).filter { isIn($0.key) }, when)
            let hours = try await read(fixture.store.hours(in: dates))
            try #require(hours == plain.current(3600).filter { isIn($0.key) }, when)
            let everOpened = plain.everOpened.filter { isIn($0.key) }
            try #require(minutes.mapValues(PlainRollUps.count) == everOpened, "what is gone still counts")
            let missing = try await fixture.store.missingConnections(in: dates)
            if plain.changed.isEmpty {
                try #require(missing == plain.missing().filter { isIn($0.key) }, when)
            }
        }
    }

    private mutating func read(_ page: FlowRollUpPage<FlowMinute>) async throws -> [Int64: PlainRollUps.Rows] {
        var rows: [Int64: PlainRollUps.Rows] = [:]
        for entry in page.entries {
            let place: PlainRollUps.Place = switch entry.destination {
            case let .known(key): .known(key)
            case .notKnown: .notKnown
            }
            let key = try await key(entry.source, entry.actorID, entry.sessionID, place, in: page.actors)
            #expect(rows[entry.minute, default: [:]].updateValue(entry.tally, forKey: key) == nil)
        }
        #expect(page.unreadable == 0)
        #expect(page.entries.map(\.minute) == page.entries.map(\.minute).sorted())
        return rows
    }

    private mutating func read(_ page: FlowRollUpPage<FlowHour>) async throws -> [Int64: PlainRollUps.Rows] {
        var rows: [Int64: PlainRollUps.Rows] = [:]
        for entry in page.entries {
            let place = try #require(PlainRollUps.Place(entry.destinations))
            let key = try await key(entry.source, entry.actorID, entry.sessionID, place, in: page.actors)
            #expect(rows[entry.hour, default: [:]].updateValue(entry.tally, forKey: key) == nil)
            #expect(entry.serviceKey == nil)
        }
        #expect(page.unreadable == 0)
        return rows
    }

    private mutating func key(
        _ source: ConnectionProviderID,
        _ actorID: ActorID,
        _ sessionID: SessionID?,
        _ place: PlainRollUps.Place,
        in actors: [ActorID: FlowActor]
    ) async throws -> PlainRollUps.Key {
        if let sessionID, roots[sessionID] == nil {
            roots[sessionID] = try await fixture.store.session(sessionID)?.session.root
        }
        let actor = try #require(actors[actorID])
        return PlainRollUps.Key(
            source: source,
            actor: actor.key,
            session: sessionID.flatMap { roots[$0] },
            place: place
        )
    }

    // MARK: - What the retention leaves

    /// Holds the tables to what is left once a day's work is done: the connections the plain reading has, and beside
    /// them only what something still names.
    func compareWhatIsLeft() async throws {
        let connections = plain.connections.keys.sorted()
        let processes = try await fixture.rows("SELECT pid FROM process ORDER BY pid")
        try #require(processes == connections.map { ["\(5000 + Int($0))"] }, "each has a process of its own")
        let stored = try await fixture.number("SELECT count(*) FROM flow")
        try #require(stored == connections.count)
        let unnamed = try await fixture.number("""
        SELECT count(*) FROM destination WHERE id > 1 AND id NOT IN (SELECT destination FROM contact)
          AND id NOT IN (SELECT ifnull(destination, 0) FROM flow)
          AND id NOT IN (SELECT ifnull(destination, 0) FROM flow_minute)
        """)
        try #require(unnamed == 0)
        let pairs = "SELECT actor, destination FROM flow WHERE destination > 1"
        let lost = try await fixture.number(
            "SELECT count(*) FROM (\(pairs) EXCEPT SELECT actor, destination FROM contact)"
        )
        try #require(lost == 0, "a connection's contact stays")
        let old = try await fixture.number("""
        SELECT count(*) FROM contact WHERE (actor, destination) NOT IN (\(pairs))
          AND last_seen < (SELECT retention_reference - 2592000 FROM flow_progress)
        """)
        try #require(old == 0)
    }
}

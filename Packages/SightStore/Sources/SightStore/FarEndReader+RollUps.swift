// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// Reads the roll-ups, none of them stale: what changed since the job last ran is made again in the same snapshot.
///
/// What an actor did is counted though its row holds a code this version does not know. Where nothing then says who it
/// is, it may have been a browser, and where it connected is not told, as for one connection (`FlowRow.flowRecord()`).
extension FarEndReader {
    /// The minutes that begin in a span.
    func minutes(in span: Range<Date>, classifier: DestinationClassifier) throws -> FlowRollUpPage<FlowMinute> {
        try page(.minute, in: span, classifier: classifier) { start, key, counts, actor, names in
            guard case let .destination(id) = key.place else { throw FlowRowRefusal.malformed }
            let destination = try id.map { try FlowMinute.Destination.known(names.destination($0)) } ?? .notKnown
            return try FlowMinute(
                minute: start,
                source: ConnectionProviderID(code: key.source),
                actorID: actor.id,
                sessionID: key.session.map { try names.session($0) },
                destination: actor.isLost ? .known(.notKept) : destination,
                tally: FlowTally(counts)
            )
        }
    }

    /// The hours that begin in a span. A class this version does not have is read as not known, and its row is kept.
    func hours(in span: Range<Date>, classifier: DestinationClassifier) throws -> FlowRollUpPage<FlowHour> {
        try page(.hour, in: span, classifier: classifier) { start, key, counts, actor, names in
            guard case let .kind(code, service) = key.place else { throw FlowRowRefusal.malformed }
            let destinations = actor.isLost ? .notKept : try? DestinationClass(code: code)
            return try FlowHour(
                hour: start,
                source: ConnectionProviderID(code: key.source),
                actorID: actor.id,
                sessionID: key.session.map { try names.session($0) },
                destinations: destinations.map { .known($0) } ?? .unknown(.notReported),
                serviceKey: actor.isLost ? nil : service,
                tally: FlowTally(counts)
            )
        }
    }

    private func page<Entry>(
        _ tier: RollUpTier,
        in span: Range<Date>,
        classifier: DestinationClassifier,
        _ entry: (Int64, RollUpKey, RollUpCounts, RollUpNames.Actor, inout RollUpNames) throws -> Entry
    ) throws -> FlowRollUpPage<Entry> {
        var names = RollUpNames(connection)
        var rollUps = try FlowRollUps(connection, classifier: classifier)
        let rows = try rollUps.current(tier, in: tier.starts(in: span)).sorted { $0.key < $1.key }
            .flatMap { start, rows in rows.map { (start: start, key: $0.key, counts: $0.value) } }
        let read = try reader.safelyReadable(rows, "roll-ups") { row in
            let actor = try names.actor(row.key.actor)
            return try SafeReading(
                value: entry(row.start, row.key, row.counts, actor, &names), hasUnknownCode: actor.hasUnknownCode
            )
        }
        return FlowRollUpPage(entries: read.values, actors: names.actors, unreadable: read.unreadable)
    }
}

/// Who and where the ids of roll-up rows stand for, each read once.
private struct RollUpNames {
    /// An actor by the store's identifier for it.
    struct Actor {
        let id: ActorID
        /// Whether its row holds a code this version does not know.
        let hasUnknownCode: Bool
        /// Whether nothing says who it is, for that reason.
        let isLost: Bool
    }

    private let connection: Database
    private var known: [Int64: Actor] = [:]
    private var sessions: [Int64: SessionID] = [:]
    private var destinations: [Int64: DestinationKey] = [:]

    /// Every actor met so far.
    private(set) var actors: [ActorID: FlowActor] = [:]

    init(_ connection: Database) {
        self.connection = connection
    }

    mutating func actor(_ row: Int64) throws -> Actor {
        if let known = known[row] {
            return known
        }
        let found = try self.row(connection.cachedStatement(sql: StoreSQL.rollUpActor), row)
        var codes = UnknownCodes()
        let read = try found.flowActor(of: nil, &codes)
        let id = try ActorID(rawValue: found.value("actor_uuid"))
        let actor = Actor(id: id, hasUnknownCode: codes.wereMet, isLost: read == nil)
        actors[id] = read ?? FlowActor(of: .notKnown(.notReported), sessionKind: nil)
        known[row] = actor
        return actor
    }

    mutating func session(_ row: Int64) throws -> SessionID {
        if let known = sessions[row] {
            return known
        }
        let found = try self.row(connection.cachedStatement(sql: StoreSQL.rollUpSession), row)
        let id = try SessionID(rawValue: found.value("uuid"))
        sessions[row] = id
        return id
    }

    mutating func destination(_ row: Int64) throws -> DestinationKey {
        if let known = destinations[row] {
            return known
        }
        let bytes: Data = try self.row(connection.cachedStatement(sql: StoreSQL.destinationKey), row).value("key")
        let key = try DestinationKey(bytes: Array(bytes))
        destinations[row] = key
        return key
    }

    private func row(_ statement: Statement, _ id: Int64) throws -> FlowRow {
        guard let row = try FlowRow.fetchOne(statement, ["id": id]) else { throw FlowRowRefusal.missing }
        return row
    }
}

extension FlowTally {
    /// The tally of a roll-up row.
    init(_ counts: RollUpCounts) throws {
        connections = Int(counts.connections)
        exactStarts = Int(counts.exactStarts)
        ended = Int(counts.ended)
        bytesUnknown = Int(counts.bytesUnknown)
        if let sent = counts.bytesSent, let received = counts.bytesReceived {
            guard let sent = UInt64(exactly: sent), let received = UInt64(exactly: received) else {
                throw FlowRowRefusal.malformed
            }
            bytes = ByteCounts(sent: sent, received: received)
        } else {
            bytes = nil
        }
    }
}

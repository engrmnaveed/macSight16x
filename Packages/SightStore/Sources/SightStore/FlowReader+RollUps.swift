// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// Reads the roll-ups, none of them stale: what changed since the job last ran is made again in the same snapshot.
extension FlowReader {
    /// The minutes that begin in a span.
    func minutes(in span: Range<Date>, classifier: DestinationClassifier) throws -> FlowRollUpPage<FlowMinute> {
        var names = RollUpNames(connection)
        return try page(.minute, in: span, classifier: classifier, &names) { start, key, counts, names in
            guard case let .destination(id) = key.place else { throw FlowRowRefusal.malformed }
            return try FlowMinute(
                minute: start,
                source: ConnectionProviderID(code: key.source),
                actorID: names.actor(key.actor),
                sessionID: key.session.map { try names.session($0) },
                destination: id.map { try .known(names.destination($0)) } ?? .notKnown,
                tally: FlowTally(counts)
            )
        }
    }

    /// The hours that begin in a span. A class this version does not have is read as not known, and its row is kept.
    func hours(in span: Range<Date>, classifier: DestinationClassifier) throws -> FlowRollUpPage<FlowHour> {
        var names = RollUpNames(connection)
        return try page(.hour, in: span, classifier: classifier, &names) { start, key, counts, names in
            guard case let .kind(code, service) = key.place else { throw FlowRowRefusal.malformed }
            let destinations = try? DestinationClass(code: code)
            return try FlowHour(
                hour: start,
                source: ConnectionProviderID(code: key.source),
                actorID: names.actor(key.actor),
                sessionID: key.session.map { try names.session($0) },
                destinations: destinations.map { .known($0) } ?? .unknown(.notReported),
                serviceKey: service,
                tally: FlowTally(counts)
            )
        }
    }

    private func page<Entry>(
        _ tier: RollUpTier,
        in span: Range<Date>,
        classifier: DestinationClassifier,
        _ names: inout RollUpNames,
        _ entry: (Int64, RollUpKey, RollUpCounts, inout RollUpNames) throws -> Entry
    ) throws -> FlowRollUpPage<Entry> {
        var rollUps = try FlowRollUps(connection, classifier: classifier)
        var entries: [Entry] = []
        var unreadable = 0
        for (start, rows) in try rollUps.current(tier, in: tier.starts(in: span)).sorted(by: { $0.key < $1.key }) {
            let read = try readable(rows) { try entry(start, $0.key, $0.value, &names) }
            entries += read.values
            unreadable += read.unreadable
        }
        return FlowRollUpPage(entries: entries, actors: names.actors, unreadable: unreadable)
    }

    /// The hours of a span that counted more connections than are still stored, each with how many are missing.
    func missingConnections(in span: Range<Date>) throws -> [Int64: Int] {
        let starts = RollUpTier.hour.starts(in: span)
        let statement = try connection.cachedStatement(sql: StoreSQL.hoursShort)
        let rows = try FlowRow.fetchAll(statement, ["from": starts.lowerBound, "to": starts.upperBound])
        return try Dictionary(uniqueKeysWithValues: rows.map { try ($0.value("hour"), $0.value("missing")) })
    }
}

/// Who and where the ids of roll-up rows stand for, each read once.
private struct RollUpNames {
    private let connection: Database
    private var actorIDs: [Int64: ActorID] = [:]
    private var sessions: [Int64: SessionID] = [:]
    private var destinations: [Int64: DestinationKey] = [:]

    /// Every actor met so far.
    private(set) var actors: [ActorID: FlowActor] = [:]

    init(_ connection: Database) {
        self.connection = connection
    }

    mutating func actor(_ row: Int64) throws -> ActorID {
        if let known = actorIDs[row] {
            return known
        }
        let found = try self.row(connection.cachedStatement(sql: StoreSQL.rollUpActor), row)
        let id = try ActorID(rawValue: found.value("actor_uuid"))
        actors[id] = try found.flowActor()
        actorIDs[row] = id
        return id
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

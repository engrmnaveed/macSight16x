// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// The rows of connections, their destinations and their contacts.
extension FlowWriter {
    /// The one destination that stands for a far end not kept, made by the migration.
    static let notKeptDestination: Int64 = 1

    /// A destination's row, and whether this connection made it.
    private struct Destination {
        let id: Int64
        let isNew: Bool
    }

    /// What a later change needs to know of the open row it changes.
    private struct OpenRow {
        let id: Int64
        let run: FlowRunID
        let actor: Int64
        let process: Int64?
        let destination: Int64?
        let firstSeen: Date
        let lastSeen: Date
        let joinFlags: JoinFlags

        /// The destination, when it is one that has contacts.
        var keptDestination: Int64? {
            destination == notKeptDestination ? nil : destination
        }
    }

    // MARK: - The first record

    /// Writes a connection's row. Whether it is a first contact is worked out here, before the row's own destination
    /// and contact are written, and never again.
    mutating func open(_ opening: FlowOpening) throws {
        let facts = opening.facts
        let attribution = opening.attribution
        try check(facts, run: opening.run)
        let actor = try actorRow(attribution.actor, firstSeen: facts.firstSeen, lastSeen: facts.lastSeen)
        let session = try sessionRow(of: attribution, firstSeen: facts.firstSeen)
        let process = try attribution.process.map {
            try processRow($0, actor: actor, session: session, firstSeen: facts.firstSeen)
        }
        let destination = try destination(of: opening)
        let contact = try firstContact(of: opening, actor: actor, destination: destination)
        let links: FlowColumns = [
            "run": opening.run.rawValue, "actor": actor, "session": session, "process": process,
            "destination": destination?.id, "destination_unknown": opening.destination.unknownCode?.code,
            "rev": takeRevision(),
        ]
        let columns = facts.firstColumns + facts.endColumns + facts.latestColumns + attribution.columns
            + contact.columns + links
        try connection.cachedStatement(sql: StoreSQL.flowInsert).execute(arguments: columns.arguments)
        if let destination, destination.id != Self.notKeptDestination {
            try storeContact(actor, destination.id, firstSeen: facts.firstSeen, lastSeen: facts.lastSeen)
        }
    }

    /// Refuses a record outside its run's coverage, or one that places its own end inside a gap.
    private mutating func check(_ facts: FlowFacts, run: FlowRunID) throws {
        guard try self.run(run).allows(facts) else { throw FlowRefusal.outsideCoverage }
        guard facts.end?.isInsideGap != true else { throw FlowRefusal.endInsideGapWithoutGap }
    }

    /// The row of a connection's destination, made or seen again, or `nil` when the far end is not known.
    private func destination(of opening: FlowOpening) throws -> Destination? {
        guard let key = opening.destination.value else { return nil }
        guard key != .notKept else { return Destination(id: Self.notKeptDestination, isNew: false) }
        let bytes = Data(key.bytes)
        let seen: FlowColumns = [
            "first_seen": opening.facts.firstSeen.stored, "last_seen": opening.facts.lastSeen.stored,
        ]
        if let id = try row(connection.cachedStatement(sql: StoreSQL.destinationFind), ["key": bytes]) {
            try connection.cachedStatement(sql: StoreSQL.destinationSeen)
                .execute(arguments: (seen + ["id": id]).arguments)
            return Destination(id: id, isNew: false)
        }
        try connection.cachedStatement(sql: StoreSQL.destinationInsert)
            .execute(arguments: (seen + ["key": bytes]).arguments)
        return Destination(id: connection.lastInsertedRowID, isNew: true)
    }

    /// Whether a connection is the first Sight saw to its destination, by its actor and by anything on this Mac. Not
    /// kept for a far end not kept; not known, for the far end's own reason, when that is not known; and not reported
    /// while the contact history is too young to say.
    private mutating func firstContact(
        of opening: FlowOpening,
        actor: Int64,
        destination: Destination?
    ) throws -> FlowFirstContact {
        guard let destination else {
            let reason = opening.destination.unknownCode ?? .notReported
            return try FlowFirstContact(forActor: .unknown(reason), forMac: .unknown(reason))
        }
        guard destination.id != Self.notKeptDestination else {
            return try FlowFirstContact(forActor: .unknown(.notKept), forMac: .unknown(.notKept))
        }
        guard try contactHistoryIsOldEnough() else {
            return try FlowFirstContact(forActor: .unknown(.notReported), forMac: .unknown(.notReported))
        }
        let pair: FlowColumns = ["actor": actor, "destination": destination.id]
        let known = try row(connection.cachedStatement(sql: StoreSQL.contactExists), pair) != nil
        return try FlowFirstContact(forActor: .known(!known), forMac: .known(destination.isNew))
    }

    // MARK: - Later records

    /// Writes a later record of an open connection: its counts, its last sighting, whether it is still sighted and its
    /// end. What its first record fixed stays, and a record that would change either end or the host is refused.
    mutating func update(_ facts: FlowFacts) throws {
        let row = try openRow(of: facts.connection)
        try check(facts, run: row.run)
        let columns = facts.endColumns + facts.latestColumns + ["id": row.id, "rev": takeRevision()]
        try connection.cachedStatement(sql: StoreSQL.flowUpdate).execute(arguments: columns.arguments)
        guard connection.changesCount == 1 else { throw FlowRefusal.farEndWouldChange }
        try seen(row, until: facts.lastSeen)
    }

    /// Ends an open connection inside a gap.
    mutating func endInsideGap(_ end: FlowEndInsideGap) throws {
        let row = try openRow(of: end.connection)
        guard try run(row.run).bytesReasonInsideGap == end.bytes else {
            throw FlowRefusal.bytesReasonOutsideCoverage
        }
        try connection.cachedStatement(sql: StoreSQL.flowEndInsideGap).execute(arguments: [
            "id": row.id, "end_time": end.end.time.stored, "last_seen": end.lastSeen?.stored,
            "bytes_unknown": end.bytes.code, "rev": takeRevision(),
        ])
        let statement = try connection.cachedStatement(sql: StoreSQL.flowLastSeen)
        if let stored = try Double.fetchOne(statement, arguments: ["id": row.id]) {
            try seen(row, until: Date(timeIntervalSince1970: stored))
        }
    }

    /// Writes the one revision of a provisional answer. The first contact stays as first worked out. The contact goes
    /// to the actor the revision names, and the actor first named keeps only the contacts its own rows show.
    mutating func revise(_ revision: FlowRevision) throws {
        let row = try openRow(of: revision.connection)
        guard row.joinFlags.contains(.provisional) else { throw FlowRefusal.notProvisional }
        let attribution = revision.attribution
        let stored = try attribution.process.flatMap {
            try self.row(connection.cachedStatement(sql: StoreSQL.processFind), $0.key.columns)
        }
        guard (attribution.process == nil) == (row.process == nil), stored == row.process else {
            throw FlowRefusal.otherProcess
        }
        let actor = try actorRow(attribution.actor, firstSeen: row.firstSeen, lastSeen: row.lastSeen)
        let session = try sessionRow(of: attribution, firstSeen: row.firstSeen)
        let links: FlowColumns = ["id": row.id, "actor": actor, "session": session, "rev": takeRevision()]
        try connection.cachedStatement(sql: StoreSQL.flowRevise)
            .execute(arguments: (attribution.columns + links).arguments)
        if let process = attribution.process, let id = stored {
            try learn(process, id: id)
            try connection.cachedStatement(sql: StoreSQL.processReattribute)
                .execute(arguments: ["id": id, "actor": actor, "session": session])
        }
        if let destination = row.keptDestination, actor != row.actor {
            try storeContact(actor, destination, firstSeen: row.firstSeen, lastSeen: row.lastSeen)
            try recountContact(row.actor, destination, since: row.firstSeen)
        }
    }

    private func openRow(of connection: ConnectionID) throws -> OpenRow {
        let statement = try self.connection.cachedStatement(sql: StoreSQL.flowOpenRow)
        guard let row = try FlowRow.fetchOne(statement, ["connection": connection.rawValue]) else {
            throw FlowRefusal.noOpenRow
        }
        return try OpenRow(
            id: row.value("id"),
            run: FlowRunID(rawValue: row.value("run")),
            actor: row.value("actor"),
            process: row.optional("process"),
            destination: row.optional("destination"),
            firstSeen: row.time("first_seen"),
            lastSeen: row.time("last_seen"),
            joinFlags: JoinFlags(code: row.value("join_flags"))
        )
    }

    // MARK: - Contacts

    /// Moves the last sighting of a connection's actor, destination and contact on with the connection's.
    private func seen(_ row: OpenRow, until time: Date) throws {
        guard time > row.lastSeen else { return }
        let seen: FlowColumns = ["first_seen": row.firstSeen.stored, "last_seen": time.stored]
        try connection.cachedStatement(sql: StoreSQL.actorSeen).execute(arguments: (seen + ["id": row.actor]).arguments)
        if let destination = row.keptDestination {
            try connection.cachedStatement(sql: StoreSQL.destinationSeen)
                .execute(arguments: (seen + ["id": destination]).arguments)
            try storeContact(row.actor, destination, firstSeen: row.firstSeen, lastSeen: time)
        }
    }

    private func storeContact(_ actor: Int64, _ destination: Int64, firstSeen: Date, lastSeen: Date) throws {
        try connection.cachedStatement(sql: StoreSQL.contactSeen).execute(arguments: [
            "actor": actor, "destination": destination, "first_seen": firstSeen.stored, "last_seen": lastSeen.stored,
        ])
    }

    /// Works out an actor's contact again after a connection it was first given turned out to be another's, unless the
    /// contact was older than that connection.
    private func recountContact(_ actor: Int64, _ destination: Int64, since time: Date) throws {
        let columns: FlowColumns = ["actor": actor, "destination": destination, "first_seen": time.stored]
        try connection.cachedStatement(sql: StoreSQL.contactDeleteUnbacked).execute(arguments: columns.arguments)
        try connection.cachedStatement(sql: StoreSQL.contactRecount).execute(arguments: columns.arguments)
    }
}

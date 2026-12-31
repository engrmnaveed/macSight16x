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

    /// What a later change needs to know of the row it changes.
    private struct StoredRow {
        let id: Int64
        let run: FlowRunID
        let actor: Int64
        let session: Int64?
        let process: Int64?
        let destination: Int64?
        let firstSeen: Date
        let lastSeen: Date
        let joinFlags: JoinFlags
        let isFirstForActor: Bool?
        let isFirstForMac: Bool?

        /// The destination, when it is one that has contacts.
        var keptDestination: Int64? {
            destination == notKeptDestination ? nil : destination
        }
    }

    // MARK: - The first record

    /// Writes a connection's row. Whether it is a first contact is worked out here, before the row's own destination
    /// and contact are written. The rows of its session and its process are written and taught before one of them is
    /// asked whether where the connection goes may be kept.
    mutating func open(_ given: FlowOpening) throws {
        let attribution = given.attribution
        try check(given.facts, run: given.run)
        try refuseFarEnd(of: attribution, isKept: !given.facts.isFarEndNotKept)
        let actor = try actorRow(
            attribution.actor, firstSeen: given.facts.firstSeen, lastSeen: given.facts.lastSeen
        )
        let session = try sessionRow(of: attribution, firstSeen: given.facts.firstSeen)
        let process = try attribution.process.map {
            try processRow($0, actor: actor, session: session, firstSeen: given.facts.firstSeen)
        }
        let opening = try allowed(given, session: session, process: process)
        let facts = opening.facts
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
            try place(destination.id).contacted(by: actor, firstSeen: facts.firstSeen, lastSeen: facts.lastSeen)
        }
    }

    /// Refuses to keep a far end that is a browser's, or may be one's, by a place on the list the store was told, or
    /// one whose answer names no session and may have lost one. An agent never is a browser by its key, which is the
    /// agent's. Its session's row is asked in `rowLetsKeepFarEnd(of:session:process:)`.
    private func refuseFarEnd(of attribution: FlowAttribution, isKept: Bool) throws {
        try memory.checkBrowsersNamed()
        guard isKept else { return }
        guard memory.browsers?.refusesFarEnd(of: attribution) != true else { throw FlowRefusal.browserFarEnd }
        guard !attribution.joinFlags.contains(.mayHaveLostSession) else { throw FlowRefusal.lostSessionFarEnd }
    }

    /// Refuses a record outside its run's coverage, or one that places its own end inside a gap.
    private mutating func check(_ facts: FlowFacts, run: FlowRunID) throws {
        guard try self.run(run).allows(facts) else { throw FlowRefusal.outsideCoverage }
        guard facts.end?.isInsideGap != true else { throw FlowRefusal.endInsideGapWithoutGap }
    }

    /// The row of a connection's destination, made or seen again, or `nil` when the far end is not known.
    private mutating func destination(of opening: FlowOpening) throws -> Destination? {
        guard let key = opening.destination.value else { return nil }
        guard key != .notKept else { return Destination(id: Self.notKeptDestination, isNew: false) }
        let bytes = Data(key.bytes)
        let seen: FlowColumns = [
            "first_seen": opening.facts.firstSeen.stored, "last_seen": opening.facts.lastSeen.stored,
        ]
        let find = try connection.cachedStatement(sql: StoreSQL.destinationFind)
        var known = try row(find, ["key": bytes])
        if let id = known, forgotten.places.contains(id) {
            // This connection is the first there if nothing but the cleared ones names the place.
            try settleForgotten()
            known = try row(find, ["key": bytes])
        }
        if let id = known {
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
    /// end. What its first record fixed stays, and a record that would change either end or the host is refused. Of one
    /// whose far end is not kept, whatever the record says of either end or the host is left out.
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
        guard try runToEnd(row.run).bytesReasonInsideGap == end.bytes else {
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

    /// Writes the one revision of a provisional answer. What its place says is then what it would have said had the
    /// connection been written with the final answer: its contact and its first contact are those of the actor the
    /// revision names, and the actor first named keeps only what its own connections show. A revision that does not
    /// keep the far end, or names a session or a program whose row does not let it be kept, clears it here, in the same
    /// transaction.
    mutating func revise(_ revision: FlowRevision) throws {
        let attribution = revision.attribution
        let stored = try attribution.process.flatMap {
            try self.row(connection.cachedStatement(sql: StoreSQL.processFind), $0.key.columns)
        }
        let row = try row(revisedBy: revision, process: stored)
        guard row.joinFlags.contains(.provisional) else { throw FlowRefusal.notProvisional }
        try refuseFarEnd(of: attribution, isKept: revision.keepsFarEnd)
        guard (attribution.process == nil) == (row.process == nil), stored == row.process else {
            throw FlowRefusal.otherProcess
        }
        let actor = try actorRow(attribution.actor, firstSeen: row.firstSeen, lastSeen: row.lastSeen)
        let session = try sessionRow(of: attribution, firstSeen: row.firstSeen)
        if let process = attribution.process, let id = stored {
            try learn(process, id: id)
        }
        let keepsFarEnd = try revision.keepsFarEnd
            && rowLetsKeepFarEnd(of: attribution, session: session, process: stored)
        if revision.keepsFarEnd, !keepsFarEnd, row.destination != Self.notKeptDestination {
            memory.farEndsLeftOut += 1
        }
        let links: FlowColumns = ["id": row.id, "actor": actor, "session": session, "rev": takeRevision()]
        try connection.cachedStatement(sql: StoreSQL.flowRevise)
            .execute(arguments: (attribution.columns + links).arguments)
        if let stored {
            try connection.cachedStatement(sql: StoreSQL.processReattribute)
                .execute(arguments: ["id": stored, "actor": actor, "session": session])
        }
        if !keepsFarEnd {
            try forgetFarEnd(of: row)
        } else if let destination = row.keptDestination, actor != row.actor || session != row.session {
            if actor != row.actor {
                try move(row, to: actor, at: place(destination))
            }
            moved.insert(row.firstSeen.stored)
        }
    }

    /// A signature by itself changes no attribution. If the process has run another program, the first program
    /// stands and cannot vouch for this connection. Otherwise a list that overtook the signature may now find it.
    mutating func learn(_ signature: FlowSignature) throws -> Int64? {
        let process = signature.process
        guard process.signing.isKnown,
              let id = try row(connection.cachedStatement(sql: StoreSQL.processFind), process.key.columns)
        else { return nil }
        try teachProgram(of: process, id: id)
        if rowHasProgram(of: process, id: id), let stored = programs[id] {
            return memory.browsers?.keepsFarEnds(ofProgramAt: stored.path, signing: stored.signing) == false ? id : nil
        }
        let key = signature.connection.rawValue
        let open = try storedRow(connection.cachedStatement(sql: StoreSQL.flowOpenRow), ["connection": key])
        guard let stored = try open ?? storedRow(
                  connection.cachedStatement(sql: StoreSQL.flowEndedRow), ["connection": key, "process": id]
              ), stored.process == id, stored.session == nil, stored.joinFlags.contains(.provisional),
              stored.destination != Self.notKeptDestination else { return nil }
        memory.farEndsLeftOut += 1
        try forgetFarEnd(of: stored, revision: takeRevision())
        return nil
    }

    /// Gives a connection's contact and first contact to the actor a revision named.
    private mutating func move(_ row: StoredRow, to actor: Int64, at place: FlowPlace) throws {
        // New for this Mac is new for whoever it was.
        let isFirst = try row.isFirstForMac == true
            || !place.wasReached(by: actor, before: row.id, firstSeen: row.firstSeen)
        try connection.cachedStatement(sql: StoreSQL.flowFirstForActor)
            .execute(arguments: ["id": row.id, "new_for_actor": isFirst])
        if isFirst {
            // Nothing was written here before this Mac's first, so the actor's others come after it whenever they were
            // first seen.
            let since = row.isFirstForMac == true ? .distantPast : row.firstSeen
            try takeRevision { try place.endFirst(of: actor, after: row.id, firstSeen: since, revision: $0) }
        }
        try place.contacted(by: actor, firstSeen: row.firstSeen, lastSeen: row.lastSeen)
        try leave(row, place)
    }

    /// Clears where a connection goes, and all it left at that place, so that nothing stored for anyone else tells of
    /// it. A far end that was not known leaves nothing at a place, though its host and its local end may be known.
    private mutating func forgetFarEnd(of row: StoredRow, revision: Int64? = nil) throws {
        guard row.destination != Self.notKeptDestination else { return }
        try connection.cachedStatement(sql: StoreSQL.flowForgetFarEnd)
            .execute(arguments: ["id": row.id, "rev": revision])
        hasCleared = true
        guard let destination = row.keptDestination else { return }
        let place = place(destination)
        try leave(row, place)
        // Where the connection was not new for this Mac, others' answers never rested on it.
        if row.isFirstForMac != false {
            try takeRevision { try place.renewFirstOfMac(revision: $0) }
            try takeRevision { try place.endOtherFirst(revision: $0) }
        }
        forgotten.places.insert(destination)
        forgotten.firstSeen.insert(row.firstSeen.stored)
    }

    /// Takes the connections this batch cleared out of the roll-ups, where the job may have counted them at their
    /// places while they were provisional, and lets go of each place nothing names any more. It is left to the end of
    /// the batch where it can be: many of them may be of one minute, which is then made again once. Where a minute
    /// cannot be, those this batch gave to another actor or session are taken out of it too.
    mutating func settleForgotten() throws {
        guard !forgotten.places.isEmpty || !moved.isEmpty else { return }
        var rollUps = try FlowRollUps(connection, classifier: classifier)
        try rollUps.forgetFarEnds(firstSeen: forgotten.firstSeen)
        try rollUps.forgetPlacesWhereShort(firstSeen: moved)
        // In order, so that the same batches always leave the same pages.
        for destination in forgotten.places.sorted() {
            try place(destination).release()
        }
        forgotten = ([], [])
        moved = []
    }

    /// Takes a connection away from the actor it was first given to.
    private mutating func leave(_ row: StoredRow, _ place: FlowPlace) throws {
        try place.lost(by: row.actor, firstSeen: row.firstSeen, lastSeen: row.lastSeen)
        // Where the connection was not new for the actor, the actor's other answers never rested on it.
        if row.isFirstForActor != false {
            try takeRevision { try place.renewFirst(of: row.actor, revision: $0) }
        }
    }

    private func place(_ destination: Int64) -> FlowPlace {
        FlowPlace(id: destination, connection: connection)
    }

    /// The row a revision changes: the open one, or, where it does not keep the far end, one that has ended and still
    /// has its provisional answer. An ended one is found among its process's, since only open ones are indexed by
    /// connection.
    private func row(revisedBy revision: FlowRevision, process: Int64?) throws -> StoredRow {
        let identifier = revision.connection.rawValue
        let open = try storedRow(connection.cachedStatement(sql: StoreSQL.flowOpenRow), ["connection": identifier])
        if !revision.keepsFarEnd, let process, open?.joinFlags.contains(.provisional) != true {
            let statement = try connection.cachedStatement(sql: StoreSQL.flowEndedRow)
            if let ended = try storedRow(statement, ["connection": identifier, "process": process]) {
                return ended
            }
        }
        guard let open else { throw FlowRefusal.noOpenRow }
        return open
    }

    private func openRow(of connection: ConnectionID) throws -> StoredRow {
        let statement = try self.connection.cachedStatement(sql: StoreSQL.flowOpenRow)
        guard let row = try storedRow(statement, ["connection": connection.rawValue]) else {
            throw FlowRefusal.noOpenRow
        }
        return row
    }

    private func storedRow(_ statement: Statement, _ arguments: FlowColumns) throws -> StoredRow? {
        guard let row = try FlowRow.fetchOne(statement, arguments) else { return nil }
        return try StoredRow(
            id: row.value("id"),
            run: FlowRunID(rawValue: row.value("run")),
            actor: row.value("actor"),
            session: row.optional("session"),
            process: row.optional("process"),
            destination: row.optional("destination"),
            firstSeen: row.time("first_seen"),
            lastSeen: row.time("last_seen"),
            joinFlags: JoinFlags(code: row.value("join_flags")),
            isFirstForActor: row.optional("new_for_actor"),
            isFirstForMac: row.optional("new_for_mac")
        )
    }

    /// Moves the last sighting of a connection's actor, destination and contact on with the connection's.
    private func seen(_ row: StoredRow, until time: Date) throws {
        guard time > row.lastSeen else { return }
        let seen: FlowColumns = ["first_seen": row.firstSeen.stored, "last_seen": time.stored]
        try connection.cachedStatement(sql: StoreSQL.actorSeen).execute(arguments: (seen + ["id": row.actor]).arguments)
        if let destination = row.keptDestination {
            try connection.cachedStatement(sql: StoreSQL.destinationSeen)
                .execute(arguments: (seen + ["id": destination]).arguments)
            try place(destination).contacted(by: row.actor, firstSeen: row.firstSeen, lastSeen: time)
        }
    }
}

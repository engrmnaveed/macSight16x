// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB

/// A place: the row of a destination that has contacts, and what is worked out again there when a connection turns out
/// to be another actor's, or its far end is cleared (store.md §15.7 and §15.8).
///
/// Connections count in the order they were written, which their row ids keep. Retention keeps a contact longer than
/// the connections it was made from, so a contact that began with none of the connections still stored began before
/// them all.
struct FlowPlace {
    let id: Int64
    let connection: Database

    // MARK: - Contacts

    /// Keeps a contact of an actor, widened to two sightings.
    func contacted(by actor: Int64, firstSeen: Date, lastSeen: Date) throws {
        try connection.cachedStatement(sql: StoreSQL.contactSeen)
            .execute(arguments: here(["actor": actor, "first_seen": firstSeen.stored, "last_seen": lastSeen.stored]))
    }

    /// Works out an actor's contact again after a connection seen between two times is no longer the actor's, or no
    /// longer here: from the connections the actor still has here, and it goes when there are none. A contact older
    /// than the connection stays, without the connection's last sighting.
    func lost(by actor: Int64, firstSeen: Date, lastSeen: Date) throws {
        let since = here(["actor": actor, "first_seen": firstSeen.stored])
        try connection.cachedStatement(sql: StoreSQL.contactDeleteUnbacked).execute(arguments: since)
        try connection.cachedStatement(sql: StoreSQL.contactRecount).execute(arguments: since)
        try connection.cachedStatement(sql: StoreSQL.contactForgetLast)
            .execute(arguments: here(["actor": actor, "first_seen": firstSeen.stored, "last_seen": lastSeen.stored]))
    }

    // MARK: - First contact

    /// Whether an actor reached the place before a connection that was first seen at a time.
    func wasReached(by actor: Int64, before flow: Int64, firstSeen: Date) throws -> Bool {
        let statement = try connection.cachedStatement(sql: StoreSQL.placeReachedBefore)
        let arguments = here(["actor": actor, "id": flow, "first_seen": firstSeen.stored])
        return try Bool.fetchOne(statement, arguments: arguments) ?? false
    }

    /// Says of the actor's next connection here that it is no first contact, now that an earlier one is. Returns
    /// whether a connection took the revision.
    func endFirst(of actor: Int64, after flow: Int64, firstSeen: Date, revision: Int64) throws -> Bool {
        try connection.cachedStatement(sql: StoreSQL.placeNoLongerFirst)
            .execute(arguments: here(["actor": actor, "id": flow, "first_seen": firstSeen.stored, "rev": revision]))
        return connection.changesCount > 0
    }

    /// Says of the first connection the actor still has here that it is the actor's first contact, unless the actor's
    /// contact is older than what is stored. Returns whether a connection took the revision.
    func renewFirst(of actor: Int64, revision: Int64) throws -> Bool {
        try connection.cachedStatement(sql: StoreSQL.placeFirstForActor)
            .execute(arguments: here(["actor": actor, "rev": revision]))
        return connection.changesCount > 0
    }

    /// Says of the first connection anything still has here that it is this Mac's first contact, unless a contact left
    /// here is older. An answer that is not known stays so. Returns whether a connection took the revision.
    func renewFirstOfMac(revision: Int64) throws -> Bool {
        try connection.cachedStatement(sql: StoreSQL.placeFirstForMac).execute(arguments: here(["rev": revision]))
        return connection.changesCount > 0
    }

    /// Says of the other connection that was its actor's first here that it is none, now that an earlier one of the
    /// actor's is this Mac's first. It is the one seen earlier but written later. Returns whether a connection took the
    /// revision.
    func endOtherFirst(revision: Int64) throws -> Bool {
        try connection.cachedStatement(sql: StoreSQL.placeOtherFirst).execute(arguments: here(["rev": revision]))
        return connection.changesCount > 0
    }

    // MARK: - The place itself

    /// Deletes the place when nothing names it any more, or else takes its times from what still does.
    func release() throws {
        try connection.cachedStatement(sql: StoreSQL.destinationDeleteUnnamed).execute(arguments: here([:]))
        guard connection.changesCount == 0 else { return }
        try connection.cachedStatement(sql: StoreSQL.destinationRecount).execute(arguments: here([:]))
    }

    /// A statement's arguments, this place among them.
    private func here(_ columns: FlowColumns) -> StatementArguments {
        (columns + ["destination": id]).arguments
    }
}

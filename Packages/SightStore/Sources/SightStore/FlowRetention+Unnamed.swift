// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore

/// Deletes the rows that nothing names any more.
///
/// Looking for them walks a table, so it is done in a snapshot, while the writer is free. What is found is deleted
/// after that by its key, by a statement that asks again whether anything names it.
extension FlowRetention {
    /// What goes once nothing names it, every day.
    enum Unnamed: CaseIterable {
        /// A contact names a pair. It goes 30 days after its last sighting, when no stored connection backs it.
        case contacts
        case processes, destinations
    }

    /// The key of a row found: its id, or a contact's actor and destination.
    struct Key: Equatable {
        var id: Int64 = 0
        var destination: Int64 = 0
    }

    /// The most rows one search gives and one transaction deletes.
    static let unnamedAtOnce = 2000

    /// What a contact is, as the one list of times has it, and how long it is kept after its last sighting, in seconds.
    static let contactRecord = KeptRecord.contacts
    static let contactsKept = Double(contactRecord.time.components.seconds)

    /// What a session is, as the one list of times has it, and how long it is kept after its end, in seconds. A run is
    /// kept as long.
    static let sessionRecord = KeptRecord.sessions
    static let sessionsKept = Double(sessionRecord.time.components.seconds)

    /// The next rows of a kind that nothing names, in the order of their keys, after one of them.
    func find(_ kind: Unnamed, after key: Key) throws -> [Key] {
        switch kind {
        case .contacts:
            guard let reference else { return [] }
            let statement = try connection.cachedStatement(sql: StoreSQL.expiredContactsFind)
            return try FlowRow.fetchAll(statement, [
                "actor": key.id, "destination": key.destination, "cut": reference - Self.contactsKept,
                "limit": Self.unnamedAtOnce,
            ]).map { try Key(id: $0.value("actor"), destination: $0.value("destination")) }
        case .processes:
            let statement = try connection.cachedStatement(sql: StoreSQL.unnamedProcessesFind)
            return try Int64.fetchAll(statement, arguments: ["after": key.id, "limit": Self.unnamedAtOnce])
                .map { Key(id: $0) }
        case .destinations:
            let statement = try connection.cachedStatement(sql: StoreSQL.unnamedDestinationsFind)
            return try Int64.fetchAll(statement, arguments: ["after": key.id, "limit": Self.unnamedAtOnce])
                .map { Key(id: $0) }
        }
    }

    /// Deletes those of the rows found that still nothing names.
    func delete(_ kind: Unnamed, _ keys: [Key]) throws {
        switch kind {
        case .contacts:
            guard let reference else { return }
            let statement = try connection.cachedStatement(sql: StoreSQL.expiredContactDelete)
            for key in keys {
                try statement.execute(arguments: [
                    "actor": key.id, "destination": key.destination, "cut": reference - Self.contactsKept,
                ])
            }
        case .processes:
            let statement = try connection.cachedStatement(sql: StoreSQL.unnamedProcessDelete)
            for key in keys {
                try statement.execute(arguments: ["id": key.id])
            }
        case .destinations:
            let statement = try connection.cachedStatement(sql: StoreSQL.destinationDeleteUnnamed)
            for key in keys {
                try statement.execute(arguments: ["destination": key.id])
            }
        }
    }

    // MARK: - Once a week

    /// Whether anything is so old that sessions, actors and runs are worth looking through.
    func isAnythingAYearOld() throws -> Bool {
        guard let reference else { return false }
        let statement = try connection.cachedStatement(sql: StoreSQL.unnamedAnyOld)
        return try Bool.fetchOne(statement, arguments: ["cut": reference - Self.sessionsKept]) ?? false
    }

    /// Deletes the sessions and runs that ended over a year ago, and the actors, that nothing names. Four of the
    /// tables that name them have no index for it, so SQLite would search those for each row. The caller has turned
    /// that off (`SightDatabase.writeUnchecked(_:)`): each statement looks through them once and for all its rows, and
    /// at the end SQLite checks every reference to these three. Throws `FlowDanglingReferences` when one names nothing.
    func deleteUnnamedWeekly() throws {
        guard let reference else { return }
        let cut = reference - Self.sessionsKept
        try connection.cachedStatement(sql: StoreSQL.unnamedSessions).execute(arguments: ["cut": cut])
        try connection.cachedStatement(sql: StoreSQL.unnamedActors).execute()
        try connection.cachedStatement(sql: StoreSQL.unnamedRuns).execute(arguments: ["cut": cut])
        let dangling = try Int.fetchOne(connection.cachedStatement(sql: StoreSQL.danglingReferences)) ?? 0
        guard dangling == 0 else { throw FlowDanglingReferences(count: dangling) }
    }
}

/// Rows that would have named a session, an actor or a run that is no longer there, had the deletion been kept.
struct FlowDanglingReferences: Error, Equatable {
    let count: Int
}

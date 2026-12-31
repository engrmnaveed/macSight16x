// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// Reads what can say where something connected: the connections, and what was counted by destination.
///
/// Only `FlowStore.readFarEnds` makes one, and only while the gate is open (`FarEndGate`). So a read added here later
/// refuses with the others while where a browser connected is still to be cleared.
struct FarEndReader {
    /// Reads what tells of no far end, in the same snapshot.
    let reader: FlowReader

    var connection: Database {
        reader.connection
    }

    fileprivate init(_ connection: Database) {
        reader = FlowReader(connection)
    }

    // MARK: - Connections

    /// The connections changed after a revision, in the order they changed.
    func changes(after revision: Int64, limit: Int) throws -> FlowPage {
        let statement = try connection.cachedStatement(sql: StoreSQL.flowsChanged)
        let limit = max(limit, 1)
        let rows = try FlowRow.fetchAll(statement, ["after": revision, "limit": FlowReader.oneMore(than: limit)])
        let kept = rows.prefix(limit)
        let through: Int64? = try rows.count > limit ? kept.last?.value("rev") : nil
        return try page(kept, isCut: rows.count > limit, revision: through)
    }

    /// The connections a selection names that were first seen in a span, the latest first.
    func connections(_ selection: FlowSelection, firstSeenIn span: Range<Date>, limit: Int) throws -> FlowPage {
        let limit = max(limit, 1)
        let range: FlowColumns = [
            "from": span.lowerBound.stored, "to": span.upperBound.stored, "limit": FlowReader.oneMore(than: limit),
        ]
        let rows = switch selection {
        case .all:
            try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.flowsFirstSeen), range)
        case let .actor(id):
            try FlowRow.fetchAll(
                connection.cachedStatement(sql: StoreSQL.flowsOfActor),
                range + ["uuid": id.rawValue]
            )
        case let .session(id):
            try FlowRow.fetchAll(
                connection.cachedStatement(sql: StoreSQL.flowsOfSession),
                range + ["uuid": id.rawValue]
            )
        case let .destination(key):
            try FlowRow.fetchAll(
                connection.cachedStatement(sql: StoreSQL.flowsOfDestination),
                range + ["key": Data(key.bytes)]
            )
        }
        return try page(rows.prefix(limit), isCut: rows.count > limit)
    }

    /// Every connection with no end.
    func openConnections() throws -> FlowPage {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.flowsOpen), [:])
        return try page(rows[...], isCut: false)
    }

    /// The records of some rows, with their runs. A row that cannot be read is counted and left out. One that holds a
    /// code this version does not know is there, with that one fact not known.
    func page(_ rows: ArraySlice<FlowRow>, isCut: Bool, revision: Int64? = nil) throws -> FlowPage {
        let next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        let statement = try connection.cachedStatement(sql: StoreSQL.flowRecord)
        let found = try rows.compactMap { row in
            let id: Int64 = try row.value("id")
            return try FlowRow.fetchOne(statement, ["id": id])
        }
        let records = try reader.safelyReadable(found, "connections") { try $0.flowRecord() }
        var runs: [FlowRunID: FlowRunRecord] = [:]
        for id in Set(records.values.map(\.run)) {
            runs[id] = try reader.run(id)
        }
        return FlowPage(
            records: records.values,
            runs: runs,
            unreadable: records.unreadable,
            revision: revision ?? next - 1,
            isCut: isCut
        )
    }
}

extension FlowStore {
    /// The one way to what can say where something connected. It is refused while the file may hold where a listed
    /// browser did, and so is one that was already under way when that began (store.md §15.8).
    nonisolated func readFarEnds<Value: Sendable>(
        _ work: @escaping @Sendable (FarEndReader) throws -> Value
    ) async throws(FlowReadError) -> Value {
        guard !database.isClosed else { throw .unavailable }
        let begun = try database.farEnds.withLock { gate throws(FlowReadError) in try gate.begin() }
        let value = try await read { try work(FarEndReader($0.connection)) }
        try database.farEnds.withLock { gate throws(FlowReadError) in try gate.end(begun) }
        return value
    }
}

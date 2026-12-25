// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsCore

/// Takes back what is stored of a session that turns out to run in another person's login (store.md §15.7).
extension FlowWriter {
    /// Leaves nothing of a session but what connections of the person's own that were made in it say themselves.
    ///
    /// The sessions started inside it name it no more. Where nothing names it, its row goes, and the row of its agent
    /// with it if that was all there was of the agent. Where a connection does, that connection is the person's, and so
    /// is what it says of who made it: the row stays as the connection alone would have made it.
    mutating func takeBack(_ root: SessionRoot) throws {
        let find = try connection.cachedStatement(sql: StoreSQL.sessionFind)
        guard let id = try row(find, root.columns) else { return }
        let key: FlowColumns = ["id": id]
        try clear(connection.cachedStatement(sql: StoreSQL.sessionLeave), key)
        let connected = try connection.cachedStatement(sql: StoreSQL.sessionFirstConnection)
        let firstSeen = try Double.fetchOne(connected, arguments: key.arguments)
        let named = try connection.cachedStatement(sql: StoreSQL.sessionIsNamed)
        if try firstSeen != nil || Bool.fetchOne(named, arguments: key.arguments) == true {
            let strip = try connection.cachedStatement(sql: StoreSQL.sessionAsConnected)
            try clear(strip, key + ["first_seen": firstSeen])
            return
        }
        let actor = try row(connection.cachedStatement(sql: StoreSQL.sessionActor), key)
        try clear(connection.cachedStatement(sql: StoreSQL.sessionDelete), key)
        roots[id] = nil
        try clear(connection.cachedStatement(sql: StoreSQL.actorDeleteUnnamed), ["id": actor])
    }

    /// Runs a statement that takes something out, and notes whether it did.
    private mutating func clear(_ statement: Statement, _ columns: FlowColumns) throws {
        try statement.execute(arguments: columns.arguments)
        hasCleared = hasCleared || connection.changesCount > 0
    }
}

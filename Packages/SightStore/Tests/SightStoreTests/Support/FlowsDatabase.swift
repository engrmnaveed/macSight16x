// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore

/// A database at the latest version in a temporary folder of its own, with the graph of right rows in it, closed and
/// removed when the value goes away.
final class FlowsDatabase: Sendable {
    let folder: TemporaryFolder
    let database: SightDatabase

    private init(folder: TemporaryFolder, database: SightDatabase) {
        self.folder = folder
        self.database = database
    }

    static func make(withGraph: Bool = true) async throws -> FlowsDatabase {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        if withGraph {
            try await database.pool.write { try FlowRows.insertGraph(in: $0) }
        }
        return FlowsDatabase(folder: folder, database: database)
    }

    var pool: DatabasePool {
        database.pool
    }

    deinit {
        database.close()
    }

    /// What refused a write: SQLite's extended result code and its message, which names the constraint.
    static func refusal(of write: () throws -> Void) -> (code: ResultCode, message: String)? {
        do {
            try write()
            return nil
        } catch let error as DatabaseError {
            return (error.extendedResultCode, error.message ?? "")
        } catch {
            return (.SQLITE_ERROR, "\(error)")
        }
    }

    /// The SQL each flow table was created with, by name.
    static func tableSQL(_ connection: Database) throws -> [String: String] {
        var tables: [String: String] = [:]
        for table in FlowRows.tables {
            tables[table] = try String.fetchOne(
                connection,
                sql: "SELECT sql FROM sqlite_schema WHERE type = 'table' AND name = ?",
                arguments: [table]
            )
        }
        return tables
    }
}

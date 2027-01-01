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

    /// How often the host only a browser reaches stands in the database's file and in its log, read as bytes.
    func copiesOfBrowsersHost() throws -> Int {
        let host = Data(PipelineFlow.browsersHost.utf8)
        let path = database.url.path(percentEncoded: false)
        return try [path, path + "-wal"].reduce(0) { total, file in
            let data = try Data(contentsOf: URL(filePath: file))
            var copies = 0
            var from = data.startIndex
            while let found = data.range(of: host, in: from ..< data.endIndex) {
                copies += 1
                from = found.upperBound
            }
            return total + copies
        }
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

    /// The CHECKs on session and process are spread across three migrations. Read those statements as written,
    /// since SQLite may rewrite a table's definition when adding a column.
    static func tableSQL(_ connection: Database) throws -> [String: String] {
        var tables: [String: String] = [:]
        for table in FlowRows.tables {
            if table == "session" || table == "process" {
                tables[table] = [StoreSQL.flows1, StoreSQL.flows2, StoreSQL.flows3]
                    .flatMap { $0.split(separator: ";") }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.hasPrefix("CREATE TABLE \(table) ") || $0.hasPrefix("ALTER TABLE \(table) ") }
                    .joined(separator: ";\n")
                continue
            }
            tables[table] = try String.fetchOne(
                connection,
                sql: "SELECT sql FROM sqlite_schema WHERE type = 'table' AND name = ?",
                arguments: [table]
            )
        }
        return tables
    }
}

// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-sql.swift, read as an ordinary file of the store. The check fails unless it
// reports exactly the lines marked `expect` below. This file is never built: no target or package includes Scripts/.
// Unmarked lines must pass.

import GRDB

enum FixtureQueries {
    static func good(_ connection: Database, name: String) throws {
        // Fixed SQL from StoreSQL, with the value bound.
        try connection.execute(sql: StoreSQL.seriesLookup, arguments: [name])
        _ = try Row.fetchAll(connection, sql: StoreSQL.seriesIDs)
    }

    static func bad(_ connection: Database, name: String, table: String) throws {
        try connection.execute(sql: "DELETE FROM metric_series WHERE name = '\(name)'") // expect: sql-not-from-storesql
        let text = "SELECT * FROM " + table
        _ = try Row.fetchAll(connection, sql: text) // expect: sql-not-from-storesql
        try connection.execute(literal: "DELETE FROM metric_series WHERE name = \(name)") // expect: sql-builder-api
        _ = SQL("SELECT 1") // expect: sql-builder-api
        _ = SQLRequest<Row>("SELECT 1") // expect: sql-builder-api
    }
}

extension StoreSQL { // expect: storesql-elsewhere
    static let other = "SELECT 1"
}

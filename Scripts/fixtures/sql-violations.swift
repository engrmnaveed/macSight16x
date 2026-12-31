// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-sql.swift, read as an ordinary file of the store. The check fails unless it
// reports exactly the lines marked `expect` below. This file is never built: no target or package includes Scripts/.
// Unmarked lines must pass.

import GRDB

enum FixtureQueries {
    static func good(_ conn: Database, name: String) throws {
        // One StoreSQL constant, the value bound. Spaces and line breaks around it do not matter.
        try conn.execute(sql: StoreSQL.seriesLookup, arguments: [name])
        _ = try Row.fetchAll(conn, sql: StoreSQL.seriesIDs)
        try conn.execute(
            sql:
            StoreSQL.seriesCount
        )
        _ = try Row.fetchAll(conn, sql: StoreSQL.seriesIDs) // a comment may say sql: "SELECT 1"
        // try conn.execute(sql: "SELECT 1") is only a comment.
        _ = "a message may say sql: \(name)"
    }

    static func built(_ conn: Database, name: String, table: String) throws {
        try conn.execute(sql: "DELETE FROM t WHERE name = '\(name)'") // expect: sql-not-from-storesql
        let text = "SELECT * FROM " + table
        _ = try Row.fetchAll(conn, sql: text) // expect: sql-not-from-storesql
        _ = try Row.fetchAll(conn, sql: StoreSQL.seriesIDs + " WHERE '\(name)'") // expect: sql-not-from-storesql
        try conn.execute(sql: StoreSQL.x.replacingOccurrences(of: "a", with: name)) // expect: sql-not-from-storesql
        _ = try Row.fetchAll(conn, sql: StoreSQL.seriesIDs.lowercased()) // expect: sql-not-from-storesql
        // swiftlint:disable colon
        // swiftformat:disable:next all
        try conn.execute(sql : "DELETE FROM t WHERE name = '\(name)'") // expect: sql-not-from-storesql
        // swiftlint:enable colon
    }

    static func notOneConstant(_ conn: Database, hourly: Bool) throws {
        // Safe, but more than one constant: the check cannot prove it, so it refuses it.
        _ = try Row.fetchAll(conn, sql: hourly ? StoreSQL.hours : StoreSQL.quarters) // expect: sql-not-from-storesql
    }

    static func builders(_ conn: Database, name: String) throws {
        try conn.execute(literal: "DELETE FROM t WHERE name = \(name)") // expect: sql-builder-api
        _ = SQL("SELECT 1") // expect: sql-builder-api
        _ = SQLRequest<Row>("SELECT 1") // expect: sql-builder-api
        _ = sqlite3_exec(nil, "DELETE FROM t", nil, nil, nil) // expect: sqlite-direct
        _ = sqlite3_file_control(handle, "main", operation, &moved) // expect: sqlite-direct
    }
}

extension StoreSQL { // expect: storesql-elsewhere
    static let other = "SELECT 1"
}

// Names that would stand in for the real StoreSQL, so `sql: StoreSQL.seriesIDs` below would not be fixed text.
// swiftlint:disable identifier_name
enum FixtureStandIns {
    static func shadowed(_ conn: Database, name: String) throws {
        let StoreSQL = (seriesIDs: "SELECT \(name)", count: 1) // expect: storesql-elsewhere
        _ = try Row.fetchAll(conn, sql: StoreSQL.seriesIDs)
    }

    static func param(_ conn: Database, StoreSQL: (seriesIDs: String, n: Int)) throws { // expect: storesql-elsewhere
        _ = try Row.fetchAll(conn, sql: StoreSQL.seriesIDs)
    }

    static func queryBuilder(_ conn: Database) throws {
        _ = try Table("metric_series").fetchCount(conn) // expect: sql-builder-api
        _ = Column("name") // expect: sql-builder-api
    }
}

// swiftlint:enable identifier_name

struct FixtureRecord: FetchableRecord { // expect: sql-builder-api
    init(row _: Row) {}
}

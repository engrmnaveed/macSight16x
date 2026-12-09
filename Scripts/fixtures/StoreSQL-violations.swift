// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-sql.swift, read as a StoreSQL*.swift file. The check fails unless it reports
// exactly the lines marked `expect` below. This file is never built: no target or package includes Scripts/.
// Unmarked lines must pass. Inside a multi-line string the mark is part of the string's text; the check reads marks
// from the raw file.

extension StoreSQL {
    // Fixed text only: a "+" or a "func" in a comment or a string is not code.
    static let good = "SELECT count(*) + 1 FROM metric_series"
    static let goodBlock = """
    SELECT id FROM metric_series WHERE name = ?
    """

    static let table = "metric_series"
    static let joined = "SELECT * FROM " + table // expect: storesql-built
    static let interpolated = "SELECT * FROM \(table)" // expect: storesql-built
    static let block = """
    SELECT * FROM \(table) // expect: storesql-built
    """
    static let concatenated = """
    SELECT * FROM
    """ + table // expect: storesql-built
    static let formatted = String(format: "SELECT * FROM %@", table) // expect: storesql-built
    static let closure = { (name: String) in "SELECT * FROM " + name } // expect: storesql-built
    static subscript(name: String) -> String { // expect: storesql-built
        "SELECT * FROM " + name // expect: storesql-built
    }

    static func make(_ name: String) -> String { // expect: storesql-built
        name // expect: storesql-built
    }

    static var computed: String { // expect: storesql-built
        table // expect: storesql-built
    }
}

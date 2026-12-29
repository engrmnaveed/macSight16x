// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows

/// Why a stored row could not be read: a column that is missing, or that does not hold what its table says it does. A
/// value no type has, such as a code reserved for a later version, is a `FlowValueRefusal` instead.
enum FlowRowRefusal: Error {
    case missing
    case malformed
}

/// One row of a flow table, or of a vitals' table, read by column name with every value checked. Nothing here traps: a
/// value of another type than its column's throws, so one damaged row costs that row and not the app.
struct FlowRow {
    private let row: Row
    private let columns: [String: Int]

    /// The first row a statement gives.
    static func fetchOne(_ statement: Statement, _ columns: FlowColumns) throws -> FlowRow? {
        try fetchOne(statement, with: columns.arguments)
    }

    /// The same, for a statement whose arguments go by their place.
    static func fetchOne(_ statement: Statement, with arguments: StatementArguments) throws -> FlowRow? {
        let index = index(of: statement)
        return try Row.fetchOne(statement, arguments: arguments).map { FlowRow(row: $0, columns: index) }
    }

    /// Every row a statement gives.
    static func fetchAll(_ statement: Statement, _ columns: FlowColumns) throws -> [FlowRow] {
        let index = index(of: statement)
        return try Row.fetchAll(statement, arguments: columns.arguments).map { FlowRow(row: $0, columns: index) }
    }

    /// Goes through the rows a statement gives, one at a time, so that none is held in memory. A row is not to be kept
    /// past its call.
    static func forEach(_ statement: Statement, _ columns: FlowColumns, _ use: (FlowRow) throws -> Void) throws {
        try forEach(statement, with: columns.arguments, use)
    }

    /// The same, for a statement whose arguments go by their place.
    private static func forEach(
        _ statement: Statement,
        with arguments: StatementArguments,
        _ use: (FlowRow) throws -> Void
    ) throws {
        let index = index(of: statement)
        let rows = try Row.fetchCursor(statement, arguments: arguments)
        while let row = try rows.next() {
            try use(FlowRow(row: row, columns: index))
        }
    }

    /// What is read of every row a statement gives, and nothing for a row that gives `nil`. One whose values make no
    /// sense is left out and counted; a failure of the database itself is thrown.
    static func read<Value>(
        _ statement: Statement,
        with arguments: StatementArguments,
        leavingOut unreadable: inout Int,
        _ value: (FlowRow) throws -> Value?
    ) throws -> [Value] {
        var values: [Value] = []
        try forEach(statement, with: arguments) { row in
            do {
                if let value = try value(row) {
                    values.append(value)
                }
            } catch is FlowRowRefusal {
                unreadable += 1
            }
        }
        return values
    }

    /// What is read of every row a statement gives: that alone is held in memory, and nothing for a row that gives
    /// `nil`.
    static func read<Value>(
        _ statement: Statement,
        _ columns: FlowColumns,
        _ value: (FlowRow) throws -> Value?
    ) throws -> [Value] {
        var values: [Value] = []
        try forEach(statement, columns) { row in
            if let value = try value(row) {
                values.append(value)
            }
        }
        return values
    }

    private static func index(of statement: Statement) -> [String: Int] {
        Dictionary(zip(statement.columnNames, 0...), uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Plain values

    /// A column's value, or `nil` where it is NULL.
    func optional<Value: DatabaseValueConvertible>(_ column: String) throws -> Value? {
        guard let index = columns[column] else { throw FlowRowRefusal.missing }
        let stored: DatabaseValue = row[index]
        guard !stored.isNull else { return nil }
        guard let value = Value.fromDatabaseValue(stored) else { throw FlowRowRefusal.malformed }
        return value
    }

    /// A column's value, where the table allows no NULL.
    func value<Value: DatabaseValueConvertible>(_ column: String) throws -> Value {
        guard let value: Value = try optional(column) else { throw FlowRowRefusal.missing }
        return value
    }

    /// A time, kept as Unix seconds.
    func time(_ column: String) throws -> Date {
        try Date(timeIntervalSince1970: value(column))
    }

    /// A time that may be NULL.
    func optionalTime(_ column: String) throws -> Date? {
        let seconds: Double? = try optional(column)
        return seconds.map { Date(timeIntervalSince1970: $0) }
    }

    // MARK: - Facts

    /// An enumeration's value, by its stored code.
    func coded<Value: FlowCoded>(_ column: String) throws -> Value {
        try Value(code: value(column))
    }

    /// An enumeration's value, or `nil` for a code no case has: for a column whose row is read all the same.
    func codedIfKnown<Value: FlowCoded>(_ column: String) throws -> Value? {
        let code: Int64 = try value(column)
        return try? Value(code: code)
    }

    /// A flag that is 0 or 1. No later version can give it a third value, so another number is damage and costs the
    /// row, where a plain `Bool` would read it as yes.
    func flag(_ column: String) throws -> Bool {
        guard let flag = try optionalFlag(column) else { throw FlowRowRefusal.missing }
        return flag
    }

    /// A flag that may be NULL.
    func optionalFlag(_ column: String) throws -> Bool? {
        guard let stored: Int64 = try optional(column) else { return nil }
        guard stored == 0 || stored == 1 else { throw FlowRowRefusal.malformed }
        return stored == 1
    }

    /// A fact and its reason.
    func fact<Value>(_ value: Value?, reason column: String) throws -> FlowFact<Value> {
        try FlowFact(value: value, unknownCode: optional(column))
    }

    /// An enumeration's value that may not be known, and its reason.
    func codedFact<Value: FlowCoded>(_ column: String, reason: String) throws -> FlowFact<Value> {
        let code: Int64? = try optional(column)
        return try fact(code.map { try Value(code: $0) }, reason: reason)
    }

    /// Observed text with its mark, or `nil` where it is NULL.
    func text(_ column: String, truncated: String) throws -> ObservedString? {
        guard let text: String = try optional(column) else { return nil }
        guard let observed = try ObservedString.stored(text, truncated: flag(truncated)) else {
            throw FlowRowRefusal.malformed
        }
        return observed
    }

    /// A process from its two columns, or `nil` where both are NULL.
    func process(_ pid: String, _ start: String) throws -> ProcessKey? {
        guard let number: Int64 = try optional(pid) else { return nil }
        guard let narrow = Int32(exactly: number) else { throw FlowRowRefusal.malformed }
        return try ProcessKey(pid: narrow, startMicroseconds: value(start))
    }

    /// A count that may not be known, and its reason.
    func countFact(_ column: String, reason: String) throws -> FlowFact<UInt32> {
        try fact(count(column), reason: reason)
    }

    /// A count, or `nil` where it is NULL.
    func count(_ column: String) throws -> UInt32? {
        guard let stored: Int64 = try optional(column) else { return nil }
        guard let count = UInt32(exactly: stored) else { throw FlowRowRefusal.malformed }
        return count
    }
}

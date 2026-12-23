// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// Reads the flow tables inside a transaction or a snapshot the caller holds, so that everything one read gives stood
/// at the same moment.
struct FlowReader {
    let connection: Database

    init(_ connection: Database) {
        self.connection = connection
    }

    // MARK: - Connections

    /// The connections changed after a revision, in the order they changed.
    func changes(after revision: Int64, limit: Int) throws -> FlowPage {
        let statement = try connection.cachedStatement(sql: StoreSQL.flowsChanged)
        let limit = max(limit, 1)
        let rows = try FlowRow.fetchAll(statement, ["after": revision, "limit": Self.oneMore(than: limit)])
        let kept = rows.prefix(limit)
        let through: Int64? = try rows.count > limit ? kept.last?.value("rev") : nil
        return try page(kept, isCut: rows.count > limit, revision: through)
    }

    /// The connections a selection names that were first seen in a span, the latest first.
    func connections(_ selection: FlowSelection, firstSeenIn span: Range<Date>, limit: Int) throws -> FlowPage {
        let limit = max(limit, 1)
        let range: FlowColumns = [
            "from": span.lowerBound.stored, "to": span.upperBound.stored, "limit": Self.oneMore(than: limit),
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

    /// The records of some rows, with their runs. A row that cannot be read is counted and left out.
    private func page(_ rows: ArraySlice<FlowRow>, isCut: Bool, revision: Int64? = nil) throws -> FlowPage {
        let next = try Int64.fetchOne(connection.cachedStatement(sql: StoreSQL.nextRevision)) ?? 1
        let statement = try connection.cachedStatement(sql: StoreSQL.flowRecord)
        let found = try rows.compactMap { row in
            let id: Int64 = try row.value("id")
            return try FlowRow.fetchOne(statement, ["id": id])
        }
        let records = try readable(found) { try $0.flowRecord() }
        var runs: [FlowRunID: FlowRunRecord] = [:]
        for id in Set(records.values.map(\.run)) {
            runs[id] = try run(id)
        }
        return FlowPage(
            records: records.values,
            runs: runs,
            unreadable: records.unreadable,
            revision: revision ?? next - 1,
            isCut: isCut
        )
    }

    // MARK: - Runs, gaps and coverage

    /// A run, or `nil` when the store has none by that id or cannot read it.
    func run(_ id: FlowRunID) throws -> FlowRunRecord? {
        try reading(of: id)?.value
    }

    /// The same, and whether the run holds a code this version does not know, which a write goes by.
    func reading(of id: FlowRunID) throws -> SafeReading<FlowRunRecord>? {
        let statement = try connection.cachedStatement(sql: StoreSQL.runByID)
        return try readable(FlowRow.fetchAll(statement, ["id": id.rawValue])) { try $0.runRecord() }.values.first
    }

    /// The latest run of a source.
    func latestRun(of source: ConnectionProviderID) throws -> FlowRunRecord? {
        let statement = try connection.cachedStatement(sql: StoreSQL.runLatest)
        return try runs(FlowRow.fetchAll(statement, ["source": source.code])).values.first
    }

    /// The runs with no end.
    func unfinishedRuns() throws -> [FlowRunRecord] {
        try runs(FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.runsUnfinished), [:])).values
    }

    /// What was observed over a span.
    func observation(over span: Range<Date>) throws -> FlowObservation {
        let range: FlowColumns = ["from": span.lowerBound.stored, "to": span.upperBound.stored]
        let runs = try runs(FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.runsDuring), range))
        let gapRows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.gapsDuring), range)
        let gaps = try safelyReadable(gapRows, "gaps") { try $0.flowGaps() }
        let statement = try connection.cachedStatement(sql: StoreSQL.coverageDuring)
        let minuteRows = try runs.values.flatMap { try FlowRow.fetchAll(statement, range + ["run": $0.id.rawValue]) }
        let minutes = try safelyReadable(minuteRows, "minutes of coverage") {
            try SafeReading(value: $0.coverageReading(), hasUnknownCode: false)
        }
        return FlowObservation(
            runs: runs.values,
            gaps: gaps.values.flatMap(\.self),
            coverage: minutes.values,
            unreadable: runs.unreadable + gaps.unreadable + minutes.unreadable,
            unrecognized: runs.unrecognized + gaps.unrecognized
        )
    }

    /// When the connection history was last erased, or `nil` when it never was.
    func lastErased() throws -> Date? {
        let statement = try connection.cachedStatement(sql: StoreSQL.lastErased)
        return try FlowRow.fetchOne(statement, [:])?.optionalTime("erased_at")
    }

    private func runs(_ rows: [FlowRow]) throws -> Readable<FlowRunRecord> {
        try safelyReadable(rows, "runs") { try $0.runRecord() }
    }

    // MARK: - Sessions

    /// A session, or `nil` when the store has none by that identifier or cannot read it.
    func session(_ id: SessionID) throws -> FlowSessionRecord? {
        let statement = try connection.cachedStatement(sql: StoreSQL.sessionByID)
        return try readable(FlowRow.fetchAll(statement, ["uuid": id.rawValue])) { try $0.sessionRecord() }.values.first
    }

    /// The sessions going on at some time in a span, the latest first.
    func sessions(during span: Range<Date>, limit: Int) throws -> FlowSessionPage {
        let limit = max(limit, 1)
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.sessionsDuring), [
            "from": span.lowerBound.stored, "to": span.upperBound.stored, "limit": Self.oneMore(than: limit),
        ])
        let sessions = try readable(rows.prefix(limit)) { try $0.sessionRecord() }
        return FlowSessionPage(
            sessions: sessions.values,
            unreadable: sessions.unreadable,
            isCut: rows.count > limit
        )
    }

    // MARK: - What a start ends

    /// The runs, connections and sessions with no end. One that cannot be read is left out, and stays as it is.
    func leftovers() throws -> FlowLeftovers {
        let open = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.flowsLeftOpen), [:])
        let sessions = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.sessionsLeftOpen), [:])
        return try FlowLeftovers(
            runs: unfinishedRuns(),
            connections: open.map { row in
                try FlowLeftovers.Connection(
                    id: ConnectionID(rawValue: row.value("connection")),
                    run: FlowRunID(rawValue: row.value("run"))
                )
            },
            sessions: readable(sessions) { try $0.sessionRecord() }.values.map(\.session)
        )
    }

    // MARK: - Reading what may not be readable

    /// What could be read of some rows, how many could not, and how many were read though they hold a code this version
    /// does not know.
    struct Readable<Value> {
        var values: [Value] = []
        var unreadable = 0
        var unrecognized = 0
    }

    /// Reads the rows that say when Sight was looking, and logs how many of them were not read, or not wholly: only the
    /// numbers, never what a row holds.
    private func safelyReadable<Value>(
        _ rows: [FlowRow],
        _ what: StaticString,
        _ read: (FlowRow) throws -> SafeReading<Value>
    ) throws -> Readable<Value> {
        let readings = try readable(rows, read)
        let unrecognized = readings.values.count(where: \.hasUnknownCode)
        if readings.unreadable > 0 || unrecognized > 0 {
            FlowStore.log.error("""
            Of the stored \(what, privacy: .public), \(readings.unreadable, privacy: .public) could not be read and \
            \(unrecognized, privacy: .public) hold a code this version does not know
            """)
        }
        return Readable(
            values: readings.values.map(\.value),
            unreadable: readings.unreadable,
            unrecognized: unrecognized
        )
    }

    /// Reads each row, counting one whose values make no sense. A failure of the database itself is thrown.
    func readable<Row, Value>(
        _ rows: some Sequence<Row>,
        _ read: (Row) throws -> Value
    ) throws -> Readable<Value> {
        var result = Readable<Value>()
        for row in rows {
            do {
                try result.values.append(read(row))
            } catch is FlowValueRefusal {
                result.unreadable += 1
            } catch is FlowRowRefusal {
                result.unreadable += 1
            }
        }
        return result
    }

    /// One row past a limit, which says whether there was more.
    private static func oneMore(than limit: Int) -> Int64 {
        Int64(min(limit, Int.max - 1)) + 1
    }
}

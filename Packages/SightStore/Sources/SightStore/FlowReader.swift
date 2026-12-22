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
        let statement = try connection.cachedStatement(sql: StoreSQL.runByID)
        return try readable(FlowRow.fetchAll(statement, ["id": id.rawValue])) { try $0.runRecord() }.values.first
    }

    /// The latest run of a source.
    func latestRun(of source: ConnectionProviderID) throws -> FlowRunRecord? {
        let statement = try connection.cachedStatement(sql: StoreSQL.runLatest)
        return try readable(FlowRow.fetchAll(statement, ["source": source.code])) { try $0.runRecord() }.values.first
    }

    /// The runs with no end.
    func unfinishedRuns() throws -> [FlowRunRecord] {
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.runsUnfinished), [:])
        return try readable(rows) { try $0.runRecord() }.values
    }

    /// What was observed over a span.
    func observation(over span: Range<Date>) throws -> FlowObservation {
        let range: FlowColumns = ["from": span.lowerBound.stored, "to": span.upperBound.stored]
        let runRows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.runsDuring), range)
        let runs = try readable(runRows) { try $0.runRecord() }
        let gapRows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.gapsDuring), range)
        let gaps = try readable(gapRows) { try $0.flowGap() }
        let statement = try connection.cachedStatement(sql: StoreSQL.coverageDuring)
        let minuteRows = try runs.values.flatMap { try FlowRow.fetchAll(statement, range + ["run": $0.id.rawValue]) }
        let minutes = try readable(minuteRows) { try $0.coverageReading() }
        return FlowObservation(
            runs: runs.values,
            gaps: gaps.values,
            coverage: minutes.values,
            unreadable: runs.unreadable + gaps.unreadable + minutes.unreadable
        )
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

    // MARK: - Reading what may not be readable

    /// What could be read of some rows, and how many could not.
    private struct Readable<Value> {
        var values: [Value] = []
        var unreadable = 0
    }

    /// Reads each row, counting one whose values make no sense. A failure of the database itself is thrown.
    private func readable<Value>(
        _ rows: some Sequence<FlowRow>,
        _ read: (FlowRow) throws -> Value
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

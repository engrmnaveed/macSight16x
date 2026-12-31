// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// Reads the flow tables inside a transaction or a snapshot the caller holds, so that everything one read gives stood
/// at the same moment. What it gives tells of no far end: that is `FarEndReader`'s, which is not always to be had.
struct FlowReader {
    let connection: Database

    init(_ connection: Database) {
        self.connection = connection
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
        let (runs, gaps) = try looked(over: span)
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

    /// The runs that were going on in a span, and the gaps that reach into it.
    func looked(
        over span: Range<Date>
    ) throws -> (runs: Readable<FlowRunRecord>, gaps: Readable<[FlowGapRecord]>) {
        let range: FlowColumns = ["from": span.lowerBound.stored, "to": span.upperBound.stored]
        let runs = try runs(FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.runsDuring), range))
        let gaps = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.gapsDuring), range)
        return try (runs, safelyReadable(gaps, "gaps") { try $0.flowGaps() })
    }

    /// The hours of a span that counted more connections than are still stored, each with how many are missing.
    func missingConnections(in span: Range<Date>) throws -> [Int64: Int] {
        let starts = RollUpTier.hour.starts(in: span)
        let statement = try connection.cachedStatement(sql: StoreSQL.hoursShort)
        let rows = try FlowRow.fetchAll(statement, ["from": starts.lowerBound, "to": starts.upperBound])
        return try Dictionary(uniqueKeysWithValues: rows.map { try ($0.value("hour"), $0.value("missing")) })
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
        return try sessions(FlowRow.fetchAll(statement, ["uuid": id.rawValue])).values.first
    }

    /// The sessions going on at some time in a span, the latest first.
    func sessions(during span: Range<Date>, limit: Int) throws -> FlowSessionPage {
        let limit = max(limit, 1)
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.sessionsDuring), [
            "from": span.lowerBound.stored, "to": span.upperBound.stored, "limit": Self.oneMore(than: limit),
        ])
        let sessions = try sessions(rows.prefix(limit))
        return FlowSessionPage(
            sessions: sessions.values,
            unreadable: sessions.unreadable,
            isCut: rows.count > limit
        )
    }

    private func sessions(_ rows: some Sequence<FlowRow>) throws -> Readable<FlowSessionRecord> {
        try safelyReadable(rows, "sessions") { try $0.sessionRecord() }
    }

    // MARK: - What a start ends

    /// The runs, connections and sessions with no end. One that cannot be read is left out, and stays as it is. So is a
    /// session with a code this version does not know: its end is written with all that was read of it, and what stands
    /// for such a code is never to be written over it.
    func leftovers() throws -> FlowLeftovers {
        let open = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.flowsLeftOpen), [:])
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.sessionsLeftOpen), [:])
        let sessions = try safelyReadable(rows, "sessions with no end") { row in
            let session = try row.sessionRecord()
            guard !session.hasUnknownCode else { throw FlowValueRefusal.unknownCode }
            return session
        }
        let runs = try unfinishedRuns()
        return try FlowLeftovers(
            runs: runs,
            connections: open.map { row in
                try FlowLeftovers.Connection(
                    id: ConnectionID(rawValue: row.value("connection")),
                    run: FlowRunID(rawValue: row.value("run"))
                )
            },
            sessions: sessions.values.map(\.session),
            losses: runs.map(\.progress.readThrough).min().map { try losses(since: $0) } ?? []
        )
    }

    func losses(since time: Date) throws -> [FlowGapRecord] {
        let range: FlowColumns = ["from": time.stored, "to": Int64.max]
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.gapsDuring), range)
        return try safelyReadable(rows, "gaps") { try $0.flowGaps() }.values.flatMap(\.self).filter {
            $0.reason == .known(.subscriberFellBehind) || $0.reason == .known(.fellBehind)
        }
    }

    // MARK: - Reading what may not be readable

    /// What could be read of some rows, how many could not, and how many were read though they hold a code this version
    /// does not know.
    struct Readable<Value> {
        var values: [Value] = []
        var unreadable = 0
        var unrecognized = 0
    }

    /// Reads rows of which some may hold a code this version does not know, and logs how many of them were not read, or
    /// not wholly: only the numbers, never what a row holds.
    func safelyReadable<Row, Value>(
        _ rows: some Sequence<Row>,
        _ what: StaticString,
        _ read: (Row) throws -> SafeReading<Value>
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
    static func oneMore(than limit: Int) -> Int64 {
        Int64(min(limit, Int.max - 1)) + 1
    }
}

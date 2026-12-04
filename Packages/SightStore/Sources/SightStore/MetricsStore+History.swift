// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// The read side. Reads run outside the actor, each on its own snapshot, so a chart never waits behind a write.
extension MetricsStore: VitalsHistoryProvider {
    /// The most buckets one read returns for one metric: a year of hours fits.
    public nonisolated var bucketLimit: Int {
        10000
    }

    /// Each metric's history over a range, one bucket per step of the resolution.
    public nonisolated func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution
    ) async throws(HistoryReadError) -> [MetricID: RecordedHistory] {
        let starts = resolution.bucketStarts(covering: range)
        guard starts.count <= bucketLimit else {
            throw .rangeTooLarge(buckets: starts.count, limit: bucketLimit)
        }
        let first = starts.first.map { Int64($0.timeIntervalSince1970) } ?? 0
        let grid = HistoryReader.Grid(
            starts: starts,
            resolution: resolution,
            start: first,
            end: first + Int64(starts.count) * resolution.seconds
        )
        return try await read { connection in
            let reached = try HistoryReader.reached(in: connection)
            var histories: [MetricID: RecordedHistory] = [:]
            for metric in metrics where histories[metric] == nil {
                histories[metric] = try HistoryReader.history(of: metric, grid: grid, reached: reached, in: connection)
            }
            return histories
        }
    }

    /// The recorded metrics with a name, with whatever instances they had.
    public nonisolated func metrics(named name: MetricName) async throws(HistoryReadError) -> [MetricID] {
        try await read { connection in
            try Row.fetchAll(connection, sql: StoreSQL.seriesNamed, arguments: [name.text]).compactMap { row in
                SeriesKey.metric(named: name, kind: row[0], index: row[1], text: row[2], truncated: row[3])
            }
        }
    }

    /// The time up to which history has been recorded, or `nil` when nothing has been.
    public nonisolated func recordedThrough() async throws(HistoryReadError) -> Date? {
        try await read { connection in
            try HistoryReader.reached(in: connection).pulledThrough
                .map { Date(timeIntervalSince1970: TimeInterval($0)) }
        }
    }

    private nonisolated func read<Value: Sendable>(
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(HistoryReadError) -> Value {
        guard !database.isClosed else { throw .unavailable }
        do {
            return try await database.pool.read(work)
        } catch {
            Self.log.error("A history read failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .readFailed
        }
    }
}

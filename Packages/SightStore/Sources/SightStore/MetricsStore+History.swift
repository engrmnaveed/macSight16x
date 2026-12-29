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

    /// Each metric's history over a range, one bucket per step of the resolution. A metric with a stored row that
    /// cannot be read is left out, so that its chart says so.
    public nonisolated func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution
    ) async throws(HistoryReadError) -> [MetricID: RecordedHistory] {
        let count = resolution.bucketStarts(covering: range).count
        guard count <= bucketLimit else {
            throw .rangeTooLarge(buckets: count, limit: bucketLimit)
        }
        return try await read { connection in
            let reached = try HistoryReader.reached(in: connection)
            let grid = HistoryReader.grid(for: range, resolution: resolution, reached: reached)
            var histories: [MetricID: RecordedHistory] = [:]
            var unreadable = 0
            for metric in Set(metrics) {
                histories[metric] = try HistoryReader.history(
                    of: metric, grid: grid, reached: reached, in: connection, leavingOut: &unreadable
                )
            }
            Self.tell(ofUnreadable: unreadable)
            return histories
        }
    }

    /// The recorded metrics with a name, with whatever instances they had.
    public nonisolated func metrics(named name: MetricName) async throws(HistoryReadError) -> [MetricID] {
        try await read { connection in
            var unreadable = 0
            let named = try connection.cachedStatement(sql: StoreSQL.seriesNamed)
            let metrics = try FlowRow.read(named, with: [name.text], leavingOut: &unreadable) { row in
                try SeriesKey.metric(
                    named: name,
                    kind: row.value("instance_kind"),
                    index: row.value("instance_index"),
                    text: row.value("instance_text"),
                    truncated: row.value("instance_truncated")
                )
            }
            Self.tell(ofUnreadable: unreadable)
            return metrics
        }
    }

    /// Logs how many rows were left out because they could not be read: the number alone, never what one holds.
    static func tell(ofUnreadable rows: Int) {
        guard rows > 0 else { return }
        log.error("\(rows, privacy: .public) rows of the vitals' history could not be read and were left out")
    }

    /// The time up to which history has been recorded, on the wall clock and on a whole minute, or `nil` when nothing
    /// has been.
    public nonisolated func recordedThrough() async throws(HistoryReadError) -> Date? {
        try await read { connection in
            let reached = try HistoryReader.reached(in: connection)
            let shift = HistoryReader.shift(reached.skew, for: .minute)
            return reached.pulledThrough.map { Date(timeIntervalSince1970: TimeInterval($0) + shift) }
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

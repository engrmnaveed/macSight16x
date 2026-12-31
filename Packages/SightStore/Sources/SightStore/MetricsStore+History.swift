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
            var gaps = HistoryReader.Gaps(from: grid.start, to: grid.end)
            var unreadable = 0
            for metric in Set(metrics) {
                histories[metric] = try HistoryReader.history(
                    of: metric, grid: grid, in: connection, gapRows: &gaps, leavingOut: &unreadable
                )
            }
            Self.tell(ofUnreadable: unreadable + gaps.unreadable, unrecognized: gaps.unrecognized)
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

    /// Count dropped rows apart from retained gaps. No value from a row goes to the log.
    static func tell(ofUnreadable rows: Int, unrecognized: Int = 0) {
        guard rows > 0 || unrecognized > 0 else { return }
        log.error("""
        Vitals history left out \(rows, privacy: .public) unreadable rows and kept \
        \(unrecognized, privacy: .public) gaps with unknown reasons
        """)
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

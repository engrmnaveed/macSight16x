// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// The pull's one transaction.
extension MetricsStore {
    /// What a write learned about series.
    struct Written: Sendable {
        /// Series made or found during the write.
        var added: [MetricID: Int64] = [:]
        /// Metrics not stored because the store holds `seriesLimit` series.
        var refused: Set<MetricID> = []
    }

    /// Writes a pull's minutes, gaps and progress in one transaction. After the clock went back, the recent minutes
    /// from the new time on go first, as the sampler's rings drop their points from that time on.
    func write(
        _ batch: PullBatch,
        progress: StoreProgress,
        checkpoints: Bool,
        deleteRecentFrom: Int64?
    ) async throws(StoreError) -> Written {
        guard !database.isClosed else { throw .closed }
        let known = seriesIDs
        do {
            return try await database.pool.write { connection in
                if let deleteRecentFrom {
                    try connection.execute(sql: StoreSQL.recentDeleteFrom, arguments: [deleteRecentFrom])
                }
                var resolver = SeriesResolver(known: known)
                let replace = try connection.cachedStatement(sql: StoreSQL.recentReplace)
                for item in batch.minutes {
                    guard let id = try resolver.id(of: item.metric, source: item.source, in: connection)
                    else { continue }
                    let row = item.row
                    try replace.execute(arguments: [
                        row.start, id, row.mean, row.lowest, row.highest, row.latest, row.readings, row.unknown,
                    ])
                }
                let marker = try connection.cachedStatement(sql: StoreSQL.recentMarker)
                for item in batch.quiet {
                    guard let id = try resolver.id(of: item.metric, source: item.source, in: connection)
                    else { continue }
                    try marker.execute(arguments: [item.row.start, id])
                }
                let gap = try connection.cachedStatement(sql: StoreSQL.gapUpsert)
                for item in batch.gaps {
                    try gap.execute(arguments: [
                        item.source.text,
                        item.gap.from.timeIntervalSince1970,
                        item.gap.to.timeIntervalSince1970,
                        item.gap.reason.rawValue,
                    ])
                }
                try progress.save(connection, checkpoints: checkpoints)
                return Written(added: resolver.added, refused: resolver.refused)
            }
        } catch {
            Self.log.error("A pull's write failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .writeFailed
        }
    }
}

/// Finds or makes the series of each metric during one write.
struct SeriesResolver {
    let known: [MetricID: Int64]
    var added: [MetricID: Int64] = [:]
    var refused: Set<MetricID> = []
    private var count: Int?

    init(known: [MetricID: Int64]) {
        self.known = known
    }

    /// The series of a metric, made if it is new, or `nil` when the store already holds `seriesLimit` series.
    mutating func id(of metric: MetricID, source: MetricSourceID, in connection: Database) throws -> Int64? {
        if let id = known[metric] ?? added[metric] {
            return id
        }
        let key = SeriesKey(metric)
        if let id = try Int64.fetchOne(connection, sql: StoreSQL.seriesLookup, arguments: key.lookupArguments) {
            added[metric] = id
            return id
        }
        let current = try count ?? Int.fetchOne(connection, sql: StoreSQL.seriesCount) ?? 0
        guard current < MetricsStore.seriesLimit else {
            count = current
            refused.insert(metric)
            return nil
        }
        try connection.execute(sql: StoreSQL.seriesInsert, arguments: key.insertArguments(source: source))
        let id = connection.lastInsertedRowID
        count = current + 1
        added[metric] = id
        return id
    }
}

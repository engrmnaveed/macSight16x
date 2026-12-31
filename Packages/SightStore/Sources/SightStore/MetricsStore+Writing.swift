// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// The pull's one transaction.
extension MetricsStore {
    /// Only these names belong to vitals. Use the same list for the exact text comparison on read.
    static let gapReasons: [GapReason] = [.notRunning, .switchedOff, .fellBehind, .sourceFailed]

    /// What a write learned about series.
    struct Written: Sendable {
        /// Series made or found during the write.
        var added: [MetricID: Int64] = [:]
        /// Metrics not stored because the store holds `seriesLimit` series.
        var refused: Set<MetricID> = []
    }

    /// Writes a pull's minutes, gaps and progress in one transaction. A minute before the last seal goes straight to
    /// the sealed table. A minute is in both tables only when store time, after moving back, reaches minutes it had
    /// sealed; the recent row is then the newer reading, and sealing replaces the older one (store.md §3).
    ///
    /// It writes nothing and returns `nil` where the vitals were erased since `stored` was read.
    func write(
        _ batch: PullBatch,
        from stored: StoreProgress,
        to progress: StoreProgress,
        within wait: WriterWait?
    ) async throws(StoreError) -> Written? {
        guard !database.isClosed else { throw .closed }
        guard batch.gaps.allSatisfy({ Self.gapReasons.contains($0.gap.reason) }) else { throw .writeFailed }
        let known = seriesIDs
        let sealedBefore = progress.movedThrough ?? Int64.min
        do {
            return try await database.pool.write(within: wait) { [database, stepper, clock] connection in
                guard try stored.isStored(connection) else { return nil }
                var resolver = SeriesResolver(known: known)
                let recent = try connection.cachedStatement(sql: StoreSQL.recentReplace)
                let sealed = try connection.cachedStatement(sql: StoreSQL.sealedReplace)
                for item in batch.minutes {
                    guard let id = try resolver.id(of: item.metric, source: item.source, in: connection)
                    else { continue }
                    let row = item.row
                    if row.start < sealedBefore {
                        try sealed.execute(arguments: [
                            id, row.start, row.mean, row.lowest, row.highest, row.latest, row.readings, row.unknown,
                        ])
                    } else {
                        try recent.execute(arguments: [
                            row.start, id, row.mean, row.lowest, row.highest, row.latest, row.readings, row.unknown,
                        ])
                    }
                }
                let recentMarker = try connection.cachedStatement(sql: StoreSQL.recentMarker)
                let sealedMarker = try connection.cachedStatement(sql: StoreSQL.sealedMarker)
                for item in batch.quiet {
                    guard let id = try resolver.id(of: item.metric, source: item.source, in: connection)
                    else { continue }
                    if item.row.start < sealedBefore {
                        try sealedMarker.execute(arguments: [id, item.row.start])
                    } else {
                        try recentMarker.execute(arguments: [item.row.start, id])
                    }
                }
                try Self.writeGaps(batch.gaps, in: connection)
                try database.time.save(progress, after: stored, by: stepper, reading: clock, in: connection)
                return Written(added: resolver.added, refused: resolver.refused)
            }
        } catch {
            Self.log.error("A pull's write failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .writeFailed
        }
    }

    private static func writeGaps(_ gaps: [SourceGap], in connection: Database) throws {
        guard !gaps.isEmpty else { return }
        let statement = try connection.cachedStatement(sql: StoreSQL.gapUpsert)
        for item in gaps {
            try statement.execute(arguments: [
                item.source.text,
                item.gap.from.timeIntervalSince1970,
                item.gap.to.timeIntervalSince1970,
                item.gap.reason.rawValue,
            ])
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

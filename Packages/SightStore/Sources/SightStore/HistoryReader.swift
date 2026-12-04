// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// The queries behind the history reads. Each reads one series by its primary key, so it touches only that series'
/// rows; the recent-minutes table is the one range by time.
enum HistoryReader {
    /// A range of buckets, in Unix seconds.
    struct Grid: Sendable {
        let starts: [Date]
        let resolution: HistoryResolution
        let start: Int64
        let end: Int64
    }

    /// Where the jobs had reached when the read's snapshot was taken.
    struct Reached: Sendable {
        let pulledThrough: Int64?
        let downsampledThrough: Int64?
    }

    static func reached(in connection: Database) throws -> Reached {
        let row = try Row.fetchOne(connection, sql: StoreSQL.progressForReads)
        return Reached(pulledThrough: row?[0], downsampledThrough: row?[1])
    }

    /// One metric's history over a grid.
    static func history(
        of metric: MetricID,
        grid: Grid,
        reached: Reached,
        in connection: Database
    ) throws -> RecordedHistory {
        let recorded = reached.pulledThrough.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let key = SeriesKey(metric)
        guard let row = try Row.fetchOne(connection, sql: StoreSQL.seriesLookup, arguments: key.lookupArguments) else {
            let buckets = grid.starts.map { HistoryBucket(start: $0, content: .unknown(.notReported)) }
            return RecordedHistory(
                metric: metric,
                resolution: grid.resolution,
                buckets: buckets,
                gaps: [],
                recordedThrough: recorded
            )
        }
        let series: Int64 = row[0]
        let source: String = row[1]
        let gaps = try gaps(of: source, from: grid.start, to: grid.end, in: connection)
        let contents: [Int64: HistoryBucket.Content] = switch grid.resolution {
        case .minute:
            try minuteContents(of: series, grid: grid, gaps: gaps, in: connection)
        case .quarterHour, .hour:
            try coarseContents(of: series, grid: grid, reached: reached, in: connection)
        }
        let buckets = grid.starts.map { start in
            HistoryBucket(start: start, content: contents[Int64(start.timeIntervalSince1970)] ?? .unknown(.notReported))
        }
        return RecordedHistory(
            metric: metric,
            resolution: grid.resolution,
            buckets: buckets,
            gaps: gaps,
            recordedThrough: recorded
        )
    }

    private static func minuteContents(
        of series: Int64,
        grid: Grid,
        gaps: [ObservationGap],
        in connection: Database
    ) throws -> [Int64: HistoryBucket.Content] {
        var contents: [Int64: HistoryBucket.Content] = [:]
        for row in try minutes(of: series, from: grid.start, to: grid.end, in: connection) {
            let from = Date(timeIntervalSince1970: TimeInterval(row.start))
            let overlaps = row.isQuiet && gaps.contains { $0.from < from.addingTimeInterval(60) && $0.to >= from }
            contents[row.start] = row.content(overlapsGap: overlaps)
        }
        return contents
    }

    /// Downsampled buckets before `downsampledThrough`, and buckets grouped from minutes from then on, so the newest
    /// days are there before they are downsampled. The boundary is a whole day, so no bucket is counted twice.
    private static func coarseContents(
        of series: Int64,
        grid: Grid,
        reached: Reached,
        in connection: Database
    ) throws -> [Int64: HistoryBucket.Content] {
        let cut = reached.downsampledThrough.map { min(max($0, grid.start), grid.end) } ?? grid.start
        let arguments: StatementArguments = [series, grid.start, cut]
        var rows = try (grid.resolution == .hour
            ? Row.fetchAll(connection, sql: StoreSQL.hours, arguments: arguments)
            : Row.fetchAll(connection, sql: StoreSQL.quarters, arguments: arguments)).map(coarseRow)
        if cut < grid.end {
            let minutes = try minutes(of: series, from: cut, to: grid.end, in: connection)
            rows += CoarseRow.combine(minutes, every: grid.resolution.seconds)
        }
        var contents: [Int64: HistoryBucket.Content] = [:]
        for row in rows {
            contents[row.start] = row.content(bucketMinutes: grid.resolution.minutes)
        }
        return contents
    }

    /// A series' minutes in a range, sealed and recent, oldest first. Where a minute is in both, the recent row wins
    /// as the newer write, as sealing does, unless it only says no read was due and the sealed one has readings.
    static func minutes(
        of series: Int64,
        from start: Int64,
        to end: Int64,
        in connection: Database
    ) throws -> [MinuteRow] {
        var rows: [Int64: MinuteRow] = [:]
        let sealed = try Row.fetchAll(connection, sql: StoreSQL.sealedMinutes, arguments: [series, start, end])
        let recent = try Row.fetchAll(connection, sql: StoreSQL.recentMinutes, arguments: [start, end, series])
        for row in (sealed + recent).map(minuteRow) where !row.isQuiet || rows[row.start]?.isQuiet ?? true {
            rows[row.start] = row
        }
        return rows.values.sorted { $0.start < $1.start }
    }

    /// A source's gaps that overlap a range, oldest first. A reason this version does not know is skipped.
    static func gaps(
        of source: String,
        from start: Int64,
        to end: Int64,
        in connection: Database
    ) throws -> [ObservationGap] {
        try Row.fetchAll(connection, sql: StoreSQL.gapsOfSource, arguments: [source, Double(start), Double(end)])
            .compactMap { row in
                let reason: String = row[2]
                return GapReason(rawValue: reason).map { reason in
                    ObservationGap(
                        from: Date(timeIntervalSince1970: row[0]),
                        to: Date(timeIntervalSince1970: row[1]),
                        reason: reason
                    )
                }
            }
    }

    private static func minuteRow(_ row: Row) -> MinuteRow {
        MinuteRow(
            start: row[0],
            mean: row[1],
            lowest: row[2],
            highest: row[3],
            latest: row[4],
            readings: row[5],
            unknown: row[6]
        )
    }

    private static func coarseRow(_ row: Row) -> CoarseRow {
        CoarseRow(
            start: row[0],
            mean: row[1],
            lowest: row[2],
            highest: row[3],
            latest: row[4],
            minutes: row[5],
            unknownMinutes: row[6],
            quietMinutes: row[7]
        )
    }
}

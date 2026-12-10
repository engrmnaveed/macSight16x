// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightVitals

/// The queries behind the history reads. Each reads one series by its primary key, so it touches only that series'
/// rows; the recent-minutes table is the one range by time.
///
/// Rows are kept in store time (store.md §7). A read is asked in wall-clock time, so its range is shifted by the wall
/// clock's difference from store time, and the times it gives back are shifted the other way. Normally there is none.
enum HistoryReader {
    /// A range of buckets in store time, in Unix seconds.
    struct Grid: Sendable {
        let starts: [Date]
        let resolution: HistoryResolution
        let start: Int64
        let end: Int64
    }

    /// Where the jobs had reached when the read's snapshot was taken, and the wall clock minus store time then.
    struct Reached: Sendable {
        let pulledThrough: Int64?
        let downsampledThrough: Int64?
        let skew: TimeInterval
    }

    static func reached(in connection: Database) throws -> Reached {
        let row = try Row.fetchOne(connection, sql: StoreSQL.progressForReads)
        return Reached(pulledThrough: row?[0], downsampledThrough: row?[1], skew: row?[2] ?? 0)
    }

    /// The buckets, in store time, of a range asked for in wall-clock time.
    /// The wall clock's difference from store time, rounded to whole buckets of a resolution, so buckets read back
    /// on whole UTC minutes, quarters and hours. While the two clocks disagree, values can sit up to half a bucket
    /// from their true time. How far history is recorded is always moved by whole minutes, at every resolution, the
    /// same as `MetricsStore.recordedThrough()`.
    static func shift(_ skew: TimeInterval, for resolution: HistoryResolution) -> TimeInterval {
        (skew / resolution.interval).rounded() * resolution.interval
    }

    static func grid(for range: DateInterval, resolution: HistoryResolution, skew rawSkew: TimeInterval) -> Grid {
        let skew = shift(rawSkew, for: resolution)
        let shifted = DateInterval(
            start: range.start.addingTimeInterval(-skew),
            end: range.end.addingTimeInterval(-skew)
        )
        let starts = resolution.bucketStarts(covering: shifted)
        let first = starts.first.map { Int64($0.timeIntervalSince1970) } ?? 0
        return Grid(
            starts: starts,
            resolution: resolution,
            start: first,
            end: first + Int64(starts.count) * resolution.seconds
        )
    }

    /// One metric's history over a grid, with its times given back in wall-clock time.
    static func history(
        of metric: MetricID,
        grid: Grid,
        reached: Reached,
        in connection: Database
    ) throws -> RecordedHistory {
        let skew = shift(reached.skew, for: grid.resolution)
        let recordedShift = shift(reached.skew, for: .minute)
        let recorded = reached.pulledThrough.map { Date(timeIntervalSince1970: TimeInterval($0) + recordedShift) }
        let key = SeriesKey(metric)
        var contents: [Int64: HistoryBucket.Content] = [:]
        var gaps: [ObservationGap] = []
        if let row = try Row.fetchOne(connection, sql: StoreSQL.seriesLookup, arguments: key.lookupArguments) {
            let series: Int64 = row[0]
            let source: String = row[1]
            gaps = try self.gaps(of: source, from: grid.start, to: grid.end, in: connection)
            switch grid.resolution {
            case .minute:
                contents = try minuteContents(of: series, grid: grid, gaps: gaps, in: connection)
            case .quarterHour, .hour:
                contents = try coarseContents(of: series, grid: grid, reached: reached, gaps: gaps, in: connection)
            }
        }
        return RecordedHistory(
            metric: metric,
            resolution: grid.resolution,
            buckets: grid.starts.map { start in
                HistoryBucket(
                    start: start.addingTimeInterval(skew),
                    content: contents[Int64(start.timeIntervalSince1970)] ?? .unknown(.notReported)
                )
            },
            gaps: gaps.compactMap {
                ObservationGap(
                    from: $0.from.addingTimeInterval(skew),
                    to: $0.to.addingTimeInterval(skew),
                    reason: $0.reason
                )
            },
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
            contents[row.start] = row.content(overlapsGap: row.isQuiet && row.overlaps(gaps))
        }
        return contents
    }

    /// Downsampled buckets before `downsampledThrough`, and buckets grouped from minutes from then on, so the newest
    /// days are there before they are downsampled. The boundary is a whole day, so no bucket is counted twice. Grouped
    /// here or when downsampling, a quiet minute under a gap counts as missing, as it reads at minute resolution.
    private static func coarseContents(
        of series: Int64,
        grid: Grid,
        reached: Reached,
        gaps: [ObservationGap],
        in connection: Database
    ) throws -> [Int64: HistoryBucket.Content] {
        let cut = reached.downsampledThrough.map { min(max($0, grid.start), grid.end) } ?? grid.start
        let arguments: StatementArguments = [series, grid.start, cut]
        var rows = try (grid.resolution == .hour
            ? Row.fetchAll(connection, sql: StoreSQL.hours, arguments: arguments)
            : Row.fetchAll(connection, sql: StoreSQL.quarters, arguments: arguments)).map(coarseRow)
        if cut < grid.end {
            let minutes = try minutes(of: series, from: cut, to: grid.end, in: connection)
            rows += CoarseRow.combine(
                MinuteRow.droppingQuietUnderGaps(minutes, gaps: gaps),
                every: grid.resolution.seconds
            )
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

    /// A source's gaps that overlap a range, oldest first. A reason this version does not know is skipped, and so is
    /// a row whose end comes before its start.
    static func gaps(
        of source: String,
        from start: Int64,
        to end: Int64,
        in connection: Database
    ) throws -> [ObservationGap] {
        try Row.fetchAll(connection, sql: StoreSQL.gapsOfSource, arguments: [source, Double(start), Double(end)])
            .compactMap { row in
                let reason: String = row[2]
                return GapReason(rawValue: reason).flatMap { reason in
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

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
        let reached: Reached
        let starts: [Date]
        let resolution: HistoryResolution
        let start: Int64
        let end: Int64
        /// Where its downsampled buckets end, and those grouped from minutes begin.
        let cut: Int64
    }

    /// Where the jobs had reached when the read's snapshot was taken, and the wall clock minus store time then.
    struct Reached: Sendable {
        let pulledThrough: Int64?
        let downsampledThrough: Int64?
        let skew: TimeInterval
    }

    static func reached(in connection: Database) throws -> Reached {
        let progress = try StoreProgress.load(connection)
        return Reached(
            pulledThrough: progress.pulledThrough,
            downsampledThrough: progress.downsampledThrough,
            skew: progress.clock.skew
        )
    }

    /// The buckets, in store time, of a range asked for in wall-clock time.
    /// The wall clock's difference from store time, rounded to whole buckets of a resolution, so buckets read back
    /// on whole UTC minutes, quarters and hours. While the two clocks disagree, values can sit up to half a bucket
    /// from their true time. How far history is recorded is always moved by whole minutes, at every resolution, the
    /// same as `MetricsStore.recordedThrough()`.
    static func shift(_ skew: TimeInterval, for resolution: HistoryResolution) -> TimeInterval {
        (skew / resolution.interval).rounded() * resolution.interval
    }

    static func grid(for range: DateInterval, resolution: HistoryResolution, reached: Reached) -> Grid {
        let skew = shift(reached.skew, for: resolution)
        let shifted = DateInterval(
            start: range.start.addingTimeInterval(-skew),
            end: range.end.addingTimeInterval(-skew)
        )
        let starts = resolution.bucketStarts(covering: shifted)
        let first = starts.first.map { Int64($0.timeIntervalSince1970) } ?? 0
        let end = first + Int64(starts.count) * resolution.seconds
        return Grid(
            reached: reached,
            starts: starts,
            resolution: resolution,
            start: first,
            end: end,
            cut: reached.downsampledThrough.map { min(max($0, first), end) } ?? first
        )
    }

    /// One metric's history over a grid, with its times given back in wall-clock time, or `nil` where a row of it could
    /// not be read, which is counted: a chart made of the others would not say that something is missing from it. A gap
    /// that could not be read is counted too, and does not cost the chart: it would be every one of its source.
    static func history(
        of metric: MetricID,
        grid: Grid,
        in connection: Database,
        gapRows: inout Gaps,
        leavingOut unreadable: inout Int
    ) throws -> RecordedHistory? {
        let reached = grid.reached
        let skew = shift(reached.skew, for: grid.resolution)
        let recordedShift = shift(reached.skew, for: .minute)
        let recorded = reached.pulledThrough.map { Date(timeIntervalSince1970: TimeInterval($0) + recordedShift) }
        var ofChart = 0
        defer { unreadable += ofChart }
        let lookup = try connection.cachedStatement(sql: StoreSQL.seriesLookup)
        let found = try series(lookup, with: SeriesKey(metric).lookupArguments, leavingOut: &ofChart).first
        var contents: [Int64: HistoryBucket.Content] = [:]
        var gaps: [RecordedGap] = []
        if let found, let source = found.source {
            gaps = try gapRows.read(source, in: connection)
            contents = switch grid.resolution {
            case .minute:
                try minuteContents(of: found.id, grid: grid, gaps: gaps, in: connection, leavingOut: &ofChart)
            case .quarterHour, .hour:
                try coarseContents(of: found.id, grid: grid, gaps: gaps, in: connection, leavingOut: &ofChart)
            }
        }
        guard ofChart == 0 else { return nil }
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
                RecordedGap(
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
        gaps: [RecordedGap],
        in connection: Database,
        leavingOut unreadable: inout Int
    ) throws -> [Int64: HistoryBucket.Content] {
        var contents: [Int64: HistoryBucket.Content] = [:]
        let minutes = try minutes(
            of: series, from: grid.start, to: grid.end, in: connection, leavingOut: &unreadable
        )
        for row in minutes {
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
        gaps: [RecordedGap],
        in connection: Database,
        leavingOut unreadable: inout Int
    ) throws -> [Int64: HistoryBucket.Content] {
        let tier = try grid.resolution == .hour
            ? connection.cachedStatement(sql: StoreSQL.hours)
            : connection.cachedStatement(sql: StoreSQL.quarters)
        var rows = try FlowRow.read(tier, with: [series, grid.start, grid.cut], leavingOut: &unreadable) {
            try $0.coarseRow(every: grid.resolution.seconds)
        }
        if grid.cut < grid.end {
            let minutes = try minutes(
                of: series, from: grid.cut, to: grid.end, in: connection, leavingOut: &unreadable
            )
            rows += CoarseRow.combine(
                MinuteRow.droppingQuietUnderGaps(minutes, gaps: gaps),
                every: grid.resolution.seconds
            )
        }
        var contents: [Int64: HistoryBucket.Content] = [:]
        for row in rows {
            // A gap may have reached the store after this day was grouped.
            let content = row.content(bucketMinutes: grid.resolution.minutes)
            if content == .noReadDue, gaps.overlap(start: row.start, seconds: grid.resolution.seconds) {
                contents[row.start] = .unknown(.notReported)
            } else {
                contents[row.start] = content
            }
        }
        return contents
    }

    // MARK: - Rows, for the charts and for downsampling

    // Each leaves out a row that cannot be read, and counts it.

    /// The series a statement gives, each with its source, or with `nil` where that cannot be read, which is counted.
    static func series(
        _ statement: Statement,
        with arguments: StatementArguments,
        leavingOut unreadable: inout Int
    ) throws -> [(id: Int64, source: String?)] {
        let series: [(id: Int64, source: String?)] = try FlowRow.read(
            statement, with: arguments, leavingOut: &unreadable
        ) {
            try (id: $0.value("id"), source: try? $0.value("source"))
        }
        unreadable += series.count { $0.source == nil }
        return series
    }

    /// A series' minutes in a range, sealed and recent, oldest first. Where a minute is in both, the recent row wins
    /// as the newer write, as sealing does, unless it only says no read was due and the sealed one has readings.
    static func minutes(
        of series: Int64,
        from start: Int64,
        to end: Int64,
        in connection: Database,
        leavingOut unreadable: inout Int
    ) throws -> [MinuteRow] {
        let (sealed, recent) = try (
            connection.cachedStatement(sql: StoreSQL.sealedMinutes),
            connection.cachedStatement(sql: StoreSQL.recentMinutes)
        )
        let read = try FlowRow.read(sealed, with: [series, start, end], leavingOut: &unreadable) { try $0.minuteRow() }
            + FlowRow.read(recent, with: [start, end, series], leavingOut: &unreadable) { try $0.minuteRow() }
        var rows: [Int64: MinuteRow] = [:]
        for row in read where !row.isQuiet || rows[row.start]?.isQuiet ?? true {
            rows[row.start] = row
        }
        return rows.values.sorted { $0.start < $1.start }
    }

    /// One range in one snapshot, shared by all metrics in a read or a day of downsampling. Count each row once.
    struct Gaps {
        private let from: Int64
        private let to: Int64
        private var sources: [String: [RecordedGap]] = [:]
        private(set) var unreadable = 0
        private(set) var unrecognized = 0

        init(from: Int64, to: Int64) {
            self.from = from
            self.to = to
        }

        mutating func read(_ source: String, in connection: Database) throws -> [RecordedGap] {
            if let found = sources[source] {
                return found
            }
            let statement = try connection.cachedStatement(sql: StoreSQL.gapsOfSource)
            var arguments = StatementArguments(MetricsStore.gapReasons.map(\.rawValue))
            arguments += [source, Double(from), Double(to)]
            let gaps = try FlowRow.read(statement, with: arguments, leavingOut: &unreadable) {
                try $0.recordedGap()
            }
            unrecognized += gaps.count { !$0.reason.isKnown }
            sources[source] = gaps
            return gaps
        }
    }
}

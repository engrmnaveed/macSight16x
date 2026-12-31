// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// One metric's readings in one minute, as the minute tables keep them.
struct MinuteRow: Sendable, Equatable {
    /// The minute's start, in Unix seconds.
    let start: Int64
    /// The mean of the known readings, or `nil` when there was none.
    var mean: Double?
    var lowest: Double?
    var highest: Double?
    /// The last known reading.
    var latest: Double?
    /// Known readings.
    var readings: Int
    /// Readings that came back unknown, and readings that were not finite numbers.
    var unknown: Int

    /// All readings, known or not.
    var count: Int {
        readings + unknown
    }

    /// A minute in which no read was due.
    var isQuiet: Bool {
        readings == 0 && unknown == 0
    }

    /// Makes a row.
    init(
        start: Int64,
        mean: Double?,
        lowest: Double?,
        highest: Double?,
        latest: Double?,
        readings: Int,
        unknown: Int
    ) {
        self.start = start
        self.mean = mean
        self.lowest = lowest
        self.highest = highest
        self.latest = latest
        self.readings = readings
        self.unknown = unknown
    }

    /// A minute in which no read was due.
    static func quiet(at start: Int64) -> MinuteRow {
        MinuteRow(start: start, mean: nil, lowest: nil, highest: nil, latest: nil, readings: 0, unknown: 0)
    }

    /// Sums up a minute's points, given in time order. A value that is not a finite number counts as unknown: SQLite
    /// cannot keep it, and no metric means it.
    init(start: Int64, points: some Sequence<MetricPoint>) {
        var sum = 0.0
        var readings = 0
        var unknown = 0
        var lowest = Double.infinity
        var highest = -Double.infinity
        var latest: Double?
        for point in points {
            guard case let .known(value) = point.value, value.isFinite else {
                unknown += 1
                continue
            }
            sum += value
            readings += 1
            lowest = min(lowest, value)
            highest = max(highest, value)
            latest = value
        }
        self.init(
            start: start,
            mean: readings > 0 ? sum / Double(readings) : nil,
            lowest: readings > 0 ? lowest : nil,
            highest: readings > 0 ? highest : nil,
            latest: latest,
            readings: readings,
            unknown: unknown
        )
    }

    /// Whether a gap overlaps the minute.
    func overlaps(_ gaps: [RecordedGap]) -> Bool {
        gaps.overlap(start: start, seconds: 60)
    }

    /// Minutes as their coarse buckets count them: a quiet minute that a gap of its source overlaps is left out, as
    /// missing, just as it reads as unknown at minute resolution.
    static func droppingQuietUnderGaps(_ rows: [MinuteRow], gaps: [RecordedGap]) -> [MinuteRow] {
        guard !gaps.isEmpty else { return rows }
        return rows.filter { !($0.isQuiet && $0.overlaps(gaps)) }
    }

    /// What a chart shows for the minute. A quiet minute that a gap of its source overlaps is unknown: the gap arrived
    /// after the minute was judged quiet.
    func content(overlapsGap: Bool) -> HistoryBucket.Content {
        if readings > 0, let mean, let lowest, let highest, let latest {
            let coverage = Double(readings) / Double(count)
            return .summary(BucketSummary(
                average: mean,
                minimum: lowest,
                maximum: highest,
                last: latest,
                coverage: coverage
            ))
        }
        return isQuiet && !overlapsGap ? .noReadDue : .unknown(.notReported)
    }
}

extension [RecordedGap] {
    /// A gap touching only the start or end leaves this bucket alone.
    func overlap(start: Int64, seconds: Int64) -> Bool {
        let from = Date(timeIntervalSince1970: TimeInterval(start))
        let end = from.addingTimeInterval(TimeInterval(seconds))
        return contains { $0.from < end && $0.to > from }
    }
}

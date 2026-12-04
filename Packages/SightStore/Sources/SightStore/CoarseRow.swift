// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// One metric's minutes in one fifteen-minute or hourly bucket.
struct CoarseRow: Sendable, Equatable {
    /// The bucket's start, in Unix seconds.
    let start: Int64
    /// The mean of the minutes' means.
    var mean: Double?
    var lowest: Double?
    var highest: Double?
    /// The last known reading of the latest minute that had one.
    var latest: Double?
    /// Minutes with a known reading.
    var minutes: Int
    /// Minutes read with no known reading.
    var unknownMinutes: Int
    /// Minutes in which no read was due.
    var quietMinutes: Int

    /// Combines minutes into buckets of a length in seconds. Each minute counts once, whatever number of readings it
    /// had, so a minute read every second does not outweigh one read every minute.
    static func combine(_ rows: [MinuteRow], every seconds: Int64) -> [CoarseRow] {
        let buckets = Dictionary(grouping: rows) { floorDivide($0.start, seconds) * seconds }
        return buckets.keys.sorted().map { start in
            combine(buckets[start, default: []].sorted { $0.start < $1.start }, at: start)
        }
    }

    private static func combine(_ rows: [MinuteRow], at start: Int64) -> CoarseRow {
        let known = rows.filter { $0.readings > 0 }
        let means = known.compactMap(\.mean)
        return CoarseRow(
            start: start,
            mean: means.isEmpty ? nil : means.reduce(0, +) / Double(means.count),
            lowest: known.compactMap(\.lowest).min(),
            highest: known.compactMap(\.highest).max(),
            latest: known.last?.latest,
            minutes: known.count,
            unknownMinutes: rows.count(where: { $0.readings == 0 && $0.unknown > 0 }),
            quietMinutes: rows.count(where: \.isQuiet)
        )
    }

    /// What a chart shows for the bucket. Coverage leaves out the minutes in which no read was due; a bucket whose
    /// every minute was quiet is itself quiet.
    func content(bucketMinutes: Int) -> HistoryBucket.Content {
        if minutes > 0, let mean, let lowest, let highest, let latest {
            let coverage = Double(minutes) / Double(max(minutes, bucketMinutes - quietMinutes))
            return .summary(BucketSummary(
                average: mean,
                minimum: lowest,
                maximum: highest,
                last: latest,
                coverage: coverage
            ))
        }
        return quietMinutes >= bucketMinutes ? .noReadDue : .unknown(.notReported)
    }
}

/// Division that rounds toward negative infinity, so times before 1970 fall in the right bucket too.
func floorDivide(_ value: Int64, _ divisor: Int64) -> Int64 {
    let quotient = value / divisor
    return value % divisor < 0 ? quotient - 1 : quotient
}

// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How long each bucket of recorded history is.
///
/// Buckets start on whole minutes, quarter hours and hours of UTC time, counted from the Unix epoch.
public enum HistoryResolution: String, Sendable, Codable, Hashable, CaseIterable {
    /// One bucket a minute: the 1 h and 24 h ranges.
    case minute
    /// One bucket every fifteen minutes: the 7 d and 30 d ranges.
    case quarterHour
    /// One bucket an hour: anything older than a month.
    case hour

    /// The length of a bucket, in seconds.
    public var seconds: Int64 {
        switch self {
        case .minute: 60
        case .quarterHour: 900
        case .hour: 3600
        }
    }

    /// The length of a bucket.
    public var interval: TimeInterval {
        TimeInterval(seconds)
    }

    /// How many minutes a bucket holds.
    public var minutes: Int {
        Int(seconds / 60)
    }

    /// The start of the bucket a date falls in.
    public func bucketStart(containing date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / interval).rounded(.down) * interval)
    }

    /// The start of the first bucket that begins at or after a date.
    public func bucketStart(atOrAfter date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / interval).rounded(.up) * interval)
    }

    /// The buckets that cover a range, from the one that holds its start to the one that holds the instant before its
    /// end. Empty for an empty range.
    public func bucketStarts(covering range: DateInterval) -> [Date] {
        let first = bucketStart(containing: range.start)
        let end = bucketStart(atOrAfter: range.end)
        let count = Int(((end.timeIntervalSince1970 - first.timeIntervalSince1970) / interval).rounded())
        return (0 ..< max(0, count)).map { first.addingTimeInterval(Double($0) * interval) }
    }
}

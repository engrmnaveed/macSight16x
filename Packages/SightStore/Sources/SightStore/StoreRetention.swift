// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How long each tier of vitals history is kept (NFR-5). Every value is cut to its bounds, so the chart ranges keep
/// working: the minute tier serves the 24 h range, the fifteen-minute tier the 30 d range.
public struct StoreRetention: Sendable, Equatable {
    /// One-minute buckets for 48 hours, fifteen-minute buckets for 31 days, hourly buckets for a year.
    public static let standard = StoreRetention(
        minutes: minuteRecord.time,
        quarterHours: quarterHourRecord.time,
        hours: hourRecord.time
    )

    /// What each tier is, as the one list of times has it.
    static let minuteRecord = KeptRecord.vitalsMinutes
    static let quarterHourRecord = KeptRecord.vitalsQuarterHours
    static let hourRecord = KeptRecord.vitalsHours

    /// How long the minute tier may be kept: at least a day and an hour, at most a week.
    public static let minuteBounds: ClosedRange<Duration> = .seconds(25 * 3600) ... .seconds(7 * 86400)

    /// How long the fifteen-minute tier may be kept: at least eight days, at most a year and a day.
    public static let quarterHourBounds: ClosedRange<Duration> = .seconds(8 * 86400) ... .seconds(366 * 86400)

    /// How long the hourly tier may be kept: at most five years, and never less than the fifteen-minute tier.
    public static let longestHours: Duration = .seconds(1827 * 86400)

    /// How long one-minute buckets are kept.
    public let minutes: Duration

    /// How long fifteen-minute buckets are kept.
    public let quarterHours: Duration

    /// How long hourly buckets and gaps are kept.
    public let hours: Duration

    /// Makes a retention, each value cut to its bounds.
    public init(minutes: Duration, quarterHours: Duration, hours: Duration) {
        self.minutes = min(max(minutes, Self.minuteBounds.lowerBound), Self.minuteBounds.upperBound)
        let quarters = min(max(quarterHours, Self.quarterHourBounds.lowerBound), Self.quarterHourBounds.upperBound)
        self.quarterHours = quarters
        self.hours = min(max(hours, quarters), Self.longestHours)
    }

    var minuteSeconds: Int64 {
        minutes.components.seconds
    }

    var quarterHourSeconds: Int64 {
        quarterHours.components.seconds
    }

    var hourSeconds: Int64 {
        hours.components.seconds
    }
}

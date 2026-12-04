// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// What one source gave in one pull.
struct SourceFetch: Sendable {
    let source: MetricSourceID
    /// The longest time between two of its reads that is not a miss: its slowest interval.
    let slowestInterval: TimeInterval
    /// Each metric's points from the start of the pull's window, oldest first.
    let points: [MetricID: [MetricPoint]]
    /// Its gaps in the last hour.
    let gaps: [ObservationGap]
}

/// The minutes one pull writes.
struct IntakeWindow: Sendable, Equatable {
    /// The first minute to write.
    let start: Int64
    /// Minutes before this were written by the previous pull, and are written again only if they gained readings.
    let lookBackEnd: Int64
    /// The first minute that has not closed yet.
    let end: Int64
}

/// A minute of one metric.
struct SeriesMinute: Sendable, Equatable {
    let metric: MetricID
    let source: MetricSourceID
    let row: MinuteRow
}

/// A gap of one source.
struct SourceGap: Sendable, Equatable {
    let source: MetricSourceID
    let gap: ObservationGap
}

/// Everything one pull writes, in one transaction.
struct PullBatch: Sendable, Equatable {
    /// Minutes with readings, written over what was there.
    var minutes: [SeriesMinute] = []
    /// Minutes in which no read was due, written only where there is nothing.
    var quiet: [SeriesMinute] = []
    var gaps: [SourceGap] = []
}

/// What the intake remembers between pulls of one launch.
struct IntakeMemory: Sendable, Equatable {
    /// Each metric's newest point seen.
    var lastPoint: [MetricID: Date] = [:]
    /// How many readings were written for each metric's last closed minute, to rewrite it only if more arrive.
    var written: [MetricID: [Int64: Int]] = [:]
    /// The metrics seen from each source in the last hour, with when each was last seen.
    var seen: [MetricSourceID: [MetricID: Date]] = [:]
}

/// The start of the minute a date falls in, in Unix seconds.
func minuteStart(_ date: Date) -> Int64 {
    floorDivide(Int64(date.timeIntervalSince1970.rounded(.down)), 60) * 60
}

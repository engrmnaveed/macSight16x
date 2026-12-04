// SPDX-License-Identifier: Apache-2.0

/// What the known readings of one metric in one bucket of history come to.
///
/// Gauges, rates and shares read `average`, with `minimum` and `maximum` as the band. Counters read `last`. States
/// read `maximum` (the worst state in the bucket) and `last`.
public struct BucketSummary: Sendable, Codable, Equatable {
    /// The mean of the known readings. Over fifteen minutes or an hour, the mean of each minute's mean.
    public let average: Double

    /// The lowest known reading.
    public let minimum: Double

    /// The highest known reading.
    public let maximum: Double

    /// The last known reading.
    public let last: Double

    /// The share of the bucket that has a known reading, from just above 0 to 1. A minute counts its readings; a
    /// longer bucket counts its minutes and leaves out the minutes in which no read was due.
    public let coverage: Double

    /// Makes a summary.
    public init(average: Double, minimum: Double, maximum: Double, last: Double, coverage: Double) {
        self.average = average
        self.minimum = minimum
        self.maximum = maximum
        self.last = last
        self.coverage = coverage
    }
}

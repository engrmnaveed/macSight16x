// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which figures are believed, and what the source makes of them. Pure: no system call, no clock.
///
/// The keys are not documented, so a figure no fan can have means that a key now says something else. It is dropped,
/// not cut to fit (docs/engineering/vitals/fans.md §3).
enum FanFigures {
    /// The fastest a fan is believed to turn, in revolutions per minute.
    static let fastest: Double = 10000

    /// A speed as given, or `nil` when no fan can have it. A fan that has stopped has a speed of zero.
    static func speed(_ value: Double) -> Double? {
        (0 ... fastest).contains(value) ? value : nil
    }

    /// A fan's limits. One that is missing, or that cannot be one, is unknown: zero is no limit. Both are when the
    /// minimum is above the maximum, since nothing says which is wrong.
    static func limits(ofFan index: Int, minimum: Double?, maximum: Double?) -> FanFacts.Fan {
        func limit(_ value: Double?) -> Double? {
            value.flatMap(speed).flatMap { $0 > 0 ? $0 : nil }
        }
        let lowest = limit(minimum)
        let highest = limit(maximum)
        let isInOrder = lowest ?? 0 <= highest ?? .infinity
        func observed(_ value: Double?) -> Observed<Double> {
            value.flatMap { isInOrder ? .known($0) : nil } ?? .unknown(.notReported)
        }
        return FanFacts.Fan(index: index, minimum: observed(lowest), maximum: observed(highest))
    }

    /// The readings of one read: one for each fan, unknown for one that gave no speed.
    static func readings(from speeds: [Double?]) -> MetricReadings {
        var readings: MetricReadings = [:]
        for (index, speed) in speeds.enumerated() {
            let metric = MetricID(FanMetric.speed, instance: .index(index))
            readings[metric] = speed.map { .known($0) } ?? .unknown(.notReported)
        }
        return readings
    }
}

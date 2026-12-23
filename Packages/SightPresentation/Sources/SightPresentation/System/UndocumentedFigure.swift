// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// How long a figure from an interface macOS does not document is waited for, and when it is given up
/// (`docs/decisions.md` #42: what shows it hides when its source breaks).
///
/// A source says at once what it cannot read when it first looks. What it cannot say is that a figure it did find has
/// stopped coming, or comes with a value that cannot be right. So a figure with no value now is judged here by how long
/// it is since someone began to look, or since its last figure that can be right, whichever is later:
///
/// - **For 31 seconds it is on its way**, and is not read yet. Some of these sources are read only while someone looks,
///   so when they do there is nothing yet, or only what was read before they looked away. Nothing has failed.
/// - **Then there is no reading.**
/// - **After a minute it is unavailable**, so its row or its panel hides. It is available again with the next figure
///   that can be right.
///
/// A value that cannot be right is shown as one, no valid reading, until that minute is over.
enum UndocumentedFigure {
    /// How long a figure is on its way: six reads of the slowest of these sources, and a second.
    static let wait: TimeInterval = 31

    /// How long a figure is waited for on screen before it is given up.
    static let patience: TimeInterval = 60

    /// A metric as its panel takes it now. `watchedSince` is since when its source has been watched, or `nil` while it
    /// is not, as in the moment before the source is told: the look begins now, then. The metric's points must reach
    /// back `patience`, or to there.
    static func judged(_ metric: VitalMetric, watchedSince: Date?, at now: Date) -> VitalMetric {
        guard metric.availability == .available else { return metric }
        let watched = watchedSince.map { now.timeIntervalSince($0) } ?? 0
        if watched >= patience, known(metric, within: patience, at: now).isEmpty {
            return VitalMetric(unit: metric.unit, availability: .unavailable(nil), series: .empty)
        }
        let isOnItsWay = watched < wait || !known(metric, within: wait, at: now).isEmpty
        switch metric.state(at: now) {
        case .noReading where isOnItsWay:
            return VitalMetric(unit: metric.unit, availability: .available, series: .empty)
        case .notReadYet where !isOnItsWay:
            // The source has given nothing at all, not even a failed read.
            let nothing = VitalPoint(time: now, reading: .unknown(.notReported))
            let series = VitalSeries(readInterval: metric.series.readInterval, points: [nothing])
            return VitalMetric(unit: metric.unit, availability: .available, series: series)
        case .notReadYet, .noReading, .unavailable, .value:
            return metric
        }
    }

    /// A metric's points by now, no older than an age, whose value is known and can be right in its unit, oldest first.
    static func known(_ metric: VitalMetric, within age: TimeInterval, at now: Date) -> [(time: Date, value: Double)] {
        metric.series.points.compactMap { point in
            guard point.time <= now, now.timeIntervalSince(point.time) < age,
                  case let .known(reading) = point.reading, let value = metric.unit.value(of: reading)
            else { return nil }
            return (point.time, value)
        }
    }
}

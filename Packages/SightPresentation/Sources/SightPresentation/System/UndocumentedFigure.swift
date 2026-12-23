// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// How long a figure from an interface macOS does not document is waited for, and when it is given up
/// (`docs/decisions.md` #42: what shows it hides when its source breaks).
///
/// A source says at once what it cannot read when it first looks. What it cannot say is that a figure it did find has
/// stopped coming, or comes with a value that cannot be right. Both are judged here alike: watched for a minute
/// without one figure that can be right, it is unavailable, so its row or its panel hides; it is available again with
/// the next one that can. In the minute before, it says what it says of any other figure: not read yet, no reading, or
/// no valid reading.
enum UndocumentedFigure {
    /// How long a figure is waited for on screen.
    static let patience: TimeInterval = 60

    /// A metric as its panel takes it now: unavailable, with nothing in it, once it is given up, and otherwise as it
    /// was read. `watchedSince` is since when its source has been watched, or `nil` while it is not, when nothing is
    /// waited for; the metric's points must reach back `patience`, or to there.
    static func judged(_ metric: VitalMetric, watchedSince: Date?, at now: Date) -> VitalMetric {
        guard metric.availability == .available, let watchedSince,
              now.timeIntervalSince(watchedSince) >= patience,
              known(metric, within: patience, at: now).isEmpty
        else { return metric }
        return VitalMetric(unit: metric.unit, availability: .unavailable(nil), series: .empty)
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

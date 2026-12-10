// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI

/// Times, formatters and series shared by the vitals tests. Values are the copy guide's sample vitals (§8).
enum VitalsFixture {
    /// The sample day's "now", 10:02 (copy guide §8). Only differences between times matter to the strip.
    static let now = Date(timeIntervalSince1970: 1_796_205_720)

    /// The minute a sparkline in the strip shows.
    static let window = DateInterval(start: now.addingTimeInterval(-60), end: now)

    /// US English, the base localization, in a fixed time zone.
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "UTC") ?? .gmt
    )

    /// A time `seconds` after the window's start (negative: before it).
    static func at(_ seconds: TimeInterval) -> Date {
        window.start.addingTimeInterval(seconds)
    }

    /// A known reading at `seconds` into the window.
    static func point(_ seconds: TimeInterval, _ value: Double) -> VitalPoint {
        VitalPoint(time: at(seconds), reading: .known(value))
    }

    /// An unknown reading at `seconds` into the window.
    static func unknown(_ seconds: TimeInterval, _ reason: UnknownReason = .notReported) -> VitalPoint {
        VitalPoint(time: at(seconds), reading: .unknown(reason))
    }

    /// A gap from `from` to `to` seconds into the window.
    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason = .sourceFailed) -> ObservationGap {
        ObservationGap(from: at(from), to: at(to), reason: reason)!
    }

    /// One reading a second across the whole window, all of the same value.
    static func flat(_ value: Double) -> VitalSeries {
        VitalSeries(readInterval: 1, points: (0 ... 60).map { point(TimeInterval($0), value) })
    }

    /// One reading a second, moving in a straight line from `start` to `end` across the window.
    static func ramp(from start: Double, to end: Double) -> VitalSeries {
        VitalSeries(
            readInterval: 1,
            points: (0 ... 60).map { point(TimeInterval($0), start + (end - start) * Double($0) / 60) }
        )
    }

    /// A metric that can be read, with a series.
    static func metric(_ unit: VitalUnit, _ series: VitalSeries) -> VitalMetric {
        VitalMetric(unit: unit, availability: .available, series: series)
    }
}

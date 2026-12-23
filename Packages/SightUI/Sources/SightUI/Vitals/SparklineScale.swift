// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The value a sparkline draws at its top. The bottom is always zero, so a line's height is honest about size.
public struct SparklineScale: Sendable, Hashable {
    /// The smallest top a rate's sparkline uses, in bytes per second (100 KB/s). Below it, idle traffic stays
    /// near the bottom instead of a few hundred bytes filling the whole height.
    public static let rateFloor: Double = 100_000

    /// The smallest top of a temperature's chart, in degrees Celsius. The frames draw 58 °C a little above the middle
    /// (B16), as on a scale of 100, and a cool Mac's few degrees up and down do not fill the height.
    public static let temperatureFloor: Double = 100

    /// The smallest top of a fan's chart, in revolutions per minute.
    public static let fanFloor: Double = 1000

    /// A share from 0 to 1 on a fixed scale: 0 percent at the bottom, 100 percent at the top. Small changes stay
    /// small.
    public static let fraction = SparklineScale(top: 1)

    /// The value drawn at the top. Larger values are drawn at the top.
    public let top: Double

    /// Makes a scale with the given top. A top that is not positive and finite becomes 1.
    public init(top: Double) {
        self.top = top.isFinite && top > 0 ? top : 1
    }

    /// The scale that metrics of one unit share in a window: fixed for a fraction; from zero to the highest point of
    /// their lines in the window, and at least the unit's floor (`rateFloor` for rates and sizes), for the others.
    /// Metrics drawn together share one scale so their lines compare, as received and sent do in the network tile. The
    /// unit is the first metric's.
    public static func shared(by metrics: [VitalMetric], in window: DateInterval) -> SparklineScale {
        let unit = metrics.first?.unit ?? .fraction
        guard unit != .fraction else { return .fraction }
        return SparklineScale(top: floored(peak(of: metrics, in: window), unit))
    }

    /// The least share of a chart's height left above the highest point of its lines, so a peak never touches the
    /// top (A7b: a 9.8 GB peak under a top of 12).
    static let chartHeadroom = 0.1

    /// The round numbers a chart's top is chosen from, each times a power of ten.
    static let chartSteps: [Double] = [1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8]

    /// The scale a chart's series share in a window (A7): fixed for a fraction; for other units `chartTop(peak:unit:)`
    /// of the highest point of their lines, so the top reads as a round number ("12" with "GB", "5.0 MB/s").
    public static func chart(by metrics: [VitalMetric], in window: DateInterval) -> SparklineScale {
        let unit = metrics.first?.unit ?? .fraction
        guard unit != .fraction else { return .fraction }
        return SparklineScale(top: chartTop(peak: peak(of: metrics, in: window), unit: unit))
    }

    /// The top of a chart that is not a share: the smallest of `chartSteps` times a power of ten, in the unit it is
    /// written in, that leaves at least `chartHeadroom` of the height above the peak, and never below the unit's
    /// floor, as the sparklines keep.
    static func chartTop(peak: Double, unit: VitalUnit) -> Double {
        let room = peak.isFinite && peak > 0 ? peak / (1 - chartHeadroom) : 0
        return roundedUp(floored(room, unit), base: base(of: unit))
    }

    /// Rounds a positive value up to one of `chartSteps` times a power of ten, counted in the largest unit of `base`
    /// (1000 or 1024) that leaves it at least 1; with no base, in plain numbers. A value that is not positive and
    /// finite gives 1.
    ///
    /// A value that rounds up to 1,000 of a unit becomes 1 of the next, as the formatter writes it: in units of
    /// 1,024, 1,000 MB is written "1.0 GB", so the top is a whole gigabyte, the amount its label names.
    static func roundedUp(_ value: Double, base: Double?) -> Double {
        guard value.isFinite, value > 0 else { return 1 }
        var unit = 1.0
        if let base {
            while value / unit >= 1000, (value / unit).isFinite {
                unit *= base
            }
        }
        let scaled = value / unit
        let magnitude = pow(10, log10(scaled).rounded(.down))
        // A hair of tolerance, so a value already round is not pushed to the next step by rounding error.
        let step = (chartSteps + [10]).first { $0 * magnitude >= scaled * (1 - 1e-12) } ?? 10
        if let base, step * magnitude >= 1000 {
            return unit * base
        }
        return step * magnitude * unit
    }

    /// The highest point of the metrics' lines in a window, or 0 with none.
    private static func peak(of metrics: [VitalMetric], in window: DateInterval) -> Double {
        metrics.flatMap { $0.lines(in: window).joined() }.map(\.value).max() ?? 0
    }

    /// A peak raised to its unit's floor: `rateFloor` for sizes and rates, one thread for a load average, one watt for
    /// a power, `temperatureFloor` for a temperature, `fanFloor` for a fan's speed.
    private static func floored(_ peak: Double, _ unit: VitalUnit) -> Double {
        switch unit {
        case .fraction: 1
        case .bytesPerSecond, .bytes, .memoryBytes: max(peak, rateFloor)
        case .load, .watts: max(peak, 1)
        case .celsius: max(peak, temperatureFloor)
        case .revolutions: max(peak, fanFloor)
        }
    }

    /// The step between a unit's units as it is written: decimal sizes 1000, memory 1024, plain numbers none.
    private static func base(of unit: VitalUnit) -> Double? {
        switch unit {
        case .bytesPerSecond, .bytes: 1000
        case .memoryBytes: 1024
        case .fraction, .load, .celsius, .revolutions, .watts: nil
        }
    }

    /// Where a value sits, from 0 at the bottom to 1 at the top. Values past the top are drawn at the top.
    public func position(of value: Double) -> Double {
        min(max(value / top, 0), 1)
    }
}

/// Which way a metric moved over a sparkline's window, as the sparkline shows it.
///
/// One rule, so VoiceOver says what the line shows: the mean height of the line's points in its last third against
/// those in its first third, on the sparkline's own scale. The line's points are its readings in the window, where
/// it crosses the left edge, and the newest value held at now (`VitalSeries.lines(in:as:)`), so a source read
/// every 30 seconds has a trend. A change of `threshold` (a tenth of the height) or more is rising or falling; less
/// is steady. With no point in either third there is no trend yet.
public enum VitalTrend: Sendable, Hashable, CaseIterable {
    /// Up by a tenth of the sparkline's height or more.
    case rising
    /// Down by a tenth of the sparkline's height or more.
    case falling
    /// Moved less than a tenth of the sparkline's height.
    case steady
    /// Too few readings to say.
    case notEnoughReadings

    /// The change in height, as a share of the sparkline's height, that counts as rising or falling.
    public static let threshold = 0.1

    /// The trend of a metric's line in a window, on a scale.
    public init(metric: VitalMetric, in window: DateInterval, scale: SparklineScale) {
        let third = window.duration / 3
        let readings = Array(metric.lines(in: window).joined())
        let first = readings.filter { $0.time < window.start.addingTimeInterval(third) }
        let last = readings.filter { $0.time >= window.end.addingTimeInterval(-third) }
        guard third > 0, !first.isEmpty, !last.isEmpty else {
            self = .notEnoughReadings
            return
        }
        let change = Self.meanPosition(last, scale) - Self.meanPosition(first, scale)
        // A hair of tolerance, so a change of exactly a tenth is not lost to rounding.
        let tolerance = 1e-9
        if change >= Self.threshold - tolerance {
            self = .rising
        } else if change <= -Self.threshold + tolerance {
            self = .falling
        } else {
            self = .steady
        }
    }

    private static func meanPosition(_ readings: [VitalSeries.Reading], _ scale: SparklineScale) -> Double {
        readings.map { scale.position(of: $0.value) }.reduce(0, +) / Double(readings.count)
    }
}

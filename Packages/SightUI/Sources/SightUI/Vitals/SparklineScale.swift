// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The value a sparkline draws at its top. The bottom is always zero, so a line's height is honest about size.
public struct SparklineScale: Sendable, Hashable {
    /// The smallest top a rate's sparkline uses, in bytes per second (100 KB/s). Below it, idle traffic stays
    /// near the bottom instead of a few hundred bytes filling the whole height.
    public static let rateFloor: Double = 100_000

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
    /// their lines in the window, and at least `rateFloor`, for rates and sizes. Metrics drawn together share one
    /// scale so their lines compare, as received and sent do in the network tile. The unit is the first metric's.
    public static func shared(by metrics: [VitalMetric], in window: DateInterval) -> SparklineScale {
        switch metrics.first?.unit ?? .fraction {
        case .fraction:
            return .fraction
        case .bytesPerSecond, .bytes:
            let peak = metrics.flatMap { $0.lines(in: window).joined() }.map(\.value).max() ?? 0
            return SparklineScale(top: max(peak, rateFloor))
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

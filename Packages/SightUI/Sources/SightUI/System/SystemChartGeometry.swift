// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// The lines a System chart draws, worked out from a metric's series: pure, so a test can check what is drawn
/// without drawing it.
///
/// The rules are the sparklines' (`VitalSeries.lines(in:as:)`, views.md §2): a line breaks at a gap or a reading that
/// gave nothing, nothing is drawn where nothing was read, nothing is dated after now, and an unknown is a gap, never a
/// zero. On top of them, for a chart over a longer range:
///
/// - **Two readings at one time are one.** At 24 hours and longer a series can hold a bucket's value and the newest
///   reading held to now, both dated at the newest reading (M1-13's review). Drawn as they are, they would join by a
///   vertical stroke between the bucket's mean and the reading. The later one stands, so there is no vertical stroke
///   and no segment of no length, and nothing divides by a span of zero.
/// - **Readings are thinned for the pixels there are** (`ChartDecimation`), so a month of readings in a chart a few
///   hundred points wide is a few hundred points, and a line never joins across a break.
enum SystemChartGeometry {
    /// The polylines of a metric over a window on a scale, in a rectangle of a size with its origin at the top left,
    /// thinned to `columns` pixel columns. Oldest first; each has at least one point. A window or size with nothing
    /// in it gives no line.
    static func lines(
        of metric: VitalMetric,
        in window: DateInterval,
        scale: SparklineScale,
        size: CGSize,
        columns: Int
    ) -> [[CGPoint]] {
        guard window.duration > 0, size.width > 0, size.height > 0,
              size.width.isFinite, size.height.isFinite else { return [] }
        return readings(of: metric, in: window, columns: columns).map { line in
            line.map { reading in
                CGPoint(
                    x: min(max(reading.time.timeIntervalSince(window.start) / window.duration, 0), 1) * size.width,
                    y: (1 - scale.position(of: reading.value)) * size.height
                )
            }
        }
    }

    /// The readings a chart draws, before they are laid out: each line of the metric over the window with the
    /// readings that share a time made one, thinned to `columns` pixel columns. A window with nothing in it gives
    /// none.
    static func readings(of metric: VitalMetric, in window: DateInterval, columns: Int) -> [[VitalSeries.Reading]] {
        ChartDecimation.decimate(runs(of: metric, in: window), in: window, columns: columns)
    }

    /// The same runs for drawing, peak coverage and speech. Thinning preserves each run's high.
    static func runs(of metric: VitalMetric, in window: DateInterval) -> [[VitalSeries.Reading]] {
        guard window.duration > 0 else { return [] }
        return metric.lines(in: window).map(collapsed)
    }

    /// A line with the readings that share a time made one: the later stands.
    static func collapsed(_ line: [VitalSeries.Reading]) -> [VitalSeries.Reading] {
        var kept: [VitalSeries.Reading] = []
        kept.reserveCapacity(line.count)
        for reading in line {
            if let last = kept.last, last.time == reading.time {
                kept[kept.count - 1] = reading
            } else {
                kept.append(reading)
            }
        }
        return kept
    }

    /// The pixel columns of a chart `width` points wide on a display of a scale: one for each device pixel, at least
    /// one. A width or scale that is not a positive, finite number gives one.
    static func columns(width: CGFloat, displayScale: CGFloat) -> Int {
        let pixels = (width * displayScale).rounded(.up)
        guard pixels.isFinite, pixels >= 1 else { return 1 }
        return pixels >= Double(Int32.max) ? Int(Int32.max) : Int(pixels)
    }
}

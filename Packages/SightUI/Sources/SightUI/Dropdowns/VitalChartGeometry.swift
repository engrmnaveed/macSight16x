// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SwiftUI

/// The lines a dropdown's chart strokes: each series' lines in its window (`VitalMetric.lines(in:)`, views.md §2),
/// thinned to the plot's pixel columns as System's charts thin theirs (`ChartDecimation`, §8.5), then laid out as a
/// sparkline lays out its points.
///
/// **What each pixel column keeps.** A column is one device pixel of the plot's width: the width in points times the
/// display's scale, rounded up (`SystemChartGeometry.columns`), 580 for the dropdowns' 290 pt plot at 2×. For each line
/// and each column, at most four readings, in time order and each once: the first and the last in the column, the
/// lowest and the highest; where readings tie for the lowest or the highest, the first of them. So a peak, a dip, the
/// newest point and the value held to now are all drawn, and a line through those stays within a pixel of one through
/// every reading: not the same pixels (on a noisy line some 5 to 7 percent of the stroke's pixels are covered
/// differently), but no pixel half covered or more in one stroke is more than a pixel from such a pixel in the other.
/// Lines are thinned one by one, so a break stays a break and a lone reading stays a dot. Thinning only leaves readings
/// out: it never draws a value that was not in the line.
enum VitalChartGeometry {
    /// Each line cut to at most its first, lowest, highest and last reading in each of `columns` columns.
    static func thinned(
        _ lines: [[VitalSeries.Reading]],
        in window: DateInterval,
        columns: Int
    ) -> [[VitalSeries.Reading]] {
        ChartDecimation.decimate(lines, in: window, columns: columns)
    }

    /// The readings laid out in a rectangle of a size with its origin at the top left, as a sparkline lays out its own
    /// (`SparklineGeometry`): time across the window, the scale from the bottom up. A window or size with nothing in it
    /// gives no line.
    static func points(
        _ lines: [[VitalSeries.Reading]],
        in window: DateInterval,
        scale: SparklineScale,
        size: CGSize
    ) -> [[CGPoint]] {
        guard window.duration > 0, size.width > 0, size.height > 0 else { return [] }
        return lines.map { line in
            line.map { reading in
                CGPoint(
                    x: reading.time.timeIntervalSince(window.start) / window.duration * size.width,
                    y: (1 - scale.position(of: reading.value)) * size.height
                )
            }
        }
    }
}

/// One series' lines in a dropdown's chart, thinned to the pixel columns of the rectangle it is drawn in before they
/// are stroked. A stroke may reach past the rectangle by half its width, as the frame's does.
struct VitalChartShape: Shape {
    let lines: [[VitalSeries.Reading]]
    let window: DateInterval
    let scale: SparklineScale
    /// The display's scale, which sets how many pixel columns the rectangle has.
    let pixelsPerPoint: CGFloat

    func path(in rect: CGRect) -> Path {
        let columns = SystemChartGeometry.columns(width: rect.width, displayScale: pixelsPerPoint)
        let thinned = VitalChartGeometry.thinned(lines, in: window, columns: columns)
        let points = VitalChartGeometry.points(thinned, in: window, scale: scale, size: rect.size)
        return Sparkline.path(SparklineGeometry(lines: points)).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

extension SparklineGeometry {
    /// Lines already laid out, for a chart that thins its readings before it lays them out.
    init(lines: [[CGPoint]]) {
        self.lines = lines
    }
}

// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// The lines a sparkline draws: one polyline per run of readings, in a rectangle's coordinates.
///
/// Time runs left to right across a window that ends now; the scale runs bottom to top. The lines are the metric's
/// (`VitalMetric.lines(in:)`): broken wherever the series has a gap or an unknown reading, cut at the window's left
/// edge, and held flat to now while the newest reading is recent. Nothing is drawn where there is no data: no
/// baseline, no zero. A run of one reading is a line of one point, drawn as a dot.
public struct SparklineGeometry: Sendable, Hashable {
    /// The polylines, oldest first, each with at least one point.
    public let lines: [[CGPoint]]

    /// Lays out a metric's line in a window on a scale, in a rectangle of the given size with its origin at the top
    /// left.
    public init(metric: VitalMetric, window: DateInterval, scale: SparklineScale, size: CGSize) {
        guard window.duration > 0, size.width > 0, size.height > 0 else {
            lines = []
            return
        }
        lines = metric.lines(in: window).map { line in
            line.map { reading in
                CGPoint(
                    x: reading.time.timeIntervalSince(window.start) / window.duration * size.width,
                    y: (1 - scale.position(of: reading.value)) * size.height
                )
            }
        }
    }
}

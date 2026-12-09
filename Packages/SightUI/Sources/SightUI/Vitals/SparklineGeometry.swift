// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// The lines a sparkline draws: one polyline per run of readings, in a rectangle's coordinates.
///
/// Time runs left to right across the window; the scale runs bottom to top. A line breaks wherever the series has
/// a gap or an unknown reading, and nothing is drawn where there is no data: no baseline, no zero. A segment that
/// crosses the window's edge is cut at the edge. A run of one reading is a line of one point, drawn as a dot.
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
        let place = { (time: Date, value: Double) -> CGPoint in
            CGPoint(
                x: time.timeIntervalSince(window.start) / window.duration * size.width,
                y: (1 - scale.position(of: value)) * size.height
            )
        }
        lines = metric.series.runs(as: metric.unit).compactMap { run in
            let line = Self.clip(run, to: window).map { place($0.time, $0.value) }
            return line.isEmpty ? nil : line
        }
    }

    /// The part of a run inside a window, with a reading added where a segment crosses either edge.
    static func clip(_ run: [VitalSeries.Reading], to window: DateInterval) -> [VitalSeries.Reading] {
        var kept: [VitalSeries.Reading] = []
        for (index, reading) in run.enumerated() {
            if reading.time < window.start {
                if index + 1 < run.count, run[index + 1].time > window.start {
                    kept.append(interpolate(reading, run[index + 1], at: window.start))
                }
                continue
            }
            if reading.time > window.end {
                if index > 0, run[index - 1].time < window.end {
                    kept.append(interpolate(run[index - 1], reading, at: window.end))
                }
                break
            }
            kept.append(reading)
        }
        return kept
    }

    /// The reading a straight line between two readings passes through at a time between them.
    private static func interpolate(
        _ earlier: VitalSeries.Reading,
        _ later: VitalSeries.Reading,
        at time: Date
    ) -> VitalSeries.Reading {
        let span = later.time.timeIntervalSince(earlier.time)
        let share = span > 0 ? time.timeIntervalSince(earlier.time) / span : 0
        return VitalSeries.Reading(time: time, value: earlier.value + (later.value - earlier.value) * share)
    }
}

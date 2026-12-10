// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Fewer points for a chart to draw, with nothing a person could see lost (M1-13 plan §3).
///
/// A line drawn across a pixel column covers, within that column, the span from its lowest to its highest reading,
/// and enters and leaves where its first and last readings are. So each line keeps, in each column, at most those four
/// readings, in time order, and the drawing looks the same at that width: the hour's 3,600 readings of a source read
/// every second become at most four per column, about 2,200 for a 550-column chart. Lines stay apart: a run of readings
/// is decimated on its own, so a break in a line is never joined, and a lone reading stays a dot.
public enum ChartDecimation {
    /// Each line cut to at most its first, lowest, highest and last reading in each column, in time order. Where
    /// readings tie for the lowest or highest, the first of them is kept. Fewer than one column counts as one.
    public static func decimate(
        _ lines: [[VitalSeries.Reading]],
        in window: DateInterval,
        columns: Int
    ) -> [[VitalSeries.Reading]] {
        let columns = max(columns, 1)
        return lines.map { decimate($0, in: window, columns: columns) }
    }

    /// A metric's lines in a window (`VitalMetric.lines(in:)`), decimated to a number of columns.
    public static func lines(of metric: VitalMetric, in window: DateInterval, columns: Int) -> [[VitalSeries.Reading]] {
        decimate(metric.lines(in: window), in: window, columns: columns)
    }

    /// The column a time falls in, from 0 at the window's start to `columns - 1` at now. A time outside the window
    /// falls in the column at its nearer edge.
    public static func column(of time: Date, in window: DateInterval, columns: Int) -> Int {
        let columns = max(columns, 1)
        guard window.duration > 0 else { return 0 }
        let share = time.timeIntervalSince(window.start) / window.duration
        guard share.isFinite else { return 0 }
        return min(max(Int((share * Double(columns)).rounded(.down)), 0), columns - 1)
    }

    /// One line, decimated: its readings are in time order, so each column's are next to one another.
    private static func decimate(
        _ line: [VitalSeries.Reading],
        in window: DateInterval,
        columns: Int
    ) -> [VitalSeries.Reading] {
        var kept: [VitalSeries.Reading] = []
        kept.reserveCapacity(min(line.count, columns * 4))
        var lastKept = -1
        var start = 0
        while start < line.count {
            let column = column(of: line[start].time, in: window, columns: columns)
            var end = start
            var lowest = start
            var highest = start
            while end + 1 < line.count, Self.column(of: line[end + 1].time, in: window, columns: columns) == column {
                end += 1
                if line[end].value < line[lowest].value {
                    lowest = end
                }
                if line[end].value > line[highest].value {
                    highest = end
                }
            }
            // In time order, each reading once.
            for index in [start, min(lowest, highest), max(lowest, highest), end] where index > lastKept {
                kept.append(line[index])
                lastKept = index
            }
            start = end + 1
        }
        return kept
    }
}

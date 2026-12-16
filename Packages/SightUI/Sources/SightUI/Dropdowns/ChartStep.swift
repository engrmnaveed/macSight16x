// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// How far a dropdown chart's "now" moves at a time (docs/engineering/views.md §6.10): a whole number of seconds no
/// wider than one pixel column of the plot, so the chart is drawn again when a column changes, not every second.
///
/// The chart's window ends at the stepped "now": the last whole step at or before now, counted from the reference date.
/// It is never after now and never a whole step behind it. At the scales displays have, a step divides a minute (12
/// seconds at 1×, 6 at 2×, 4 at 3×), so every whole minute is a step: the span's start reads the same minute as the
/// window that ends now, and a moment on a whole minute, as the samples' 10:02 is, is not moved at all.
enum ChartStep {
    /// The plot's pixel columns at a display's scale (`SystemChartGeometry.columns`): 580 at 2×.
    static func columns(displayScale: CGFloat) -> Int {
        SystemChartGeometry.columns(width: DropdownLayout.plotWidth, displayScale: displayScale)
    }

    /// The step for a span drawn across a number of columns: the whole seconds in one column, and at least one.
    static func step(span: TimeInterval, columns: Int) -> TimeInterval {
        let column = span / Double(max(columns, 1))
        guard column.isFinite, column >= 1 else { return 1 }
        return column.rounded(.down)
    }

    /// The step of a span on a display of a scale.
    static func step(span: TimeInterval, displayScale: CGFloat) -> TimeInterval {
        step(span: span, columns: columns(displayScale: displayScale))
    }

    /// The last whole step at or before now, counted in seconds from the reference date. A step that is not a
    /// positive, finite number leaves now as it is.
    static func stepped(_ now: Date, by step: TimeInterval) -> Date {
        let seconds = now.timeIntervalSinceReferenceDate
        guard step > 0, step.isFinite, seconds.isFinite else { return now }
        let stepped = (seconds / step).rounded(.down) * step
        // Never after now, whatever the arithmetic on a far date does.
        return Date(timeIntervalSinceReferenceDate: min(stepped, seconds))
    }

    /// A window of the same length that ends at its end stepped back.
    static func stepped(_ window: DateInterval, by step: TimeInterval) -> DateInterval {
        let end = stepped(window.end, by: step)
        return DateInterval(start: end.addingTimeInterval(-window.duration), end: end)
    }
}

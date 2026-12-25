// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How each day of the timeline is told while the page is shown: by hour, or not (F2, Very much; views.md §13.8).
///
/// A day of more than `ActivityHours.linesAbove` lines is told by hour, and a day can lose a line as well as gain one:
/// a connection ends, and its line joins another. So that the page does not change its form under the person reading
/// it, a day's form is chosen once: when the page is shown, or at the first line of a day that begins while it is.
public struct ActivityDayForms: Sendable, Hashable {
    /// Whether each day is told by hour, by the day's first moment.
    private var isByHour: [Date: Bool] = [:]

    /// No form is chosen yet: each day goes by the lines it has.
    public init() {}

    /// Chooses the form of each day that lines of these times stand in and that has none yet, by how many they are.
    public mutating func choose(for times: [Date], now: Date, calendar: Calendar) {
        let lines = ActivityHours.linesByDay(times, now: now, calendar: calendar)
        isByHour.merge(lines.mapValues { $0 > ActivityHours.linesAbove }) { chosen, _ in chosen }
    }

    /// Whether a day of so many lines is told by hour: as it was chosen, or by the lines where nothing was.
    func isByHour(_ day: Date, lines: Int) -> Bool {
        isByHour[day] ?? (lines > ActivityHours.linesAbove)
    }
}

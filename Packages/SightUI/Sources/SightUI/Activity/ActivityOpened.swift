// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What is open in the timeline (views.md §13.8): the lines the person opened to their addresses, and the hours of a
/// long day. To begin with no line is open, the present hour is and past hours are not, whatever is still connected:
/// that line stays in sight under a closed hour (`ActivityEntry.staysInSight`).
///
/// An hour the person neither opened nor closed goes by the clock, and it closes only when the clock's hour turns, so
/// that the lines a person is reading do not close under them. The section keeps this while it is on screen, as it
/// keeps the chip chosen.
struct ActivityOpened: Hashable {
    /// The lines that are open, by what stays while connections join them.
    private var lines: Set<ActivityLine.Identity>

    /// The hours the person opened or closed, by their first moment.
    private var hours: [Date: Bool]

    /// The hour that was the present one before this one, if the clock moved on while the timeline was shown.
    private var lastPassed: Date?

    /// Nothing opened or closed yet, or with lines open and hours open or closed to begin with.
    init(lines: Set<ActivityLine.Identity> = [], hours: [Date: Bool] = [:]) {
        self.lines = lines
        self.hours = hours
    }

    /// Whether a line is open. One with nothing to open to never is.
    func isOpen(_ line: ActivityLine) -> Bool {
        line.addresses != nil && lines.contains(line.rowID)
    }

    /// Whether all of a group's entries are drawn. A group that does not fold is always open.
    func isOpen(_ group: ActivityGroup) -> Bool {
        guard group.folds, let hour = group.hour else { return true }
        return hours[hour] ?? (group.isPresentHour || hour == lastPassed)
    }

    /// Opens a line, or closes it.
    mutating func toggle(_ line: ActivityLine) {
        if lines.remove(line.rowID) == nil {
            lines.insert(line.rowID)
        }
    }

    /// Opens an hour, or closes it.
    mutating func toggle(_ group: ActivityGroup) {
        guard let hour = group.hour else { return }
        hours[hour] = !isOpen(group)
    }

    /// Leaves the hour that was the present one open when the clock moves on to the next, so that the lines a person is
    /// reading do not close under them. Only the last such hour is: a timeline left on screen all day does not end with
    /// every hour open.
    mutating func moveOn(from hour: Date) {
        lastPassed = hour
    }
}

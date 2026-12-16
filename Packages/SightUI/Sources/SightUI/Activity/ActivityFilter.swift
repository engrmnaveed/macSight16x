// SPDX-License-Identifier: Apache-2.0

/// The chips above the timeline (B3, F2; views.md §13.8): All, New, and Held and stopped. A line belongs to a chip by
/// what makes it worth a look (`ActivityLine.Notice`), never by its words. There is no Agents chip (design-outcome,
/// P15).
public enum ActivityFilter: Sendable, Hashable, CaseIterable {
    /// Every line.
    case all
    /// Lines whose lead is "New:".
    case new
    /// Lines whose lead is "Held:" or "Stopped:".
    case heldAndStopped

    /// Whether a line with this notice belongs to the chip.
    func includes(_ notice: ActivityLine.Notice?) -> Bool {
        switch self {
        case .all: true
        case .new: notice == .new
        case .heldAndStopped: notice == .held || notice == .stopped
        }
    }

    /// The chip's word.
    var name: String {
        switch self {
        case .all: ActivityText.chipAll
        case .new: ActivityText.chipNew
        case .heldAndStopped: ActivityText.chipHeldAndStopped
        }
    }

    /// How many of the lines each chip keeps.
    static func counts(_ lines: [ActivityLine]) -> [ActivityFilter: Int] {
        counts(notices: lines.map(\.notice))
    }

    /// How many lines or rows each chip keeps, from their notices: a row at 4× belongs to a chip as a line at 1× does.
    static func counts(notices: [ActivityLine.Notice?]) -> [ActivityFilter: Int] {
        var counts: [ActivityFilter: Int] = [.all: notices.count, .new: 0, .heldAndStopped: 0]
        for notice in notices {
            for filter in [ActivityFilter.new, .heldAndStopped] where filter.includes(notice) {
                counts[filter, default: 0] += 1
            }
        }
        return counts
    }

    /// Whether the chip can be chosen: All always, the others while they keep a line (F2, Empty: "The other filters
    /// are disabled until there is something to filter").
    func isEnabled(_ counts: [ActivityFilter: Int]) -> Bool {
        self == .all || counts[self, default: 0] > 0
    }

    /// The chip in force: the one chosen, or All while the one chosen keeps no line, so a chip never shows an empty
    /// list.
    func inForce(_ counts: [ActivityFilter: Int]) -> ActivityFilter {
        isEnabled(counts) ? self : .all
    }
}

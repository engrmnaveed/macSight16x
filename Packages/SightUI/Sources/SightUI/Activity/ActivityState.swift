// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Which of F2's states the Activity section is in, chosen by a pure rule from the feed's page and the depth shown
/// (screen-spec §F; views.md §13.8).
///
/// | F2 state | When |
/// |---|---|
/// | Loading | before the feed's first page, or while lines worded at another depth are all there is |
/// | Unavailable | there is no source of connections (ruling D8), or the day's cannot be shown now, and why is said |
/// | Empty | the timeline has no line, row or gap |
/// | Very little | under All, nothing can be missing, at most `fewLines` lines or rows, all today: a closing sentence |
/// | Very much | at 1×, a day of more than 200 lines is told by hour, past hours closed (`ActivityGroups`); not at 4× |
/// | Offline | the Mac had no network path at the timeline's moment: a banner above the rest |
///
/// The states hold at 1× and at 4× alike (views.md §13.10), but Very much: the table is one list a person sorts by any
/// column, which groups by the hour would break, and B4 draws none; bounding a long table is P10's.
struct ActivityState: Equatable {
    /// What fills the section.
    enum Content: Equatable {
        /// Nothing: 16×, which a later piece builds and Activity does not offer yet. The empty content area.
        case none
        /// Skeleton rows at their final size, with the chips usable.
        case loading
        /// The Unavailable banner alone.
        case unavailable
        /// "Nothing yet.", with the chips but All disabled.
        case empty
        /// The timeline at 1×.
        case lines
        /// The table at 4× (B4).
        case table
    }

    let content: Content

    /// Whether the Offline banner is shown above the content.
    let isOffline: Bool

    /// Whether the closing sentence follows the lines (F2, Very little): only when it is true of the whole day.
    let isComplete: Bool

    /// The most lines or rows after which the closing sentence still follows (F2, Very little: "One line sits at the
    /// top"). A proposal.
    static let fewLines = 3

    /// The depths Activity draws: 1× as the timeline, 4× as the table.
    static let drawn: [Depth: Content] = [.glance: .lines, .detail: .table]

    /// The state for a page at a depth, with the chip in force.
    static func of(
        _ page: ActivityPage?,
        depth: Depth,
        filter: ActivityFilter,
        calendar: Calendar
    ) -> ActivityState {
        guard let shown = drawn[depth] else {
            return ActivityState(content: .none, isOffline: false, isComplete: false)
        }
        switch page {
        case nil:
            return ActivityState(content: .loading, isOffline: false, isComplete: false)
        case .unavailable:
            return ActivityState(content: .unavailable, isOffline: false, isComplete: false)
        case let .timeline(timeline):
            guard timeline.depth == depth else {
                return ActivityState(content: .loading, isOffline: timeline.isOffline, isComplete: false)
            }
            guard !timeline.isEmpty else {
                return ActivityState(content: .empty, isOffline: timeline.isOffline, isComplete: false)
            }
            return ActivityState(
                content: shown,
                isOffline: timeline.isOffline,
                isComplete: isComplete(timeline, filter: filter, calendar: calendar)
            )
        }
    }

    /// Whether "That's everything so far today." is true of what is shown: the whole day's list is shown (All is in
    /// force), nothing can be missing from it (`ActivityTimeline.mayHaveMissed`), and it is `fewLines` lines or rows
    /// or fewer, all of today. Never under a chip that filters, which shows only part of the day, and never beside a
    /// gap or a note, either of which says that Sight may not have seen everything.
    private static func isComplete(_ timeline: ActivityTimeline, filter: ActivityFilter, calendar: Calendar) -> Bool {
        guard filter.inForce(timeline.counts) == .all, !timeline.mayHaveMissed, timeline.gaps.isEmpty,
              timeline.notes.isEmpty
        else {
            return false
        }
        let today = calendar.startOfDay(for: timeline.now)
        return timeline.eventCount <= fewLines && timeline.eventTimes.allSatisfy { $0 >= today }
    }
}

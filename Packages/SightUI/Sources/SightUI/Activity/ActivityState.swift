// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Which of F2's states the Activity section is in, chosen by a pure rule from the feed's page and the depth shown
/// (screen-spec §F; views.md §13.8).
///
/// | F2 state | When |
/// |---|---|
/// | Loading | before the feed's first page, or while lines worded at another depth are all there is |
/// | Unavailable | the build has no source of connections (ruling D8) |
/// | Empty | the timeline has no line and no gap |
/// | Very little | under All with no gap, `fewLines` lines or fewer, all of today: a closing sentence follows |
/// | Very much | a day of more than 200 lines is grouped by hour (`ActivityGroups`) |
/// | Offline | the Mac had no network path at the timeline's moment: a banner above the rest |
struct ActivityState: Equatable {
    /// What fills the section.
    enum Content: Equatable {
        /// Nothing: 4× and 16×, which later pieces build. The empty content area.
        case none
        /// Skeleton rows at their final size, with the chips usable.
        case loading
        /// The Unavailable banner alone.
        case unavailable
        /// "Nothing yet.", with the chips but All disabled.
        case empty
        /// The timeline.
        case lines
    }

    let content: Content

    /// Whether the Offline banner is shown above the content.
    let isOffline: Bool

    /// Whether the closing sentence follows the lines (F2, Very little): only when it is true of the whole day.
    let isComplete: Bool

    /// The most lines after which the closing sentence still follows (F2, Very little: "One line sits at the top"). A
    /// proposal.
    static let fewLines = 3

    /// The state for a page at a depth, with the chip in force.
    static func of(
        _ page: ActivityPage?,
        depth: Depth,
        filter: ActivityFilter,
        calendar: Calendar
    ) -> ActivityState {
        guard depth == .glance else {
            return ActivityState(content: .none, isOffline: false, isComplete: false)
        }
        switch page {
        case nil:
            return ActivityState(content: .loading, isOffline: false, isComplete: false)
        case .unavailable:
            return ActivityState(content: .unavailable, isOffline: false, isComplete: false)
        case let .timeline(timeline):
            guard timeline.depth == .glance else {
                return ActivityState(content: .loading, isOffline: timeline.isOffline, isComplete: false)
            }
            guard !timeline.isEmpty else {
                return ActivityState(content: .empty, isOffline: timeline.isOffline, isComplete: false)
            }
            return ActivityState(
                content: .lines,
                isOffline: timeline.isOffline,
                isComplete: isComplete(timeline, filter: filter, calendar: calendar)
            )
        }
    }

    /// Whether "That's everything so far today." is true of what is shown: the whole day's list is shown (All is in
    /// force), it holds no gap, since a gap says Sight may not have seen everything, and it is `fewLines` lines or
    /// fewer, all of today. Never under a chip that filters, which shows only part of the day.
    private static func isComplete(_ timeline: ActivityTimeline, filter: ActivityFilter, calendar: Calendar) -> Bool {
        guard filter.inForce(timeline.counts) == .all, timeline.gaps.isEmpty else { return false }
        let today = calendar.startOfDay(for: timeline.now)
        return timeline.lines.count <= fewLines && timeline.lines.allSatisfy { $0.time >= today }
    }
}

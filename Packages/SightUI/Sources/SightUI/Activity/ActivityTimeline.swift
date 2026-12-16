// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The lines of the activity timeline at one moment, newest first, and the depth they were worded at.
public struct ActivityTimeline: Sendable, Hashable {
    /// The lines, newest first.
    public let lines: [ActivityLine]

    /// The stretches in which Sight could not see connections, newest first, each drawn as a line of its own so that
    /// silence there never reads as "nothing happened" (views.md §13.8).
    public let gaps: [ActivityGapLine]

    /// The moment the lines were read at, which each line's time is shown against ("4 min ago").
    public let now: Date

    /// The depth the lines were worded at. The timeline is drawn at 1× only (M2-11's second piece).
    public let depth: Depth

    /// Whether the Mac had no network path at `now`, as System's notice reads it (F2, Offline).
    public let isOffline: Bool

    /// How many lines each chip keeps (`ActivityFilter`), counted once when the timeline is made.
    let counts: [ActivityFilter: Int]

    /// Makes a timeline.
    public init(
        lines: [ActivityLine],
        now: Date,
        depth: Depth,
        gaps: [ActivityGapLine] = [],
        isOffline: Bool = false
    ) {
        self.lines = lines
        self.gaps = gaps
        self.now = now
        self.depth = depth
        self.isOffline = isOffline
        counts = ActivityFilter.counts(lines)
    }

    /// Whether the timeline has nothing to show: no line and no gap.
    var isEmpty: Bool {
        lines.isEmpty && gaps.isEmpty
    }

    /// What a chip shows, newest first: the lines it keeps and every gap, since connections a gap hid could be of any
    /// kind. At one time a line comes before a gap.
    func entries(_ filter: ActivityFilter) -> [ActivityEntry] {
        var entries: [ActivityEntry] = []
        var gaps = gaps[...]
        for line in lines where filter.includes(line.notice) {
            while let gap = gaps.first, gap.time > line.time {
                entries.append(.gap(gap))
                gaps = gaps.dropFirst()
            }
            entries.append(.line(line))
        }
        entries += gaps.map(ActivityEntry.gap)
        return entries
    }
}

/// One entry of the timeline as drawn: a line, or a gap.
enum ActivityEntry: Hashable, Identifiable {
    case line(ActivityLine)
    case gap(ActivityGapLine)

    enum Key: Hashable {
        case line(ActivityLine.Identity)
        case gap(ObservationGap)
    }

    var id: Key {
        switch self {
        case let .line(line): .line(line.id)
        case let .gap(gap): .gap(gap.gap)
        }
    }

    /// Whether the entry is a line, which headers and chips count, rather than a gap, which they do not.
    var isLine: Bool {
        if case .line = self {
            return true
        }
        return false
    }

    /// The time the entry shows and is placed by.
    var time: Date {
        switch self {
        case let .line(line): line.time
        case let .gap(gap): gap.time
        }
    }
}

/// What the Activity section shows.
public enum ActivityPage: Sendable, Hashable {
    /// Sight has no source of connections in this build (live mode before M2-07): F2's Unavailable state, in words
    /// that offer nothing to turn on (the lead's ruling D8 on M2-11).
    case unavailable

    /// The timeline's lines.
    case timeline(ActivityTimeline)
}

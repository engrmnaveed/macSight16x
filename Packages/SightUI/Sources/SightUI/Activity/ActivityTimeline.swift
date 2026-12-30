// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The lines of the activity timeline at one moment, newest first, and the depth they were worded at.
public struct ActivityTimeline: Sendable, Hashable {
    /// The lines, newest first: the timeline at 1× (and at 16× until its table is built). Empty at 4×.
    public let lines: [ActivityLine]

    /// The table's rows, newest first, one for each burst that has a line at 1× and one for each event that is not a
    /// connection: the timeline at 4× (B4). Empty at any other depth.
    public let rows: [ActivityTableRow]

    /// The stretches in which Sight could not see connections, newest first, each drawn as a line of its own so that
    /// silence there never reads as "nothing happened" (views.md §13.8).
    public let gaps: [ActivityGapLine]

    /// The programs whose lines stand in each hour of a day told by hour (`ActivityHours`), in words and by the hour's
    /// first moment: "Claude Code, Codex, OpenClaw, and 25 more". Given at 1× alone.
    public let programs: [Date: ActivityCellText]

    /// How each day is told, by hour or not, as it was chosen when the page was shown. Given at 1× alone; with none
    /// chosen each day goes by the lines it has.
    public let forms: ActivityDayForms

    /// The moment the lines were read at, which each line's time is shown against ("4 min ago").
    public let now: Date

    /// The depth the lines or rows were worded at: lines at 1×, the table's rows at 4× (views.md §13.10).
    public let depth: Depth

    /// What stands in the place of "Nothing yet." while there is no line, where Sight cannot say that nothing happened:
    /// "Sight has seen nothing go online today." `nil` where it can.
    public let nothing: String?

    /// What the page says once over the lines, so that no line has to, as sentences: that the activity was erased, and
    /// what Sight may have missed or cannot see. That it only looks and that it has no names are said at 1× alone, the
    /// others at every depth (views.md §13.8).
    public let notes: [String]

    /// Whose processes the lines are of, where the source sees some and not others, and otherwise `nil`. Given at 1×
    /// alone.
    public let covers: ProcessList.Scope?

    /// Whether something can have happened that day and be missing from the lines: any of it was seen only at looks, no
    /// source sees each connection as it is made, a gap in what Sight saw has begun, whether or not it has its line
    /// yet, the connections were not read up to now, some of what is stored could not be read, or the person erased
    /// what was before. Given at every depth. Such a day is never said to be told whole ("That's everything so far
    /// today.", `ActivityState.isComplete`).
    public let mayHaveMissed: Bool

    /// Whether the Mac had no network path at `now`, as System's notice reads it (F2, Offline).
    public let isOffline: Bool

    /// How many lines or rows each chip keeps (`ActivityFilter`), counted once when the timeline is made.
    let counts: [ActivityFilter: Int]

    /// Makes a timeline.
    public init(
        lines: [ActivityLine],
        rows: [ActivityTableRow] = [],
        now: Date,
        depth: Depth,
        gaps: [ActivityGapLine] = [],
        nothing: String? = nil,
        notes: [String] = [],
        covers: ProcessList.Scope? = nil,
        mayHaveMissed: Bool = false,
        isOffline: Bool = false,
        programs: [Date: ActivityCellText] = [:],
        forms: ActivityDayForms = ActivityDayForms()
    ) {
        self.lines = lines
        self.rows = rows
        self.programs = programs
        self.forms = forms
        self.gaps = gaps
        self.nothing = nothing
        self.notes = notes
        self.covers = covers
        self.mayHaveMissed = mayHaveMissed
        self.now = now
        self.depth = depth
        self.isOffline = isOffline
        counts = ActivityFilter.counts(notices: lines.map(\.notice) + rows.map(\.notice))
    }

    /// Whether the timeline has nothing to show: no line, no row and no gap.
    public var isEmpty: Bool {
        lines.isEmpty && rows.isEmpty && gaps.isEmpty
    }

    /// How many lines or rows the whole day holds, which "That's everything so far today." counts (F2, Very little).
    var eventCount: Int {
        lines.count + rows.count
    }

    /// The times of every line and row, which the closing sentence reads for "today".
    var eventTimes: [Date] {
        lines.map(\.time) + rows.map(\.time)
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

    /// What a chip shows, in groups under their headers. All tells each day in the form chosen when the page was shown.
    /// A chip that filters goes by the lines it keeps, none of which an hour puts away.
    func groups(_ filter: ActivityFilter, calendar: Calendar) -> [ActivityGroup] {
        ActivityGroups.make(
            entries(filter), now: now, calendar: calendar, programs: programs,
            forms: filter == .all ? forms : ActivityDayForms()
        )
    }
}

extension ActivityTimeline {
    /// What a chip shows at 4× in an order (views.md §13.10): the rows it keeps, sorted, and every gap, as at 1×.
    /// Sorted by time, a gap stands at its time, after a row of the same time when the newest come first; sorted by any
    /// other column, where it has no value, the gaps come first, newest first, so a sort never hides that Sight may
    /// have missed something.
    func tableEntries(_ filter: ActivityFilter, sort: ActivitySort) -> [ActivityTableEntry] {
        let shown = filter.inForce(counts)
        let rows = sort.sorted(rows.filter { shown.includes($0.notice) })
        guard sort.column == .time else {
            return gaps.map(ActivityTableEntry.gap) + rows.map(ActivityTableEntry.row)
        }
        var entries: [ActivityTableEntry] = []
        var gaps = gaps[...]
        for row in sort.isAscending ? rows.reversed() : rows {
            while let gap = gaps.first, gap.time > row.time {
                entries.append(.gap(gap))
                gaps = gaps.dropFirst()
            }
            entries.append(.row(row))
        }
        entries += gaps.map(ActivityTableEntry.gap)
        return sort.isAscending ? entries.reversed() : entries
    }
}

/// One entry of the 4× table as drawn: a row, or a gap's row across the table.
enum ActivityTableEntry: Hashable, Identifiable {
    case row(ActivityTableRow)
    case gap(ActivityGapLine)

    enum Key: Hashable {
        case row(ActivityLine.Identity)
        case gap(ActivityGapLine.Identity)
    }

    var id: Key {
        switch self {
        case let .row(row): .row(row.id)
        case let .gap(gap): .gap(gap.id)
        }
    }

    /// The row, or `nil` for a gap.
    var row: ActivityTableRow? {
        if case let .row(row) = self {
            return row
        }
        return nil
    }

    /// Whether the entry is a gap, which no chip counts.
    var isGap: Bool {
        row == nil
    }
}

/// One entry of the timeline as drawn: a line, or a gap.
enum ActivityEntry: Hashable, Identifiable {
    case line(ActivityLine)
    case gap(ActivityGapLine)

    enum Key: Hashable {
        case line(ActivityLine.Identity)
        case gap(ActivityGapLine.Identity)
    }

    var id: Key {
        switch self {
        case let .line(line): .line(line.rowID)
        case let .gap(gap): .gap(gap.id)
        }
    }

    /// The line, or `nil` for a gap.
    var line: ActivityLine? {
        if case let .line(line) = self {
            return line
        }
        return nil
    }

    /// Whether the entry is a line, which headers and chips count, rather than a gap, which they do not.
    var isLine: Bool {
        line != nil
    }

    /// Whether the entry is drawn under a closed hour too: a gap, so that a closed hour never hides that Sight could
    /// not see, a line that is worth a look, and one that tells of what is still connected.
    var staysInSight: Bool {
        guard let line else { return true }
        return line.notice != nil || line.isGoingOn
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
    /// The day's connections cannot be shown now: F2's Unavailable state, in words the page's maker chose, that offer
    /// nothing to turn on (the lead's ruling D8 on M2-11). "Connections aren't visible yet." where this build has no
    /// source of them. They name no observed text, so they are a plain string.
    case unavailable(String)

    /// The timeline's lines.
    case timeline(ActivityTimeline)
}

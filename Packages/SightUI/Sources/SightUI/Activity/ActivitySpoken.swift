// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the activity timeline (views.md §13.5, §13.8). The views attach these and compose nothing
/// themselves, so each is pinned word for word by `ActivitySpokenTests`.
enum ActivitySpoken {
    /// A line, as one element: its label is the plain reading, its value the time it shows ("Claude Code is talking to
    /// Anthropic.", "1 min ago"). The mark beside it is not read: the sentence names the actor.
    static func line(_ line: ActivityLine, now: Date, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: line.spoken, value: line.shownTime(now: now, formatter: formatter))
    }

    /// A gap's line, as one element: its sentence, then the time it ended.
    static func gap(_ gap: ActivityGapLine, now: Date, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: gap.text, value: formatter.timestamp(gap.time, now: now))
    }

    /// A group's header, a heading: its words, then how many lines it holds ("Just now", "2 events").
    static func header(_ group: ActivityGroup, now: Date, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: group.heading(now: now, formatter: formatter), value: group.count(formatter: formatter))
    }

    /// A row of the 4× table, as one element: its cells in column order, from the plain readings ("10:01 AM,
    /// Claude Code, Talking to Anthropic, Anthropic, api.anthropic.com, Sent Not known yet, Received Not known yet,
    /// In scope"), the day after the time when it is not the timeline's day. The mark is not read: the Actor cell
    /// names the actor.
    static func tableRow(_ row: ActivityTableRow, now: Date, formatter: SightFormatter) -> SpokenElement {
        let day = row.shownDay(now: now, formatter: formatter)
        let time = [row.shownTime(formatter: formatter)] + (day.map { [$0] } ?? [])
        let destination = [row.destination.spoken] + (row.destinationDetail.map { [$0.spoken] } ?? [])
        let cells = time + [row.who.spoken, row.what.spoken] + destination + [
            ActivityText.amount(ActivityText.columnSent, row.sent.text),
            ActivityText.amount(ActivityText.columnReceived, row.received.text),
            row.verdictText,
        ]
        return SpokenElement(label: VitalsText.listing(cells))
    }

    /// A gap's row across the 4× table, as one element: its sentence, then the clock time it ended, as drawn.
    static func tableGap(_ gap: ActivityGapLine, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: gap.text, value: formatter.clockTime(gap.time))
    }

    /// A column's title in the 4× table, a button: its title, and how the table is sorted by it, if it is.
    static func header(_ title: String, isSorted: Bool, isAscending: Bool) -> SpokenElement {
        guard isSorted else { return SpokenElement(label: title) }
        return SpokenElement(
            label: title,
            value: isAscending ? ActivityText.sortedAscending : ActivityText.sortedDescending
        )
    }

    /// A chip's help tag, which VoiceOver reads as its hint: how many lines it keeps, or that it keeps none and so
    /// cannot be chosen.
    static func chip(_ filter: ActivityFilter, counts: [ActivityFilter: Int], formatter: SightFormatter) -> String {
        let count = counts[filter, default: 0]
        guard filter.isEnabled(counts) else { return ActivityText.chipNothing }
        return ActivityText.events(formatter.count(count), isOne: count == 1)
    }
}

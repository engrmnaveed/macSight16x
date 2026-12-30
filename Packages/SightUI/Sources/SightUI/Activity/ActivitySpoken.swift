// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SwiftUI

/// What VoiceOver reads for the activity timeline (views.md §13.5, §13.8). The views attach these and compose nothing
/// themselves, so each is pinned word for word by `ActivitySpokenTests`.
enum ActivitySpoken {
    /// A line, as one element: its label is the plain reading, its value the time it shows ("Claude Code is talking to
    /// Anthropic.", "1 min ago"). A line that opens says whether it is open: "49 min ago, Collapsed". The mark is not
    /// read: the sentence names the actor.
    static func line(
        _ line: ActivityLine,
        now: Date,
        formatter: SightFormatter,
        isOpen: Bool = false
    ) -> SpokenElement {
        let time = line.shownTime(now: now, formatter: formatter)
        return SpokenElement(
            label: line.spoken,
            value: line.addresses == nil ? time : VitalsText.listing([time, state(isOpen: isOpen)])
        )
    }

    /// An address under an open line, as one element: "198.51.100.40, between 9:25 AM and 9:57 AM".
    static func address(
        _ address: ActivityAddresses.Address,
        now: Date,
        formatter: SightFormatter
    ) -> SpokenElement {
        SpokenElement(label: VitalsText.listing([address.text, address.shownTime(now: now, formatter: formatter)]))
    }

    /// Whether a line or an hour is open, in the words of the Agents list's rows.
    private static func state(isOpen: Bool) -> String {
        isOpen ? AgentsText.expanded : AgentsText.collapsed
    }

    /// A gap's line, as one element: its sentence, then the time it ended.
    static func gap(_ gap: ActivityGapLine, now: Date, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: gap.text, value: formatter.timestamp(gap.time, now: now))
    }

    /// A group's header, a heading: its words, then how many lines it holds ("Just now", "2 events"). An hour that
    /// folds says whether it is open, and while it is closed whose lines it holds: "8:00 PM to 9:00 PM. Claude Code,
    /// Codex, OpenClaw, and 25 more.", "76 events, Collapsed". A closed hour in which something is still connected says
    /// how many of its lines tell of that, which are the ones still read under it:
    /// "76 events, 1 still connected, Collapsed".
    static func header(
        _ group: ActivityGroup,
        now: Date,
        formatter: SightFormatter,
        isOpen: Bool = true
    ) -> SpokenElement {
        let heading = group.heading(now: now, formatter: formatter)
        let count = group.count(formatter: formatter)
        guard group.folds else { return SpokenElement(label: heading, value: count) }
        guard !isOpen else {
            return SpokenElement(label: heading, value: VitalsText.listing([count, state(isOpen: true)]))
        }
        let goingOn = group.goingOnCount
        let inSight = goingOn > 0 ? [ActivityText.stillConnected(formatter.count(goingOn))] : []
        return SpokenElement(
            label: group.programs.map { VitalsText.sentences([heading, $0.spoken]) } ?? heading,
            value: VitalsText.listing([count] + inSight + [state(isOpen: false)])
        )
    }

    /// A row of the 4× table, as one element: its cells in column order, from the plain readings ("10:01:12 AM,
    /// Claude Code, Talking to Anthropic, Anthropic, api.anthropic.com, Sent Not known yet, Received Not known yet,
    /// In scope"), the day after the time when it is not the timeline's day. The mark is not read: the Actor cell
    /// names the actor. An event that is not a connection has no destination and no amounts, so it reads none of the
    /// three, not a dash: "9:12:20 AM, Claude Code, Started working in acme-api, Not a connection".
    static func tableRow(_ row: ActivityTableRow, now: Date, formatter: SightFormatter) -> SpokenElement {
        let day = row.shownDay(now: now, formatter: formatter)
        let time = [row.shownTime(formatter: formatter)] + (day.map { [$0] } ?? [])
        guard row.isConnection else {
            return SpokenElement(label: VitalsText.listing(time + [row.who.spoken, row.what.spoken, row.verdictText]))
        }
        let destination = [row.destination.spoken] + (row.destinationDetail.map { [$0.spoken] } ?? [])
        let cells = time + [row.who.spoken, row.what.spoken] + destination + [
            ActivityText.amount(ActivityText.columnSent, row.sent.text),
            ActivityText.amount(ActivityText.columnReceived, row.received.text),
            row.verdictText,
        ]
        return SpokenElement(label: VitalsText.listing(cells))
    }

    /// A 4× row's traits: a button, whose action selects the row, or clears it when it is selected, and selected while
    /// it is, so VoiceOver says so (views.md §13.11).
    static func rowTraits(isSelected: Bool) -> AccessibilityTraits {
        isSelected ? [.isButton, .isSelected] : .isButton
    }

    /// A field of the detail strip, as one element: its title, then its value, the plain reading ("Who", "Claude Code ·
    /// acme-api"), with no hint, so no value is heard twice.
    static func stripField(_ field: ActivityStripField) -> SpokenElement {
        SpokenElement(label: field.title, value: field.spoken)
    }

    /// The detail strip's sentence, as one element: the plain reading, with its lead word ("New: a tool “Zed Bob” ran
    /// (npx) …"), never the styled one.
    static func stripSentence(_ line: ActivityLine) -> SpokenElement {
        SpokenElement(label: line.spoken)
    }

    /// A gap's row across the 4× table, as one element: its sentence, then the clock time it ended and, on another
    /// day, its day, as drawn.
    static func tableGap(_ gap: ActivityGapLine, now: Date, formatter: SightFormatter) -> SpokenElement {
        let day = gap.shownDay(now: now, formatter: formatter)
        return SpokenElement(
            label: gap.text,
            value: VitalsText.listing([formatter.clockTime(gap.time)] + (day.map { [$0] } ?? []))
        )
    }

    /// The help tags of a 4× row's cells that can be cut: each cell's whole plain reading, never the styled one, the
    /// same words VoiceOver gets. The dash in an event's Destination is no cell that can be cut, so it has no tag.
    static func help(_ row: ActivityTableRow) -> ActivityTableHelp {
        ActivityTableHelp(
            who: row.who.spoken,
            what: row.what.spoken,
            destination: row.isConnection ? row.destination.spoken : nil,
            host: row.destinationDetail?.spoken,
            verdict: row.verdictText
        )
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

/// The help tags of a 4× row's cells that can be cut (`ActivitySpoken.help`).
struct ActivityTableHelp: Equatable {
    let who: String
    let what: String
    let destination: String?
    let host: String?
    let verdict: String
}

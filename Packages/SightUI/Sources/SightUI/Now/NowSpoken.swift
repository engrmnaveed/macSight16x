// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the Now page (docs/engineering/views.md §16.4). The views attach these and compose nothing
/// themselves, so each is pinned word for word by `NowSpokenTests`. A stretch that Sight could not see is read as in
/// Activity (`ActivitySpoken.gap`).
enum NowSpoken {
    /// A row, as one element: its name with its project and how long it has run, then its sentence and what it reached
    /// ("Claude Code, “acme-api” · 50 min", "Talking to Anthropic. 14 services, 2 new").
    static func row(_ row: NowActorRow) -> SpokenElement {
        SpokenElement(
            label: help(row),
            value: [row.line, row.places].compactMap { $0?.spoken }.joined(separator: " ")
        )
    }

    /// The help tag of a row, whose name and project can be cut: both whole, with how long it has run.
    static func help(_ row: NowActorRow) -> String {
        let beside = (row.project?.spoken ?? "") + (length(row) ?? "")
        return VitalsText.listing([row.name.spoken] + (beside.isEmpty ? [] : [beside]))
    }

    /// How long a row has run as it stands beside the name: after the project with the dot between them (" · 50 min"),
    /// or alone ("Always on · 19 days").
    static func length(_ row: NowActorRow) -> String? {
        row.length.map { row.project == nil ? $0 : SessionText.separator + $0 }
    }

    /// One of Activity's lines, as one element: its plain reading, then the time it shows ("Claude Code is talking to
    /// Anthropic.", "1 min ago"). It is made here and not by Activity, whose lines may open: one that does not must not
    /// be heard to be open or closed.
    static func line(_ line: ActivityLine, now: Date, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: line.spoken, value: line.shownTime(now: now, formatter: formatter))
    }
}

// SPDX-License-Identifier: Apache-2.0

/// What VoiceOver reads for the Now page (docs/engineering/views.md §16.4). The views attach these and compose nothing
/// themselves, so each is pinned word for word by `NowSpokenTests`. Activity's lines are read as in Activity
/// (`ActivitySpoken`).
enum NowSpoken {
    /// A row, as one element: its name with what goes with it, then its sentence and what it reached ("Claude Code,
    /// “acme-api” · 50 min", "Talking to Anthropic. 14 services, 2 new").
    static func row(_ row: NowActorRow) -> SpokenElement {
        SpokenElement(
            label: help(row),
            value: [row.line, row.places].compactMap { $0?.spoken }.joined(separator: " ")
        )
    }

    /// The help tag of a row, whose name and what goes with it can be cut: both whole.
    static func help(_ row: NowActorRow) -> String {
        VitalsText.listing([row.name, row.about].compactMap { $0?.spoken })
    }
}

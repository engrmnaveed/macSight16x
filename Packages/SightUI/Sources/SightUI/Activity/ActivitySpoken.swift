// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the activity timeline (views.md §13.5). The views attach these and compose nothing
/// themselves, so each is pinned word for word by `ActivitySpokenTests`.
enum ActivitySpoken {
    /// A line, as one element: its label is the plain reading, its value the time it shows ("Claude Code is talking to
    /// Anthropic.", "1 min ago"). The mark beside it is not read: the sentence names the actor.
    static func line(_ line: ActivityLine, now: Date, formatter: SightFormatter) -> SpokenElement {
        SpokenElement(label: line.spoken, value: line.shownTime(now: now, formatter: formatter))
    }
}

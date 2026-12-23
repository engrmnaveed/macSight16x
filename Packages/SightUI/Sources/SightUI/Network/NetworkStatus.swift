// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What the policy did with a destination's connections, as the Status column shows it: a glyph and a word (B9:
/// `.st`). It is `SightExplain`'s `VerdictWord` as `SightUI` sees it, with the same words and no more: the word is
/// given beside it, so this decides only the look.
///
/// In scope, Allowed and Seen only are neutral; New and Noted are in `notice`, Held in `warn` and Stopped in `danger`,
/// each at weight 600 with its glyph, so a status is never told by color alone: the word says it and the glyph's shape
/// too. The status colors have no Increase Contrast variant (decision #6f), so with Increase Contrast they keep their
/// color and the weight stands in, as the timeline's lead words do (`ActivityLead`).
public enum NetworkStatus: Sendable, Hashable, CaseIterable {
    /// Within the actor's scope. Neutral, with a check.
    case inScope
    /// An app that has no scope. Neutral, with a check.
    case allowed
    /// A first contact, noted.
    case new
    /// A first contact of the kind that is noted without the word "New".
    case noted
    /// Waiting for the person's decision, or answered with a way through. Held and then answered in a way Sight does
    /// not know is drawn as this too: the word beside it says so.
    case held
    /// Stopped by a scope or a rule.
    case stopped
    /// Held, then kept stopped by the person.
    case stoppedByYou
    /// Seen, with nothing decided. Neutral, with no glyph.
    case seenOnly

    /// Whether the status is drawn in a status color at weight 600 rather than neutral.
    var isNotable: Bool {
        notice != nil
    }

    /// The timeline's notice the status shares its color and glyph with, or `nil` for a neutral status.
    var notice: ActivityLine.Notice? {
        switch self {
        case .inScope, .allowed, .seenOnly: nil
        case .new, .noted: .new
        case .held: .held
        case .stopped, .stoppedByYou: .stopped
        }
    }

    /// The color of the word and its glyph: `ink-3` for a neutral status (B9: `.st.ink3`), the notice's color for the
    /// others (`ActivityLead.color`).
    var ink: Color {
        notice.map(ActivityLead.color) ?? SightColor.ink3
    }

    /// The SF Symbol before the word: a check for a pass, the timeline's glyph for a note, a hold or a stop, and none
    /// for Seen only.
    var symbol: String? {
        switch self {
        case .inScope, .allowed: "checkmark"
        case .seenOnly: nil
        case .new, .noted, .held, .stopped, .stoppedByYou: notice.map(ActivityLead.symbol)
        }
    }

    /// The weight of the word: 600 for a status in a status color (B9: `font-weight: 600`), regular for a neutral one.
    var weight: TypeStyle.Weight {
        isNotable ? .semibold : .regular
    }
}

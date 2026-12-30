// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the Agents list, in US English, the base localization. The sentences that say what is happening
/// (the status line, a row's state, its totals, the Apps summary) are inputs, made by `SightExplain`; these are the
/// view's own. Each one the copy guide does not fix is a proposal, listed in views.md §14.4. Each is a whole string
/// with its own comment: a name is never put into one (CLAUDE.md, hard rule 4).
enum AgentsText {
    // MARK: Names for VoiceOver (B6's `aria-label`s)

    /// The card of agents and bots (B6: `aria-label="Agents and bots"`).
    static let list = String(
        localized: "Agents and bots",
        bundle: .module,
        comment: "VoiceOver name of the card that lists the agents and the bots (B6)."
    )

    /// The card of Apps and macOS (B6: `aria-label="Everything else"`).
    static let everythingElse = String(
        localized: "Everything else",
        bundle: .module,
        comment: "VoiceOver name of the card with the Apps and macOS rows (B6)."
    )

    /// The skeleton card (F3: `aria-label="Loading agents"`).
    static let loading = String(
        localized: "Loading agents",
        bundle: .module,
        comment: "VoiceOver name of the skeleton rows shown while the list of agents is not read yet (F3, Loading)."
    )

    /// The crowded form's card (F3: `aria-label="Agents and bots, filtered"`).
    static let crowd = String(
        localized: "Agents and bots, filtered",
        bundle: .module,
        comment: "VoiceOver name of the compact list shown when there are very many agents and bots (F3, Very much)."
    )

    // MARK: Groups and chips (B6)

    /// The label over the agents (B6).
    static let agents = String(
        localized: "Agents",
        bundle: .module,
        comment: "Label of the group of agents in the Agents list (B6)."
    )

    /// The label over the bots (B6).
    static let bots = String(
        localized: "Bots",
        bundle: .module,
        comment: "Label of the group of bots in the Agents list (B6)."
    )

    /// The label over the apps with an agent inside (copy guide §5).
    static let appsWithAgent = String(
        localized: "Apps with an agent inside",
        bundle: .module,
        comment: "Label of the group of apps that an agent runs in, or that have an agent of their own."
    )

    /// A possible agent's chip (copy guide §5, status words).
    static let possibleAgent = String(
        localized: "Possible agent",
        bundle: .module,
        comment: "Chip on a program that may be an agent, until the person says what it is (B6, copy guide §5)."
    )

    // MARK: Buttons (copy guide §5)

    /// Pause (copy guide §5, buttons): drawn only where the window gives a way to pause.
    static let pause = String(
        localized: "Pause",
        bundle: .module,
        comment: "Button on an agent's or a bot's row in the Agents list that pauses its network (B6)."
    )

    /// "Tell Sight what this is" (B6): drawn only where the window gives a way to answer.
    static let classify = String(
        localized: "Tell Sight what this is",
        bundle: .module,
        comment: "Button on a possible agent's row that asks the person what the program is (B6, C5)."
    )

    /// "Turn on" (copy guide §5, buttons): drawn only where the window gives a way to turn something on.
    static let turnOn = String(
        localized: "Turn on",
        bundle: .module,
        comment: "Button of the Agents list's Unavailable state (F3)."
    )

    // MARK: States (F3)

    /// Empty, the first sentence (copy guide §5, state sheets).
    static let emptyTitle = String(
        localized: "No agents found.",
        bundle: .module,
        comment: "Agents' Empty state, first line, in a heading (F3)."
    )

    /// Empty, the second sentence (copy guide §5, state sheets).
    static let emptyDetail = String(
        localized: "When you run one, it appears here by itself.",
        bundle: .module,
        comment: "Agents' Empty state, under \"No agents found.\" (F3)."
    )

    /// "Show all 46": the button that draws the rest of a bounded list. Proposed.
    static func showAll(_ count: String) -> String {
        String(
            localized: "Show all \(count)",
            bundle: .module,
            comment: "Button under a bounded list of agents or apps that shows every row. The argument is a count."
        )
    }

    /// The clear button of the crowded form's filter (F3: `aria-label="Clear the filter"`).
    static let clearFilter = String(
        localized: "Clear the filter",
        bundle: .module,
        comment: "VoiceOver name of the button that clears the filter above a long list of agents (F3, Very much)."
    )

    /// The filter field's name for VoiceOver. Proposed.
    static let filter = String(
        localized: "Filter",
        bundle: .module,
        comment: "VoiceOver name of the text of the filter in force above a long list of agents (F3, Very much)."
    )

    /// What the crowded form says when a filter keeps nothing (the lead's ruling G1). Proposed.
    static let noMatch = String(
        localized: "No agents or bots match this filter.",
        bundle: .module,
        comment: "Line under the filter above the long list of agents when the filter keeps no agent or bot (F3)."
    )

    /// What a list says of the rows it does not draw, when its page gave no words of its own (the lead's ruling G4).
    /// Proposed, two strings chosen by the count (the close-out, P2): they name no kind, since a row not drawn may be a
    /// possible agent, which is no agent, and they agree in number. The argument is a formatted count.
    static func moreRows(_ count: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "\(count) more row isn't shown.",
                bundle: .module,
                comment: "Line under a long list of agents when one row is not drawn. The argument is the number 1."
            )
            : String(
                localized: "\(count) more rows aren't shown.",
                bundle: .module,
                comment: "Line under a long list of agents when some rows are not drawn. The argument is a count."
            )
    }

    // MARK: Disclosure rows (B6)

    /// What VoiceOver says of a row or a group header that is open (Apps, a group of the crowded form). Proposed.
    static let expanded = String(
        localized: "Expanded",
        bundle: .module,
        comment: "VoiceOver value of a row or group header of the Agents list that is open."
    )

    /// What VoiceOver says of a row or a group header that is closed. Proposed.
    static let collapsed = String(
        localized: "Collapsed",
        bundle: .module,
        comment: "VoiceOver value of a row or group header of the Agents list that is closed."
    )
}

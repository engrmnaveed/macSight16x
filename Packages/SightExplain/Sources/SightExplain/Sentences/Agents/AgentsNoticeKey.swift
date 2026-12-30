// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the Agents list's states (F3; `WordsKey` says how they are looked up). The offline banner is the one
/// every view shares ("This Mac is offline. Vitals keep running.", `SightUI`'s `SystemText`), and the loading state has
/// no words.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §14.1.
enum AgentsNoticeKey: WordsKey {
    /// "No agents found." (copy guide §5, F3, Empty).
    case noAgentsFound
    /// "No agents found outside the apps below." (copy guide §5, State sheets): the same, right over the apps with an
    /// agent inside.
    case noneOutsideTheApps
    /// "When you run one, it appears here by itself." (copy guide §5, F3, Empty).
    case whenYouRunOne
    /// "Agents aren't visible yet." Proposal (the lead's ruling Q7 on M2-12): before the app reads sessions.
    case notVisibleYet
    /// "Sight couldn't read its list of agents, so it recognizes none." Proposal (Q7): the registry was refused.
    case registryRefused
    /// "Sight couldn't read what's running." Proposal (the lead's ruling on the feed's review): a read did not answer
    /// in time.
    case notRead
    /// "It tries again every minute." Proposal: under `notRead`, and under the destinations' own (`LedgerNotice`).
    case triesAgain
    /// "Network visibility is off." (copy guide §5, F3, Unavailable): kept only for finding possible agents (Q7).
    case networkVisibilityOff
    /// "Sight finds possible agents by seeing which programs talk to model providers. Turn on network visibility to
    /// see them." Proposal: the lead's re-ruling of Q7 (F3 on the review), in place of F3's detail, which misstates how
    /// Sight finds agents once recognized agents show without network visibility.
    case findsPossibleAgents
    /// "Vitals keep working without it." (copy guide §5, F3, Unavailable).
    case vitalsWithoutIt
    /// "Bots and other agents appear here when they run." (copy guide §5, F3, Very little).
    case othersAppearWhenTheyRun
    /// "Sight's list of agents has no bots yet, so it recognizes none." Proposal (the lead's ruling Q23 on M2-12): in
    /// place of an empty Bots group.
    case noBotsRecognized

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .noAgentsFound:
            LocalizedStringResource("No agents found.", comment: "The Agents list is empty.")
        case .noneOutsideTheApps:
            LocalizedStringResource(
                "No agents found outside the apps below.",
                comment: "The Agents list has no agent; right below stand the apps that have an agent inside them."
            )
        case .whenYouRunOne:
            LocalizedStringResource(
                "When you run one, it appears here by itself.",
                comment: "Under 'No agents found.': nothing needs doing for an agent to show."
            )
        case .notVisibleYet:
            LocalizedStringResource(
                "Agents aren't visible yet.",
                comment: "The Agents list while Sight reads no sessions yet."
            )
        case .registryRefused:
            LocalizedStringResource(
                "Sight couldn't read its list of agents, so it recognizes none.",
                comment: "The Agents list when the list of agents and bots could not be read."
            )
        case .notRead:
            LocalizedStringResource(
                "Sight couldn't read what's running.",
                comment: "The Agents list when reading it took too long and was given up."
            )
        case .triesAgain:
            LocalizedStringResource(
                "It tries again every minute.",
                comment: "Under 'Sight couldn't read what's running.' or 'today's connections.': 'It' is Sight."
            )
        case .networkVisibilityOff:
            LocalizedStringResource(
                "Network visibility is off.",
                comment: "Possible agents can't be found: network visibility is off."
            )
        case .findsPossibleAgents:
            LocalizedStringResource(
                """
                Sight finds possible agents by seeing which programs talk to model providers. \
                Turn on network visibility to see them.
                """,
                comment: "Under 'Network visibility is off.' in the Agents list."
            )
        case .vitalsWithoutIt:
            LocalizedStringResource(
                "Vitals keep working without it.",
                comment: "Under the Agents list's notice that network visibility is off."
            )
        case .othersAppearWhenTheyRun:
            LocalizedStringResource(
                "Bots and other agents appear here when they run.",
                comment: "Under a short Agents list: the list is complete."
            )
        case .noBotsRecognized:
            LocalizedStringResource(
                "Sight's list of agents has no bots yet, so it recognizes none.",
                comment: "Where the Agents list's Bots group would be, when the list of agents names no bot."
            )
        }
    }
}

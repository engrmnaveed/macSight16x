// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of why an agent that runs may have no row (`AgentsNotice.all(of:formatter:)`; `WordsKey` says how they are
/// looked up). All are proposals, listed in `docs/engineering/views.md` §14.1.
enum AgentsNotListedKey: WordsKey {
    /// "Sight can't tell right now which agents are running." Proposal: Sight has stopped seeing what runs.
    case cannotTell
    /// "Sight has stopped seeing what runs. It tries again by itself." Proposal: under `cannotTell`.
    case stoppedSeeing
    /// "Sight is still looking for agents." Proposal: with none listed.
    case stillLooking
    /// "Sight is checking what runs. Agents show here as it finds them." Proposal: under `stillLooking`.
    case checkingWhatRuns
    /// "Sight is still looking, so there may be more." Proposal: `stillLooking` under rows.
    case mayBeMore
    /// "An agent is running that isn't listed yet." Proposal: with none listed, while its row is not stored.
    case notListedYet
    /// "2 agents are running that aren't listed yet." Proposal: the same of several.
    case severalNotListedYet
    /// "It usually shows here within a minute." Proposal: under `notListedYet`.
    case usuallyShows
    /// "They usually show here within a minute." Proposal: under `severalNotListedYet`.
    case usuallyShow
    /// "1 more is running that isn't listed yet." Proposal: `notListedYet` under rows.
    case moreNotListedYet
    /// "2 more are running that aren't listed yet." Proposal: the same of several.
    case severalMoreNotListedYet
    /// "An agent is running that isn't listed." Proposal: with none listed and under rows, where not all that is stored
    /// was read, so that its row may never come.
    case notListed
    /// "2 agents are running that aren't listed." Proposal: the same of several.
    case severalNotListed
    /// "No agents found in your account." Proposal: with none listed, while one runs in another person's login.
    case noneInYourAccount
    /// "1 agent is running in another account on this Mac." Proposal: under `noneInYourAccount`, before `onlyYours`.
    case inAnotherAccount
    /// "2 agents are running in other accounts on this Mac." Proposal: the same of several.
    case severalInOtherAccounts
    /// "Sight lists only yours." Proposal: after `inAnotherAccount`.
    case onlyYours
    /// "1 more is running in another account on this Mac." Proposal: `inAnotherAccount` under rows.
    case moreInAnotherAccount
    /// "2 more are running in other accounts on this Mac." Proposal: the same of several.
    case severalMoreInOtherAccounts

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .cannotTell:
            LocalizedStringResource(
                "Sight can't tell right now which agents are running.",
                comment: "The Agents list, or a line of Glance, while Sight does not see what runs."
            )
        case .stoppedSeeing:
            LocalizedStringResource(
                "Sight has stopped seeing what runs. It tries again by itself.",
                comment: "Under 'Sight can't tell right now which agents are running.' 'It' is Sight."
            )
        case .stillLooking:
            LocalizedStringResource(
                "Sight is still looking for agents.",
                comment: "The Agents list, or a line of Glance, just after Sight has started, while none is listed."
            )
        case .checkingWhatRuns:
            LocalizedStringResource(
                "Sight is checking what runs. Agents show here as it finds them.",
                comment: "Under 'Sight is still looking for agents.' 'It' is Sight."
            )
        case .mayBeMore:
            LocalizedStringResource(
                "Sight is still looking, so there may be more.",
                comment: "Under listed agents, just after Sight has started: more agents may be running."
            )
        case .notListedYet:
            LocalizedStringResource(
                "An agent is running that isn't listed yet.",
                comment: "The Agents list, or a line of Glance, while none is listed and one has just started."
            )
        case .severalNotListedYet:
            LocalizedStringResource(
                "\(first) agents are running that aren't listed yet.",
                comment: "The Agents list, or a line of Glance, while none is listed. The argument is the count."
            )
        case .usuallyShows:
            LocalizedStringResource(
                "It usually shows here within a minute.",
                comment: "Under 'An agent is running that isn't listed yet.' 'It' is the agent."
            )
        case .usuallyShow:
            LocalizedStringResource(
                "They usually show here within a minute.",
                comment: "Under '2 agents are running that aren't listed yet.' 'They' are the agents."
            )
        case .moreNotListedYet:
            LocalizedStringResource(
                "\(first) more is running that isn't listed yet.",
                comment: "Under listed agents: one more agent has just started. The argument is 1."
            )
        case .severalMoreNotListedYet:
            LocalizedStringResource(
                "\(first) more are running that aren't listed yet.",
                comment: "Under listed agents: more agents have just started. The argument is the count."
            )
        case .notListed:
            LocalizedStringResource(
                "An agent is running that isn't listed.",
                comment: "Agents list and Glance, where not all that is stored was read: it may never be listed."
            )
        case .severalNotListed:
            LocalizedStringResource(
                "\(first) agents are running that aren't listed.",
                comment: "Agents list and Glance, where not all that is stored was read. The argument is the count."
            )
        case .noneInYourAccount:
            LocalizedStringResource(
                "No agents found in your account.",
                comment: "The Agents list where agents run only in other people's accounts on this Mac."
            )
        case .inAnotherAccount:
            LocalizedStringResource(
                "\(first) agent is running in another account on this Mac.",
                comment: "Agents list and Glance: one agent runs in another person's account. The argument is 1."
            )
        case .severalInOtherAccounts:
            LocalizedStringResource(
                "\(first) agents are running in other accounts on this Mac.",
                comment: "Agents list and Glance: agents run in other people's accounts. The argument is the count."
            )
        case .onlyYours:
            LocalizedStringResource(
                "Sight lists only yours.",
                comment: "After '1 agent is running in another account on this Mac.': the person's own agents."
            )
        case .moreInAnotherAccount:
            LocalizedStringResource(
                "\(first) more is running in another account on this Mac.",
                comment: "Under listed agents: one more runs in another person's account. The argument is 1."
            )
        case .severalMoreInOtherAccounts:
            LocalizedStringResource(
                "\(first) more are running in other accounts on this Mac.",
                comment: "Under listed agents: more run in other people's accounts. The argument is the count."
            )
        }
    }
}

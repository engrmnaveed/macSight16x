// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the agents and bots in Glance and in the Now view (A3, B1, F1; `WordsKey` says how they are looked
/// up), beyond those the Agents list has: "Working for 50 min" and "Always on · 19 days" are `AgentRowKey`'s, "Talking
/// to Anthropic" is `SentenceKey.talkingToRow`, "11 more services" is `LedgerFoldKey`'s, "at least 50 min" is
/// `ConnectionPhrase.atLeast`'s, two counts are put together by `JoinPhrase.twoNames`, and a clause becomes a sentence
/// by `AgentStatusKey.oneClause`, each one key wherever it is shown. The headings and the buttons with no name or
/// number in them are the views' own.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §16.1.
enum ActiveRunKey: WordsKey {
    /// "Waiting for a connection" (F1, Offline; copy guide §5, State sheets).
    case waiting

    // MARK: The rows that do not show

    /// "5 more agents". Part of F1's "5 more agents and 3 bots".
    case moreAgents
    /// "1 more agent". Proposal.
    case moreAgent
    /// "3 more bots". Proposal.
    case moreBots
    /// "1 more bot". Proposal.
    case moreBot
    /// "3 bots", after the agents. Part of F1's "5 more agents and 3 bots".
    case bots
    /// "1 bot", after the agents. Proposal.
    case bot

    // MARK: The places that do not show

    /// "11 more services in Agents" (A3).
    case inAgents
    /// "More in Agents": where how many more cannot be said. Proposal.
    case moreInAgents

    // MARK: What VoiceOver hears of a row's button

    /// "Show what Claude Code is talking to" (A3).
    case show
    /// "Show what Claude Code is talking to in acme-api" (F1, Very much): where two rows have one name.
    case showIn
    /// "Show what Claude Code was talking to" (F1, Offline).
    case showPast
    /// "Show what Claude Code was talking to in acme-api". Proposal.
    case showPastIn
    /// "Hide what Claude Code is talking to". Proposal.
    case hide
    /// "Hide what Claude Code is talking to in acme-api". Proposal.
    case hideIn
    /// "Hide what Claude Code was talking to". Proposal.
    case hidePast
    /// "Hide what Claude Code was talking to in acme-api". Proposal.
    case hidePastIn
    /// "Show what Claude Code is talking to in acme-api, 1 of 2": where two rows have one name and one project, for
    /// any of the words above. Proposal.
    case numbered

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .waiting:
            LocalizedStringResource(
                "Waiting for a connection",
                comment: "An agent's or a bot's line while this Mac is offline."
            )
        case .moreAgents:
            LocalizedStringResource("\(first) more agents", comment: "Rows left out of a short list (2 or more).")
        case .moreAgent:
            LocalizedStringResource("\(first) more agent", comment: "One row left out of a short list. Arg: 1.")
        case .moreBots:
            LocalizedStringResource("\(first) more bots", comment: "Rows left out of a short list (2 or more).")
        case .moreBot:
            LocalizedStringResource("\(first) more bot", comment: "One row left out of a short list. Arg: 1.")
        case .bots:
            LocalizedStringResource("\(first) bots", comment: "After '5 more agents and': how many bots (2 or more).")
        case .bot:
            LocalizedStringResource("\(first) bot", comment: "After '5 more agents and': one bot. The argument is 1.")
        case .inAgents:
            LocalizedStringResource(
                "\(first) in Agents",
                comment: "A link to the Agents section. The argument is what is there, such as '11 more services'."
            )
        case .moreInAgents:
            LocalizedStringResource(
                "More in Agents",
                comment: "A link to the Agents section, where more is than shows here. How much isn't known."
            )
        case .show:
            LocalizedStringResource(
                "Show what \(first) is talking to",
                comment: "VoiceOver, a button that opens a row. The argument is the agent."
            )
        case .showIn:
            LocalizedStringResource(
                "Show what \(first) is talking to in \(second)",
                comment: "VoiceOver, a button that opens a row. Args: the agent, then its project."
            )
        case .showPast:
            LocalizedStringResource(
                "Show what \(first) was talking to",
                comment: "VoiceOver, a button that opens a row, while this Mac is offline. The argument is the agent."
            )
        case .showPastIn:
            LocalizedStringResource(
                "Show what \(first) was talking to in \(second)",
                comment: "VoiceOver, a button that opens a row, while offline. Args: the agent, then its project."
            )
        case .hide:
            LocalizedStringResource(
                "Hide what \(first) is talking to",
                comment: "VoiceOver, a button that closes a row. The argument is the agent."
            )
        case .hideIn:
            LocalizedStringResource(
                "Hide what \(first) is talking to in \(second)",
                comment: "VoiceOver, a button that closes a row. Args: the agent, then its project."
            )
        case .hidePast:
            LocalizedStringResource(
                "Hide what \(first) was talking to",
                comment: "VoiceOver, a button that closes a row, while this Mac is offline. The argument is the agent."
            )
        case .hidePastIn:
            LocalizedStringResource(
                "Hide what \(first) was talking to in \(second)",
                comment: "VoiceOver, a button that closes a row, while offline. Args: the agent, then its project."
            )
        case .numbered:
            LocalizedStringResource(
                "\(first), \(second) of \(third)",
                comment: "VoiceOver, one of several buttons with the same words. Args: the words, which, how many."
            )
        }
    }
}

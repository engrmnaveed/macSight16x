// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the Agents list's status line, of its groups and of its counts (B6, F3; `WordsKey` says how they are
/// looked up). "2 agents are working." and "1 agent is working." are `StatusKey`'s, and two sentences one after the
/// other are joined by `StatusKey.twoSentences`, each one key wherever it is shown.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §14.1.
enum AgentStatusKey: WordsKey {
    /// "2 agents are idle." Proposal: the status line's first sentence when no agent is working.
    case agentsAreIdle
    /// "1 agent is idle." Proposal.
    case agentIsIdle
    /// "2 agents are running." Proposal (the lead's ruling Q23 on M2-12): neither "working" nor "idle" can be said.
    case agentsAreRunning
    /// "1 agent is running." Proposal (Q23).
    case agentIsRunning
    /// "1 is idle", a clause after the first sentence. Part of B6's "2 agents are working. 1 is idle, and 1 bot is
    /// always on."
    case oneIsIdle
    /// "2 are idle". Proposal.
    case someAreIdle
    /// "1 is running". Proposal (Q23).
    case oneIsRunning
    /// "2 are running". Proposal (Q23).
    case someAreRunning
    /// "1 bot is always on", a clause. Part of B6's "2 agents are working. 1 is idle, and 1 bot is always on."
    case botIsAlwaysOn
    /// "2 bots are always on". Proposal.
    case botsAreAlwaysOn
    /// "1 bot is always on.": one clause as a sentence. Proposal.
    case oneClause
    /// "1 is idle, and 1 bot is always on.": two clauses. Part of B6's "2 agents are working. 1 is idle, and 1 bot is
    /// always on."
    case twoClauses
    /// "1 is idle, 1 is running, and 1 bot is always on.": three clauses. Proposal.
    case threeClauses
    /// "Working", the group of agents that are working (F3), and the state of one with no length to say. The state
    /// alone is a proposal.
    case working
    /// "Idle", the group of agents that are idle (F3), and the state of one with no length to say. The state alone is
    /// a proposal.
    case idle
    /// "Running", the group of agents of whom neither can be told, and the state of one with no length to say.
    /// Proposal (Q23).
    case running
    /// "Bots", the group of bots (B6).
    case bots
    /// "6 of 9": the rows of a group shown, of all of them (F3). Also what a held upload sent, of what it tried to:
    /// "0 of 1.2 MB" in its row (`AmountCell`), "0 bytes of 1.2 MB" in the inspector (B10).
    case shownOf
    /// "28 of 46 agents and bots": the rows a filter matched, of all of them (F3).
    case matchedOf
    /// "1 of 1 agent or bot". Proposal: one row in all.
    case matchedOfOne

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .agentsAreIdle:
            LocalizedStringResource(
                "\(first) agents are idle.",
                comment: "Agents list status: how many agents are idle, and none is working. The argument is the count."
            )
        case .agentIsIdle:
            LocalizedStringResource(
                "\(first) agent is idle.",
                comment: "Agents list status: one agent is idle, and none is working. The argument is 1."
            )
        case .agentsAreRunning:
            LocalizedStringResource(
                "\(first) agents are running.",
                comment: "Agents list status: agents Sight can't tell working from waiting. The argument is the count."
            )
        case .agentIsRunning:
            LocalizedStringResource(
                "\(first) agent is running.",
                comment: "Agents list status: one agent Sight can't tell working from waiting. The argument is 1."
            )
        case .oneIsIdle:
            LocalizedStringResource(
                "\(first) is idle",
                comment: "Agents list status, a later clause: one more agent is idle. The argument is 1."
            )
        case .someAreIdle:
            LocalizedStringResource(
                "\(first) are idle",
                comment: "Agents list status, a later clause: more agents are idle. The argument is the count."
            )
        case .oneIsRunning:
            LocalizedStringResource(
                "\(first) is running",
                comment: "Agents list status, a later clause: one more agent is running. The argument is 1."
            )
        case .someAreRunning:
            LocalizedStringResource(
                "\(first) are running",
                comment: "Agents list status, a later clause: more agents are running. The argument is the count."
            )
        case .botIsAlwaysOn:
            LocalizedStringResource(
                "\(first) bot is always on",
                comment: "Agents list status, a clause: one bot runs. The argument is 1."
            )
        case .botsAreAlwaysOn:
            LocalizedStringResource(
                "\(first) bots are always on",
                comment: "Agents list status, a clause: bots run. The argument is the count."
            )
        case .oneClause:
            LocalizedStringResource(
                "\(first).",
                comment: "One clause as a sentence: the Agents list's status, or '16 more services' beside 'Show all'."
            )
        case .twoClauses:
            LocalizedStringResource(
                "\(first), and \(second).",
                comment: "Agents list status: two clauses in one sentence, such as '1 is idle'."
            )
        case .threeClauses:
            LocalizedStringResource(
                "\(first), \(second), and \(third).",
                comment: "Agents list status: three clauses in one sentence, such as '1 is idle'."
            )
        case .working:
            LocalizedStringResource("Working", comment: "Agents list: the group, or the state, of agents at work.")
        case .idle:
            LocalizedStringResource("Idle", comment: "Agents list: the group, or the state, of idle agents.")
        case .running:
            LocalizedStringResource(
                "Running",
                comment: "Agents list: the group, or the state, of agents Sight can't tell working from waiting."
            )
        case .bots:
            LocalizedStringResource("Bots", comment: "Agents list: the group of bots.")
        case .shownOf:
            LocalizedStringResource(
                "\(first) of \(second)",
                comment: "A part of a whole: rows shown ('6 of 9'), or what was sent ('0 of 1.2 MB')."
            )
        case .matchedOf:
            LocalizedStringResource(
                "\(first) of \(second) agents and bots",
                comment: "Agents list: the rows a filter matched, of all of them. Args: matched, then all."
            )
        case .matchedOfOne:
            LocalizedStringResource(
                "\(first) of \(second) agent or bot",
                comment: "Agents list: the rows a filter matched, of one in all. Args: matched (0 or 1), then 1."
            )
        }
    }
}

// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words for a possible agent: its row's caption in the Agents list (B6), and the sheet that asks what it is, its
/// title, its evidence and its four choices with their consequences (C5; `WordsKey` says how they are looked up).
///
/// A possible agent is never called an agent (plan part 4.3). The words are in the present tense while the program is
/// known to run and in the past once it is not (the lead's ruling Q22 on M2-12). Words from the copy guide or a frame
/// say so; the rest are proposals, listed in `docs/engineering/views.md` §14.1.
enum PossibleAgentKey: WordsKey {
    /// "Talks to a model provider and runs other tools." (B6).
    case talksAndRunsTools
    /// "Talks to a model provider and runs another tool." Proposal: one tool.
    case talksAndRunsTool
    /// "Talked to a model provider and ran other tools." Proposal (Q22): the program no longer runs.
    case talkedAndRanTools
    /// "Talked to a model provider and ran another tool." Proposal.
    case talkedAndRanTool
    /// "Is aider an AI agent?" (C5).
    case isItAnAgent
    /// "It talks to a model provider (Anthropic)." (C5).
    case talksToProvider
    /// "It talks to a model provider." Proposal (Q22): the provider is not named where it rests on a claim.
    case talksToAProvider
    /// "It talked to a model provider (Anthropic)." Proposal (Q22).
    case talkedToProvider
    /// "It talked to a model provider." Proposal (Q22).
    case talkedToAProvider
    /// "It runs other tools: git, pytest." (C5).
    case runsTools
    /// "It runs another tool: git." Proposal.
    case runsTool
    /// "It runs other tools: git, pytest, zsh, and 2 more." Proposal.
    case runsToolsAndMore
    /// "It runs other tools: git and 1 more.": one tool named, with no comma before "and". Proposal (the lead's
    /// ruling F10 on the review).
    case runsToolAndMore
    /// "It runs other tools." Proposal: none of them has a name that may stand in the list.
    case runsUnnamedTools
    /// "It runs another tool." Proposal.
    case runsUnnamedTool
    /// "It ran other tools: git, pytest." Proposal (Q22).
    case ranTools
    /// "It ran another tool: git." Proposal (Q22).
    case ranTool
    /// "It ran other tools: git, pytest, zsh, and 2 more." Proposal (Q22).
    case ranToolsAndMore
    /// "It ran other tools: git and 1 more." Proposal (Q22, F10).
    case ranToolAndMore
    /// "It ran other tools." Proposal (Q22).
    case ranUnnamedTools
    /// "It ran another tool." Proposal (Q22).
    case ranUnnamedTool
    /// "git, pytest": two tools. Part of C5's "It runs other tools: git, pytest."
    case twoTools
    /// "git, pytest, zsh": three tools. Proposal.
    case threeTools
    /// "Sight can't tell apart the programs that python3 runs, so it can't call one of them an agent." Proposal: why
    /// the sheet offers no Agent and no Bot for an interpreter (M2-27).
    case sharedInterpreter
    /// "Agent", a choice (C5; copy guide §9, D5).
    case agent
    /// "Bot", a choice (C5; copy guide §9, D5).
    case bot
    /// "Just an app", a choice (C5; copy guide §9, D5).
    case justAnApp
    /// "Ask me later", a choice (C5; copy guide §9, D5).
    case askMeLater
    /// "Sight shows it with your agents.", what choosing Agent does. Proposal (the lead's ruling Q6 on M2-12), in place
    /// of C5's "Sight gives it a scope and shows its sessions." until scopes are given (A9).
    case agentConsequence
    /// "Like an agent, and it is expected to keep running.", what choosing Bot does (C5).
    case botConsequence
    /// "Sight keeps watching it like any other app.", what choosing Just an app does (C5).
    case appConsequence
    /// "Nothing changes for now.", what choosing Ask me later does (C5).
    case laterConsequence

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .talksAndRunsTools:
            LocalizedStringResource(
                "Talks to a model provider and runs other tools.",
                comment: "A possible agent's caption while it runs: what Sight saw it do."
            )
        case .talksAndRunsTool:
            LocalizedStringResource(
                "Talks to a model provider and runs another tool.",
                comment: "A possible agent's caption while it runs, with one tool seen."
            )
        case .talkedAndRanTools:
            LocalizedStringResource(
                "Talked to a model provider and ran other tools.",
                comment: "A possible agent's caption once it no longer runs."
            )
        case .talkedAndRanTool:
            LocalizedStringResource(
                "Talked to a model provider and ran another tool.",
                comment: "A possible agent's caption once it no longer runs, with one tool seen."
            )
        case .isItAnAgent:
            LocalizedStringResource(
                "Is \(first) an AI agent?",
                comment: "The title of the sheet that asks what a program is. The argument is the program."
            )
        case .talksToProvider:
            LocalizedStringResource(
                "It talks to a model provider (\(first)).",
                comment: "Evidence that a program may be an agent, while it runs. The argument is the provider."
            )
        case .talksToAProvider:
            LocalizedStringResource(
                "It talks to a model provider.",
                comment: "Evidence that a program may be an agent, while it runs, with the provider not named."
            )
        case .talkedToProvider:
            LocalizedStringResource(
                "It talked to a model provider (\(first)).",
                comment: "Evidence of a possible agent, once it no longer runs. The argument is the provider."
            )
        case .talkedToAProvider:
            LocalizedStringResource(
                "It talked to a model provider.",
                comment: "Evidence that a program may be an agent, once it no longer runs, with the provider not named."
            )
        case .runsTools:
            LocalizedStringResource(
                "It runs other tools: \(first).",
                comment: "Evidence that a program may be an agent, while it runs. The argument is a list of programs."
            )
        case .runsTool:
            LocalizedStringResource(
                "It runs another tool: \(first).",
                comment: "Evidence that a program may be an agent, while it runs. The argument is one program."
            )
        case .runsToolsAndMore:
            LocalizedStringResource(
                "It runs other tools: \(first), and \(second) more.",
                comment: "Evidence, while it runs. Args: a list of programs, then how many more it ran."
            )
        case .runsToolAndMore:
            LocalizedStringResource(
                "It runs other tools: \(first) and \(second) more.",
                comment: "Evidence, while it runs. Args: one program, then how many more it ran."
            )
        case .ranToolAndMore:
            LocalizedStringResource(
                "It ran other tools: \(first) and \(second) more.",
                comment: "Evidence, once it no longer runs. Args: one program, then how many more it ran."
            )
        case .runsUnnamedTools:
            LocalizedStringResource(
                "It runs other tools.",
                comment: "Evidence that a program may be an agent, while it runs, with no program named."
            )
        case .runsUnnamedTool:
            LocalizedStringResource(
                "It runs another tool.",
                comment: "Evidence that a program may be an agent, while it runs: one program, not named."
            )
        case .ranTools:
            LocalizedStringResource(
                "It ran other tools: \(first).",
                comment: "Evidence, once it no longer runs. The argument is a list of programs."
            )
        case .ranTool:
            LocalizedStringResource(
                "It ran another tool: \(first).",
                comment: "Evidence, once it no longer runs. The argument is one program."
            )
        case .ranToolsAndMore:
            LocalizedStringResource(
                "It ran other tools: \(first), and \(second) more.",
                comment: "Evidence, once it no longer runs. Args: a list of programs, then how many more it ran."
            )
        case .ranUnnamedTools:
            LocalizedStringResource(
                "It ran other tools.",
                comment: "Evidence, once it no longer runs, with no program named."
            )
        case .ranUnnamedTool:
            LocalizedStringResource(
                "It ran another tool.",
                comment: "Evidence, once it no longer runs: one program, not named."
            )
        case .twoTools:
            LocalizedStringResource("\(first), \(second)", comment: "Two programs in a list of evidence.")
        case .threeTools:
            LocalizedStringResource("\(first), \(second), \(third)", comment: "Three programs in a list of evidence.")
        case .sharedInterpreter:
            LocalizedStringResource(
                "Sight can't tell apart the programs that \(first) runs, so it can't call one of them an agent.",
                comment: "Why a program can't be called an agent. The argument is an interpreter, such as python3."
            )
        case .agent:
            LocalizedStringResource("Agent", comment: "A choice: the program is an agent.")
        case .bot:
            LocalizedStringResource("Bot", comment: "A choice: the program is a bot.")
        case .justAnApp:
            LocalizedStringResource("Just an app", comment: "A choice: the program is an app, not an agent.")
        case .askMeLater:
            LocalizedStringResource("Ask me later", comment: "A choice: say nothing about the program for now.")
        case .agentConsequence:
            LocalizedStringResource(
                "Sight shows it with your agents.",
                comment: "What choosing Agent does for a program."
            )
        case .botConsequence:
            LocalizedStringResource(
                "Like an agent, and it is expected to keep running.",
                comment: "What choosing Bot does for a program."
            )
        case .appConsequence:
            LocalizedStringResource(
                "Sight keeps watching it like any other app.",
                comment: "What choosing Just an app does for a program."
            )
        case .laterConsequence:
            LocalizedStringResource("Nothing changes for now.", comment: "What choosing Ask me later does.")
        }
    }
}

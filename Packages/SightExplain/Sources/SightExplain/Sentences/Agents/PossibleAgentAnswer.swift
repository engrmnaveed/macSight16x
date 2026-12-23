// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions

/// What a person may say a possible agent is (C5; copy guide §9, D5), in the sheet's order, each with what it does.
///
/// None is chosen first and none is the default (screen spec, C5). Escape answers as `askMeLater`. What there is to
/// keep of a choice is `kept`; where, and for how long, is the caller's (the lead's ruling Q6 on M2-12: in demo only,
/// for the run; live does not ask yet). The consequence says no more than that: until scopes are given (A9), choosing
/// Agent reads "Sight shows it with your agents.".
public enum PossibleAgentAnswer: Sendable, Hashable, CaseIterable {
    /// It is an agent.
    case agent
    /// It is a bot: an agent expected to keep running.
    case bot
    /// It is an app, not an agent.
    case justAnApp
    /// Say nothing about it for now.
    case askMeLater

    /// The choices to offer for a program, in the sheet's order, by what Sight could know it by (actors-and-agents §5).
    ///
    /// All four for a program known by its signature. "Just an app" and "Ask me later" for the others: to call an
    /// interpreter an agent would call every program it runs one, and an answer for a program with no trusted signature
    /// has nothing to be kept by.
    public static func offered(for knownBy: PossibleAgentProposal.KnownBy) -> [PossibleAgentAnswer] {
        switch knownBy {
        case .signature: allCases
        case .sharedInterpreter, .noTrustedSignature: [.justAnApp, .askMeLater]
        }
    }

    /// What to keep of the choice, or `nil` for "Ask me later", which says nothing about the program: an answer kept
    /// before stands, and the program may be asked about again.
    public var kept: PersonsAnswer? {
        switch self {
        case .agent: .agent
        case .bot: .bot
        case .justAnApp: .app
        case .askMeLater: nil
        }
    }

    /// The choice's label: "Agent", "Bot", "Just an app", "Ask me later" (C5).
    public var label: Sentence {
        let key: PossibleAgentKey = switch self {
        case .agent: .agent
        case .bot: .bot
        case .justAnApp: .justAnApp
        case .askMeLater: .askMeLater
        }
        return Sentence(body: key.text())
    }

    /// What the choice does, under its label (C5; for Agent, the lead's ruling Q6 on M2-12).
    public var consequence: Sentence {
        let key: PossibleAgentKey = switch self {
        case .agent: .agentConsequence
        case .bot: .botConsequence
        case .justAnApp: .appConsequence
        case .askMeLater: .laterConsequence
        }
        return Sentence(body: key.text())
    }
}

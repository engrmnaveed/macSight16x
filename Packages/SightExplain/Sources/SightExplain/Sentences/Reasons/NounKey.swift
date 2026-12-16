// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What an actor is called where a signal's sentence names its kind: "New for this agent" (`WordsKey` says how they are
/// looked up). The kinds of actor are called app, agent, bot and system (copy guide §2); a program that may be an
/// agent, a program of which only the program is known and an actor nothing is known about are all "program", which
/// claims no more than that.
///
/// "agent" is the policy's (policy-engine §4's "New for this agent" and "this agent usually sends"); the other nouns
/// are proposals, so that a bot's or an app's signal does not call it an agent.
enum NounKey: WordsKey {
    /// "agent", in "New for this agent".
    case agent
    /// "bot". Proposal.
    case bot
    /// "app". Proposal.
    case app
    /// "system", for macOS. Proposal.
    case system
    /// "program", for a possible agent, a program and an actor nothing is known about. Proposal.
    case program

    /// The noun for a kind of actor.
    init(_ kind: Subject.Kind) {
        self = switch kind {
        case .agent: .agent
        case .bot: .bot
        case .app: .app
        case .system: .system
        case .possibleAgent, .program, .notKnown: .program
        }
    }

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let comment: StaticString = "The kind of an actor, after 'this' in a sentence about a signal. Lower case."
        return switch self {
        case .agent: LocalizedStringResource("agent", comment: comment)
        case .bot: LocalizedStringResource("bot", comment: comment)
        case .app: LocalizedStringResource("app", comment: comment)
        case .system: LocalizedStringResource("system", comment: comment)
        case .program: LocalizedStringResource("program", comment: comment)
        }
    }
}

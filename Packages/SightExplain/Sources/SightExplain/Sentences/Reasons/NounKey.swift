// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What an actor is called where a signal's or a reason's sentence names its kind: "New for this agent" (`WordsKey`
/// says how they are looked up). The kinds of actor are called app, agent, bot and system (copy guide §2). macOS is
/// called macOS (`ActorPhraseKey.macOS`), never "this system"; a program that may be an agent, a program of which
/// only the program is known and an actor nothing is known about are all "this program", which claims no more than
/// that.
///
/// "this agent" is the policy's (policy-engine §4's "New for this agent" and "this agent usually sends"); the other
/// words are proposals, so that a bot's or an app's signal does not call it an agent.
///
/// `Subject.Kind.system` must be passed only where `Subject.actorPhrase` would say "macOS", which is only on ground
/// the attribution observed; a program that looks like part of macOS is passed as `.program`.
enum NounKey: WordsKey {
    /// "this agent", in "New for this agent".
    case thisAgent
    /// "this bot". Proposal.
    case thisBot
    /// "this app". Proposal.
    case thisApp
    /// "this program", for a possible agent, a program and an actor nothing is known about. Proposal.
    case thisProgram

    /// The words for an actor of a kind: "this agent", "this bot", "this app", "macOS" or "this program".
    static func words(for kind: Subject.Kind) -> String {
        switch kind {
        case .agent: NounKey.thisAgent.text()
        case .bot: NounKey.thisBot.text()
        case .app: NounKey.thisApp.text()
        case .system: ActorPhraseKey.macOS.text()
        case .possibleAgent, .program, .notKnown: NounKey.thisProgram.text()
        }
    }

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let comment: StaticString = "An actor, after 'for' or before 'usually sends' in a sentence about a signal."
        return switch self {
        case .thisAgent: LocalizedStringResource("this agent", comment: comment)
        case .thisBot: LocalizedStringResource("this bot", comment: comment)
        case .thisApp: LocalizedStringResource("this app", comment: comment)
        case .thisProgram: LocalizedStringResource("this program", comment: comment)
        }
    }
}

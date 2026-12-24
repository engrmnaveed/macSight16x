// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that stand where an actor's name would, when the attribution is not strong enough to name it as it is
/// (`WordsKey` says how they are looked up). All are proposals (plan part 5), but "macOS".
enum ActorPhraseKey: WordsKey {
    /// "macOS", the system, named only when the attribution was read from the process table as it stands.
    case macOS
    /// "Software that looks like part of macOS", where a sentence starts: the system on weaker ground. It claims no
    /// number, since all that only looks like macOS has one identifier.
    case looksLikeMacOSAtStart
    /// "software that looks like part of macOS", inside a sentence.
    case looksLikeMacOS
    /// "A program Sight couldn't identify", where a sentence starts: nothing is known of who made it.
    case notIdentifiedAtStart
    /// "a program Sight couldn't identify", inside a sentence.
    case notIdentified
    /// "A program left over from Claude Code's session", where a sentence starts: the session's root is known to have
    /// exited, so the agent is not said to act (actors-and-agents §2).
    case leftFromSessionAtStart
    /// "a program left over from Claude Code's session", inside a sentence.
    case leftFromSession
    /// "A program from Claude Code's session", where a sentence starts: whether the session's root still runs is not
    /// known, so the agent is not said to act either.
    case fromSessionAtStart
    /// "a program from Claude Code's session", inside a sentence.
    case fromSession

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .macOS:
            LocalizedStringResource("macOS", comment: "The system's name, where a sentence names who did something.")
        case .looksLikeMacOSAtStart:
            LocalizedStringResource("Software that looks like part of macOS", comment: "Starts a sentence.")
        case .looksLikeMacOS:
            LocalizedStringResource("software that looks like part of macOS", comment: "Inside a sentence.")
        case .notIdentifiedAtStart:
            LocalizedStringResource("A program Sight couldn't identify", comment: "Starts a sentence.")
        case .notIdentified:
            LocalizedStringResource("a program Sight couldn't identify", comment: "Inside a sentence.")
        case .leftFromSessionAtStart:
            LocalizedStringResource(
                "A program left over from \(first)'s session",
                comment: "Starts a sentence: a program still running after its agent's session ended. Arg: the agent."
            )
        case .leftFromSession:
            LocalizedStringResource(
                "a program left over from \(first)'s session",
                comment: "Inside a sentence: a program still running after its agent's session ended. Arg: the agent."
            )
        case .fromSessionAtStart:
            LocalizedStringResource(
                "A program from \(first)'s session",
                comment: "Starts a sentence: a program of an agent's session that may have ended. Arg: the agent."
            )
        case .fromSession:
            LocalizedStringResource(
                "a program from \(first)'s session",
                comment: "Inside a sentence: a program of an agent's session that may have ended. Arg: the agent."
            )
        }
    }
}

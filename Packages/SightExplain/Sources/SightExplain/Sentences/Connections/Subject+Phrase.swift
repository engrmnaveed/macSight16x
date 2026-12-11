// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

extension Subject {
    /// Whether a sentence may say the subject itself did something: it has no session, or its session's root is known
    /// to be running. A program that outlives its session never makes its agent the subject of a sentence
    /// (actors-and-agents §2), and one whose root Sight cannot see running is not said to be the agent either.
    var acts: Bool {
        session == nil || basis.sessionRootRunning == .known(true)
    }

    /// Whether the subject runs tools of its own that a sentence can name as "a tool it ran": an agent or a bot that
    /// acts (copy guide §3, Through a helper).
    var runsTools: Bool {
        (kind == .agent || kind == .bot) && acts
    }

    /// The subject where a sentence's actor goes, made into words when the sentence is built.
    ///
    /// - macOS reads "macOS" only when the attribution was read from the process table as it stands, and otherwise "a
    ///   program that looks like part of macOS"; a subject nothing is known about reads "a program Sight couldn't
    ///   identify" (plan part 5, proposals).
    /// - A registry entry's name is never marked; an observed name is marked when it reads as another's ("a program
    ///   named …") and has words of its own when nothing readable is left (`SentenceName`).
    /// - A subject with a session that does not act (`acts`) is "a program left over from Claude Code's session" when
    ///   its root is known to have exited, and "a program from Claude Code's session" when that is not known, with
    ///   `tool` in brackets when one tool made every connection (proposals).
    ///
    /// Capitalized when the sentence starts with it. A possible agent is named by its program, and no form calls it an
    /// agent.
    func actorPhrase(atStart: Bool, tool: ObservedString?, context: SentenceContext) -> String {
        let named: SentenceName
        switch name {
        case let .registered(entry):
            named = SentenceName(agent: entry)
        case let .observed(text):
            named = SentenceName(observed: text, reserved: context.reserved)
        case .unnamed:
            return unnamedPhrase(atStart: atStart)
        }
        guard !acts else { return named.actorPhrase(atStart: atStart) }
        let agent = named.actorPhrase(atStart: false)
        let left = basis.sessionRootRunning == .known(false)
        let phrase = switch (left, atStart) {
        case (true, true): ActorPhraseKey.leftFromSessionAtStart.text(agent)
        case (true, false): ActorPhraseKey.leftFromSession.text(agent)
        case (false, true): ActorPhraseKey.fromSessionAtStart.text(agent)
        case (false, false): ActorPhraseKey.fromSession.text(agent)
        }
        guard let tool else { return phrase }
        return JoinPhrase.withTool.text(phrase, Self.toolPhrase(tool, context: context))
    }

    /// The words for a subject with no name: macOS, on strong or weak ground, or a subject nothing is known about.
    private func unnamedPhrase(atStart: Bool) -> String {
        guard kind == .system else {
            return atStart ? ActorPhraseKey.notIdentifiedAtStart.text() : ActorPhraseKey.notIdentified.text()
        }
        guard basis.strength == .observed else {
            return atStart ? ActorPhraseKey.looksLikeMacOSAtStart.text() : ActorPhraseKey.looksLikeMacOS.text()
        }
        return ActorPhraseKey.macOS.text()
    }

    /// The name of the agent whose scope a hold's answer speaks of ("You added it to Claude Code's scope."), whether or
    /// not the subject acts, since a scope is the agent's: the registry's name, or an observed name that reads as no
    /// other and has something readable left; otherwise `nil`, and the answer says "its scope".
    func scopeOwner(context: SentenceContext) -> String? {
        switch name {
        case let .registered(entry):
            return SentenceName(agent: entry).shown
        case let .observed(text):
            let named = SentenceName(observed: text, reserved: context.reserved)
            return named.readsAsAnother ? nil : named.shown
        case .unnamed:
            return nil
        }
    }

    /// A tool's name inside a sentence: its name, "a program named …" when it reads as another's, or "a program with no
    /// readable name".
    static func toolPhrase(_ tool: ObservedString, context: SentenceContext) -> String {
        SentenceName(observed: tool, reserved: context.reserved).actorPhrase(atStart: false)
    }
}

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

    /// What the words call the subject where it stands as an actor, which picks the mark beside its name: never more
    /// than the name's own words say (`actorPhrase`). A program left over from an agent's session, or one from a
    /// session whose agent Sight can't see running, is a program and not the agent.
    public var shownKind: Kind {
        acts ? ownKind : .program
    }

    /// What the subject is called by its own name, whether or not it acts: a program that only looks like part of macOS
    /// is a program.
    var ownKind: Kind {
        kind == .system && basis.strength != .observed ? .program : kind
    }

    /// Whether a line names the two alike, so that one line may stand for what both did: one name, as much of it the
    /// actor's own doing, and one mark beside it. What else the attributions rest on parts nothing, since no line says
    /// how sure Sight is of a process: a server an agent started in the background is on the agent's line. It compares
    /// facts and makes no words, so a day of many bursts costs none.
    func isNamed(like other: Subject) -> Bool {
        guard name == other.name, standing == other.standing else { return false }
        let kinds = [shownKind, other.shownKind]
        return kinds[0] == kinds[1] || name != .unnamed && !kinds.contains { $0 == .agent || $0 == .bot }
    }

    /// The subject where a sentence's actor goes, made into words when the sentence is built.
    ///
    /// - macOS reads "macOS" only when the attribution was read from the process table as it stands, with a span of the
    ///   system's origin, and otherwise "software that looks like part of macOS", which claims no number; a subject
    ///   nothing is known about reads "a program Sight couldn't identify" (plan part 5, proposals).
    /// - A registry entry's name is never marked; an observed name is marked when it reads as another's ("a program
    ///   named …"), stands in quotation marks as a reading quotes it (`SentenceName.placed(_:bracketed:)`), and has
    ///   words of its own when nothing readable is left (`SentenceName`).
    /// - A subject with a session that does not act (`acts`) is "a program left over from Claude Code's session" when
    ///   its root is known to have exited, and "a program from Claude Code's session" when that is not known, with
    ///   `tool` in brackets (proposals). The caller passes a tool only when one tool made every connection and both
    ///   names may stand beside the brackets (`ConnectionWording.bracketedTool`, the lead's ruling N4 on M2-10).
    ///
    /// Capitalized when the sentence starts with it. A possible agent is named by its program, and no form calls it an
    /// agent.
    func actorPhrase(
        atStart: Bool,
        tool: ObservedString?,
        context: SentenceContext,
        slot: NameSpan.Slot = .actor
    ) -> String {
        guard let named = sentenceName(context: context) else { return unnamedPhrase(atStart: atStart, slot: slot) }
        guard !acts else { return named.actorPhrase(atStart: atStart, slot: slot) }
        let agent = named.actorPhrase(atStart: false, slot: .agent)
        let left = basis.sessionRootRunning == .known(false)
        let phrase = switch (left, atStart) {
        case (true, true): ActorPhraseKey.leftFromSessionAtStart.text(agent)
        case (true, false): ActorPhraseKey.leftFromSession.text(agent)
        case (false, true): ActorPhraseKey.fromSessionAtStart.text(agent)
        case (false, false): ActorPhraseKey.fromSession.text(agent)
        }
        guard let tool else { return phrase }
        return JoinPhrase.withTool.text(phrase, Self.bracketedToolPhrase(tool, context: context))
    }

    /// The subject's own name as a sentence may show it, made now with `context`, or `nil` for a subject that has
    /// none (macOS, or one nothing is known about).
    func sentenceName(context: SentenceContext) -> SentenceName? {
        switch name {
        case let .registered(entry): SentenceName(agent: entry)
        case let .observed(text): SentenceName(observed: text, reserved: context.reserved)
        case .unnamed: nil
        }
    }

    /// Whether the subject's own name holds a bracket (the lead's ruling N4 on M2-10), as `SentenceName.marks.bracket`
    /// reads it, without the work of making a `SentenceName` (`SentenceName.holdsBracket(name:)`,
    /// `SentenceNameMarksTests`).
    var nameHoldsBracket: Bool {
        switch name {
        case let .registered(entry): SentenceName.holdsBracket(name: entry.name)
        case let .observed(text): SentenceName.holdsBracket(name: text)
        case .unnamed: false
        }
    }

    /// The words for a subject with no name: macOS, on strong or weak ground, or a subject nothing is known about. The
    /// system's own name, said only on strong ground, stands where `slot` says with a span of the system's origin
    /// (`NameSpan.Origin.system`), so a view styles it as it styles every other name, and can tell it from a program
    /// that calls itself "macOS", which is observed and reads "a program named macOS". The words on weak ground name
    /// some software, not the system, and have no span, as "a program Sight couldn't identify" has none.
    private func unnamedPhrase(atStart: Bool, slot: NameSpan.Slot) -> String {
        guard kind == .system else {
            return atStart ? ActorPhraseKey.notIdentifiedAtStart.text() : ActorPhraseKey.notIdentified.text()
        }
        guard basis.strength == .observed else {
            return atStart ? ActorPhraseKey.looksLikeMacOSAtStart.text() : ActorPhraseKey.looksLikeMacOS.text()
        }
        return NameMarker.system(ActorPhraseKey.macOS.text(), slot: slot)
    }

    /// The name of the agent whose scope a hold's answer speaks of ("You added it to Claude Code's scope."), whether or
    /// not the subject acts, since a scope is the agent's: its name when it may stand there as it is
    /// (`SentenceName.standsAsOwner`: something left to show, read as no other, and no bracket, quotation mark or
    /// punctuation, the lead's ruling N5 on M2-10), marked as an agent's place (`NameSpan.Slot.agent`); otherwise
    /// `nil`, and the answer says "its scope".
    func scopeOwner(context: SentenceContext) -> String? {
        guard let named = sentenceName(context: context), named.standsAsOwner else { return nil }
        return named.placed(.agent, bracketed: false)
    }

    /// A tool's name beside "through", outside the package's brackets: its name, in quotation marks as a reading
    /// quotes it (N2, G2), "a program named …" when it reads as another's, or "a program with no readable name".
    static func toolPhrase(_ tool: ObservedString, context: SentenceContext) -> String {
        SentenceName(observed: tool, reserved: context.reserved).actorPhrase(atStart: false, slot: .tool)
    }

    /// A tool's name inside the package's brackets: as `toolPhrase(_:context:)`, never in quotation marks.
    static func bracketedToolPhrase(_ tool: ObservedString, context: SentenceContext) -> String {
        SentenceName(observed: tool, reserved: context.reserved).bracketedPhrase(slot: .tool)
    }
}

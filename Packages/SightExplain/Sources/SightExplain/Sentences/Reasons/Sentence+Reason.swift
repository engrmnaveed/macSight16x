// SPDX-License-Identifier: Apache-2.0

import SightPolicy

public extension Sentence {
    /// Why a connection got its verdict, as one whole sentence (policy-engine §2 and §6), for the line that follows a
    /// held or stopped line ("Stopped: Codex tried to reach … It's outside its scope.") and for the detail of a
    /// decision (`DecisionDetail`). `nil` where the decision gives no reason, so that none is made up.
    ///
    /// Every code has its words: a test fails for one that has none. Only Lockdown's, "It's outside its scope.", is the
    /// copy guide's (§3, Stopped); the rest are proposals (`docs/engineering/views.md` §12.9). A sentence says where
    /// the connection was found or what decided it, never what Sight did: that is the verdict's line, which says
    /// nothing of holding or stopping where nothing could. And never more than the policy does:
    /// - "It's on the Never list in its scope." promises nothing of what a Never entry stops, since under a scope that
    ///   lets new destinations through, an entry on a name does not stop a program that avoids the name
    ///   (policy-engine §3.1, decision #50).
    /// - A rule or an entry that only may cover the connection is said to cover it by no sentence: "It may be on the
    ///   Never list in its scope." None says why nothing is certain, which the decision does not
    ///   (`DecisionFacts.isConfirmed`).
    /// - A sentence says "new" only where the history it rests on is whole (`DecisionFacts.History`), and says what
    ///   Sight has seen otherwise.
    /// - A scope's setting for something new is worded by what it acts on: only `OnNew.note` is about newness, and the
    ///   others act on anything outside the scope (`OnNew`), so they never say "new".
    /// - The enclosing agent is named as every actor is, whatever its name ("a session of Example Agent (Beta)", "a
    ///   session of a program named You"); only a name with nothing readable is replaced by the actor's kind ("an
    ///   agent's session"), and "another session" says no actor was given. A pause or a Stop rule of the outer
    ///   session may be what gave the verdict, so the words say "limits"; and its limits may be as strict as the
    ///   connection's own, not stricter (policy-engine §2), so they say "apply too".
    /// - A pause says whom by the actor's kind ("You paused this app.", "You paused macOS."), whatever the actor.
    ///
    /// The enclosing agent's name is the only observed name in these sentences, with a span of the agent slot; the
    /// others hold none.
    static func reason(_ facts: DecisionFacts, context: SentenceContext) -> Sentence? {
        guard let reason = facts.reason, let body = reasonBody(reason, facts, context: context) else { return nil }
        return Sentence(body: body)
    }
}

// swiftlint:disable cyclomatic_complexity
/// The words of a reason, or `nil` for one that cannot be said: the floor of a setting that was not given.
private func reasonBody(_ reason: ReasonCode, _ facts: DecisionFacts, context: SentenceContext) -> String? {
    switch reason {
    case .pausedActor: ReasonKey.pausedActor.text(NounKey.words(for: facts.actor))
    case .pausedAllAgents: ReasonKey.pausedAllAgents.text()
    case .rule: (facts.isConfirmed ? ReasonKey.rule : .ruleMayCover).text()
    case .grant: ReasonKey.grant.text()
    case .watch: ReasonKey.watch.text()
    case .inScope: ReasonKey.inScope.text()
    case .inScopeNew: (facts.history == .whole ? ReasonKey.inScopeNew : .inScopeNewUnseen).text()
    case .alwaysAsk: (facts.isConfirmed ? ReasonKey.alwaysAsk : .alwaysAskMayCover).text()
    case .never: (facts.isConfirmed ? ReasonKey.never : .neverMayCover).text()
    case .lockdown: AnswerKey.outsideScope.text()
    case .scored: ReasonKey.scored.text()
    case .onNewFloor: facts.onNew.map { ReasonKey.floor($0, history: facts.history).text() }
    case .destinationNotKnown: ReasonKey.destinationNotKnown.text()
    case .noScope: ReasonKey.noScope.text()
    case .otherAccount: ReasonKey.otherAccount.text()
    case .outerSession: outerSessionBody(facts.outer, context: context)
    }
}

// swiftlint:enable cyclomatic_complexity

/// "It was started in a session of Claude Code, whose limits apply too.": the enclosing agent named as every actor
/// is (`SentenceName.actorPhrase`: marked as "a program named …" where it reads as another's, in quotation marks where
/// it holds punctuation or, in the plain reading, more than one word); a name with nothing readable by its kind; and,
/// where no actor is given, as another session.
private func outerSessionBody(_ outer: Subject?, context: SentenceContext) -> String {
    guard let outer else { return ReasonKey.outerNotGiven.text() }
    if let named = outer.sentenceName(context: context), named.isReadable {
        return ReasonKey.outerNamed.text(named.actorPhrase(atStart: false, slot: .agent))
    }
    return outer.kind == .bot ? ReasonKey.outerBot.text() : ReasonKey.outerAgent.text()
}

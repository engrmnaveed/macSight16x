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
    /// - A sentence says "new" only where the history it rests on is whole (`DecisionFacts.History`), and says what
    ///   Sight has seen otherwise.
    /// - A scope's setting for something new is worded by what it acts on: only `OnNew.note` is about newness, and the
    ///   others act on anything outside the scope (`OnNew`), so they never say "new".
    /// - The enclosing agent is named only where its name may stand as a scope's owner does (the lead's ruling N5 on
    ///   M2-10), otherwise by its kind ("an agent's session"), and as "another session" where it is not given. A pause
    ///   or a Stop rule of the outer session may be what gave the stricter verdict, so the words say "limits".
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
    case .rule: ReasonKey.rule.text()
    case .grant: ReasonKey.grant.text()
    case .watch: ReasonKey.watch.text()
    case .inScope: ReasonKey.inScope.text()
    case .inScopeNew: (facts.history == .whole ? ReasonKey.inScopeNew : .inScopeNewUnseen).text()
    case .alwaysAsk: ReasonKey.alwaysAsk.text()
    case .never: ReasonKey.never.text()
    case .lockdown: AnswerKey.outsideScope.text()
    case .scored: ReasonKey.scored.text()
    case .onNewFloor: facts.onNew.map { ReasonKey.floor($0, history: facts.history).text() }
    case .noScope: ReasonKey.noScope.text()
    case .outerSession: outerSessionBody(facts.outer, context: context)
    }
}

// swiftlint:enable cyclomatic_complexity

/// "It was started in Claude Code's session, which has stricter limits.": the enclosing agent named as a scope's
/// owner is, else by its kind, else as another session.
private func outerSessionBody(_ outer: Subject?, context: SentenceContext) -> String {
    guard let outer else { return ReasonKey.outerNotGiven.text() }
    if let owner = outer.scopeOwner(context: context) {
        return ReasonKey.outerNamed.text(owner)
    }
    return outer.kind == .bot ? ReasonKey.outerBot.text() : ReasonKey.outerAgent.text()
}

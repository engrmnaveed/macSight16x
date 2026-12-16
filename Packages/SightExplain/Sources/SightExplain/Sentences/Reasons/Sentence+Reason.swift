// SPDX-License-Identifier: Apache-2.0

import SightPolicy

public extension Sentence {
    /// Why a connection got its verdict, as one whole sentence (policy-engine §2 and §6), for the line that follows a
    /// held or stopped line ("Stopped: Codex tried to reach … It's outside its scope.") and for the detail of a
    /// decision (`DecisionDetail`).
    ///
    /// Every code has its words: a test fails for one that has none. Only Lockdown's, "It's outside its scope.", is the
    /// copy guide's (§3, Stopped); the rest are proposals (`docs/engineering/views.md` §12.9). A sentence says where
    /// the connection was found or what decided it, never what Sight did: that is the verdict's line, which says
    /// nothing of holding or stopping where nothing could. And never more than the policy does: "It's on the Never
    /// list in its scope." promises nothing of what a Never entry stops, since under a scope that lets new
    /// destinations through, an entry on a name does not stop a program that avoids the name (policy-engine §3.1,
    /// decision #50).
    ///
    /// - `verdict` words the scope's setting for something new, which says what the verdict is ("… says to hold what's
    ///   new."); every other code reads the same beside every verdict.
    /// - `outer` is the enclosing agent whose session gave a stricter verdict, named as a session start names its agent
    ///   ("Claude Code started it, and its scope is stricter."), whether or not its root still runs. With none, the
    ///   sentence says "the agent that started it". It is read only for that code.
    ///
    /// No other sentence of the reasons holds a name, so none has a span. The enclosing agent's name goes through the
    /// package's name rules like every actor's: marked, quoted or worded when it reads as another's or has nothing
    /// readable left.
    static func reason(
        _ reason: ReasonCode,
        verdict: Verdict,
        outer: Subject?,
        context: SentenceContext
    ) -> Sentence {
        Sentence(body: reasonBody(reason, verdict: verdict, outer: outer, context: context))
    }
}

// swiftlint:disable:next cyclomatic_complexity
private func reasonBody(_ reason: ReasonCode, verdict: Verdict, outer: Subject?, context: SentenceContext) -> String {
    switch reason {
    case .pausedActor: ReasonKey.pausedActor.text()
    case .pausedAllAgents: ReasonKey.pausedAllAgents.text()
    case .rule: ReasonKey.rule.text()
    case .grant: ReasonKey.grant.text()
    case .watch: ReasonKey.watch.text()
    case .inScope: ReasonKey.inScope.text()
    case .inScopeNew: ReasonKey.inScopeNew.text()
    case .alwaysAsk: ReasonKey.alwaysAsk.text()
    case .never: ReasonKey.never.text()
    case .lockdown: AnswerKey.outsideScope.text()
    case .scored: ReasonKey.scored.text()
    case .onNewFloor: ReasonKey.onNew(verdict).text()
    case .noScope: ReasonKey.noScope.text()
    case .outerSession:
        outer.map { ReasonKey.outerNamed.text($0.agentPhrase(atStart: true, context: context)) }
            ?? ReasonKey.outerNotNamed.text()
    }
}

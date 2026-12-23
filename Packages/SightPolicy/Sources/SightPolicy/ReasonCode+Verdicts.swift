// SPDX-License-Identifier: Apache-2.0

public extension ReasonCode {
    /// The verdicts a reason can go with, from policy-engine §2 and §3: the one table of the codes by the four
    /// verdicts. The evaluator never gives a pair outside it, and `SightExplain` refuses one, so that no sentence is
    /// said beside a verdict it would read as false against ("It's within its scope." beside Stopped).
    ///
    /// Each row, with the step of §2 it comes from. Where a floor raises a verdict the floor's own code is reported, so
    /// no answer's code ever stands beside a stricter verdict than its own.
    /// - `pausedActor`, `pausedAllAgents`: step 1, "paused → Stop".
    /// - `rule`: step 2, "a rule … → its verdict", and rules pass, note, hold or stop.
    /// - `grant`: step 3, "→ Pass while it is live".
    /// - `watch`: step 4, "Everything else → Pass". Watch never holds, and stops only for a pause or a Stop rule, which
    ///   have codes of their own (decision #51).
    /// - `inScope`: step 5, "in its May reach list → Pass".
    /// - `inScopeNew`: §3, Trusted is "Everything" with "On something new: Note", so first contacts are noted; another
    ///   scope's setting holds or stops them, and `OnNew.scored` is "at least Note". Never a pass: that is `inScope`.
    /// - `alwaysAsk`: step 5, "in its Always ask list → Hold".
    /// - `never`: step 5, "in its Never list → Stop".
    /// - `lockdown`: step 6, "Lockdown → Stop".
    /// - `scored`: step 6, "score the signals … Pass, Note or Hold". The score never gives a Stop.
    /// - `destinationNotKnown`: step 6 holds a flow whose address is not known, which nothing can score; in a scope
    ///   that reaches anywhere, the setting for something new notes, holds or stops it. Never a pass.
    /// - `onNewFloor`: step 6, the scope's setting "can raise the floor to Hold or Stop", and the floor of `OnNew.note`
    ///   and `OnNew.scored` is Note. A floor raises a verdict, so it is never a pass.
    /// - `noScope`: step 7 passes an app or macOS with no scope. An agent with none is scored, or stopped by Lockdown,
    ///   which have codes of their own.
    /// - `outerSession`: an enclosing agent's session gave a stricter verdict (decision #50 e), or the same one by
    ///   limits of its own. Stricter than a pass is at least a Note, and where both pass the flow's own reason stands.
    /// - `otherAccount`: "no alert and no stop follows from it" (decision #62 a), so only a pass.
    var possibleVerdicts: Set<Verdict> {
        switch self {
        case .pausedActor, .pausedAllAgents, .never, .lockdown: [.stop]
        case .rule: [.pass, .note, .hold, .stop]
        case .grant, .watch, .inScope, .noScope, .otherAccount: [.pass]
        case .inScopeNew, .destinationNotKnown, .onNewFloor, .outerSession: [.note, .hold, .stop]
        case .alwaysAsk: [.hold]
        case .scored: [.pass, .note, .hold]
        }
    }
}

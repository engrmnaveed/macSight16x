// SPDX-License-Identifier: Apache-2.0

import SightPolicy

public extension ReasonCode {
    /// The verdicts a reason can go with, from policy-engine §2 and §3: the one table of the fourteen codes by the four
    /// verdicts. A decision given a pair outside it is refused (`DecisionRefusal.reasonCannotHaveVerdict`), so that no
    /// sentence is said beside a verdict it would read as false against ("It's within its scope." beside Stopped).
    ///
    /// Each row, with the step of §2 it comes from. A pair that is only doubtful stays accepted, and has a sentence
    /// that is true beside it (`docs/engineering/views.md` §12.9 lists them).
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
    /// - `onNewFloor`: step 6, the scope's setting "can raise the floor to Hold or Stop", and the floor of `OnNew.note`
    ///   and `OnNew.scored` is Note. A floor raises a verdict, so it is never a pass.
    /// - `noScope`: doubtful, so all four. Step 7 passes an app that has no scope, and step 6 says "Outside scope, or
    ///   no scope", where the mode and the score decide.
    /// - `outerSession`: "an enclosing agent's session gave a stricter verdict" (decision #50 e): stricter than a
    ///   pass is at least a Note.
    var possibleVerdicts: Set<Verdict> {
        switch self {
        case .pausedActor, .pausedAllAgents, .never, .lockdown: [.stop]
        case .rule, .noScope: [.pass, .note, .hold, .stop]
        case .grant, .watch, .inScope: [.pass]
        case .inScopeNew, .onNewFloor, .outerSession: [.note, .hold, .stop]
        case .alwaysAsk: [.hold]
        case .scored: [.pass, .note, .hold]
        }
    }
}

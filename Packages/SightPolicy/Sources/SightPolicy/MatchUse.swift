// SPDX-License-Identifier: Apache-2.0

/// How the evaluator may use a match of an entry or a rule (the lead's ruling 1 on M3-01 part 1).
public enum MatchUse: Sendable, Hashable, CaseIterable {
    /// The verdict is the answer, as policy-engine §2's "first match wins" says.
    case decides
    /// The verdict is only a floor: the result is at least this verdict, and evaluation goes on, so a later step
    /// that gives a stricter verdict still gives it.
    case floor

    /// How a match on `basis`, of an entry or rule that gives `verdict`, may be used; `nil` if it may not be used.
    ///
    /// A confirmed match decides. An unconfirmed one decides only when it stops; when it holds it is a floor, so a
    /// name the program chose can never put a Hold in place of a Stop; and it never lets anything through.
    public init?(verdict: Verdict, basis: MatchBasis) {
        // Written test-first: the ruling arrives in the next commit. Until then an unconfirmed match decides for any
        // entry that tightens, as before.
        switch (basis, verdict) {
        case (.confirmed, _): self = .decides
        case (.unconfirmed, .stop), (.unconfirmed, .hold): self = .decides
        case (.unconfirmed, .pass), (.unconfirmed, .note): return nil
        }
    }
}

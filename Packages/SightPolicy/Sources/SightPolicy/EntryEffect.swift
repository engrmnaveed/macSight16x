// SPDX-License-Identifier: Apache-2.0

/// Whether an entry lets a flow through or gives it a stricter verdict, which decides what it may match on (rulings
/// L1 and T2).
public enum EntryEffect: Sendable, Hashable, CaseIterable {
    /// It lets a flow through as it is: a May reach entry, a rule that passes, a grant. It matches only on what is
    /// confirmed: the address or a bound name, and a known port and direction.
    case loosens
    /// It notes, holds or stops: a Never or Always ask entry, a rule that notes, holds or stops. It may also match on
    /// what is not confirmed, and `MatchUse` says how far that match counts: only a Stop decides on it, and a Note or
    /// a Hold is only a floor.
    case tightens

    /// The effect of an entry or rule that gives `verdict`: Pass loosens; Note, Hold and Stop tighten.
    public init(_ verdict: Verdict) {
        switch verdict {
        case .pass: self = .loosens
        case .note, .hold, .stop: self = .tightens
        }
    }
}

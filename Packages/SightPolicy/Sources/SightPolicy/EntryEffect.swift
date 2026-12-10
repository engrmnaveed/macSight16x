// SPDX-License-Identifier: Apache-2.0

/// Whether an entry can make a verdict looser or only stricter, which decides what it may match on (ruling L1).
public enum EntryEffect: Sendable, Hashable, CaseIterable {
    /// It can let a flow through that would otherwise be held or stopped: a May reach entry, a rule that passes or
    /// notes, a grant. It matches only on what is confirmed: the address or a bound name, and a known port and
    /// direction.
    case loosens
    /// It can only hold or stop: a Never or Always ask entry, a rule that holds or stops. It may also match on what
    /// is not confirmed, and `MatchUse` says how far that match counts.
    case tightens

    /// The effect of an entry or rule that gives `verdict`: Pass and Note loosen, Hold and Stop tighten.
    public init(_ verdict: Verdict) {
        switch verdict {
        case .pass, .note: self = .loosens
        case .hold, .stop: self = .tightens
        }
    }
}

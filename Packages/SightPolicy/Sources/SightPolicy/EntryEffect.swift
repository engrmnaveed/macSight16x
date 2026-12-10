// SPDX-License-Identifier: Apache-2.0

/// Whether an entry can make a verdict looser or only stricter, which decides the names it may match (ruling L1).
public enum EntryEffect: Sendable, Hashable, CaseIterable {
    /// It can let a flow through that would otherwise be held or stopped: a May reach entry, a rule that passes or
    /// notes, a grant. It matches only a bound name or the address.
    case loosens
    /// It can only hold or stop: a Never or Always ask entry, a rule that holds or stops. It matches a bound or a
    /// claimed name, or the address.
    case tightens

    /// Whether a match on this basis counts for an entry of this effect.
    public func accepts(_ basis: MatchBasis) -> Bool {
        switch self {
        case .loosens: basis == .boundNameOrAddress
        case .tightens: true
        }
    }
}

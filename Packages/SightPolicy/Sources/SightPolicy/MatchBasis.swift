// SPDX-License-Identifier: Apache-2.0

/// What a match between an entry and a destination rests on, weaker first.
public enum MatchBasis: Sendable, Hashable, Comparable, CaseIterable {
    /// Something the program chose, or a fact that is not known: a name the program supplied, an IPv4 address read
    /// out of a NAT64 address, or a port or direction the provider did not report. Only an entry that tightens
    /// matches on it, and `MatchUse` says how far such a match may count.
    case unconfirmed
    /// The address, a name bound to it, and a known port and direction, as far as the entry names them.
    case confirmed
}

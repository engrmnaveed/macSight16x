// SPDX-License-Identifier: Apache-2.0

/// What a match between an entry and a destination rests on, weaker first.
public enum MatchBasis: Sendable, Hashable, Comparable, CaseIterable {
    /// Only a name the program supplied. It can make a verdict stricter, never looser.
    case claimedName
    /// The address, a name bound to it, or an entry that covers every destination.
    case boundNameOrAddress
}

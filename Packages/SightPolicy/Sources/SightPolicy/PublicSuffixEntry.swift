// SPDX-License-Identifier: Apache-2.0

import SightCore

/// An entry of a policy on a domain that is a public suffix, where anyone may register a name (policy-engine §8.3).
///
/// It holds what the person wrote, so it is never logged in the clear.
public struct PublicSuffixEntry: Sendable, Hashable {
    /// Where in the policy an entry is.
    public enum Place: Sendable, Hashable {
        /// In one list of a scope.
        case scope(ScopeID, ScopeList)
        /// A rule's destination.
        case rule(RuleID)
    }

    /// Where the entry is.
    public let place: Place

    /// The entry.
    public let entry: ScopeEntry

    /// Whether the table still holds the entry. One that lets flows through is left out of the table; one that notes or
    /// holds is in force as written.
    public let isInForce: Bool
}

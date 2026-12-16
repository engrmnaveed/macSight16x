// SPDX-License-Identifier: Apache-2.0

/// Whether the public suffix list has a suffix beneath a name: a rule of the list under it, or a wildcard rule on it or
/// under it (destinations.md §1.4). Like `RegistrableDomain.notKnown`, a list that could not be used says so, and never
/// answers as if it had checked.
public enum PublicSuffixBeneath: Sendable, Hashable {
    /// The list in use has a suffix beneath the name.
    case present
    /// The list in use has no suffix beneath the name.
    case absent
    /// The list was refused or not read, so whether a suffix is beneath the name is not known.
    case notKnown
}
